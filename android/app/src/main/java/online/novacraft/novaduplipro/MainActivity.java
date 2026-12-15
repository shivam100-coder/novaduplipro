package online.novacraft.novaduplipro;

import android.content.Intent;
import android.database.Cursor;
import android.net.Uri;
import android.provider.DocumentsContract;
import android.provider.DocumentsContract.Document;
import android.util.Base64;
import java.io.*;
import java.security.MessageDigest;
import java.util.*;
import java.util.concurrent.*;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.*;

public class MainActivity extends FlutterActivity {
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private EventChannel.EventSink sink;
    private MethodChannel.Result pending;
    private volatile boolean cancelled;
    private final Map<String,String> verified = new HashMap<>();
    private final byte[] buffer = new byte[262144];

    public void configureFlutterEngine(FlutterEngine engine) {
        super.configureFlutterEngine(engine);
        BinaryMessenger bus = engine.getDartExecutor().getBinaryMessenger();
        new EventChannel(bus,"nova/progress").setStreamHandler(new EventChannel.StreamHandler(){
            public void onListen(Object args,EventChannel.EventSink s){sink=s;}
            public void onCancel(Object args){sink=null;}
        });
        new MethodChannel(bus,"nova/cleaner").setMethodCallHandler((call,result)->{
            try {
                switch(call.method){
                    case "scan":
                        cancelled=false;
                        pending=result;
                        startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION|Intent.FLAG_GRANT_WRITE_URI_PERMISSION),41);
                        break;
                    case "cancel": cancelled=true; result.success(null); break;
                    case "open":
                        Uri u=Uri.parse((String)call.arguments);
                        startActivity(new Intent(Intent.ACTION_VIEW).setDataAndType(u,getContentResolver().getType(u))
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION));
                        result.success(null); break;
                    case "delete": run(result,()->remove((List<?>)call.arguments)); break;
                    default: result.notImplemented();
                }
            } catch(Exception e){result.error("IO",e.getMessage(),null);}
        });
    }
    protected void onDestroy(){cancelled=true;worker.shutdownNow();super.onDestroy();}
    protected void onActivityResult(int code,int status,Intent data){
        super.onActivityResult(code,status,data);
        if(code!=41||pending==null)return;
        MethodChannel.Result r=pending; pending=null;
        if(status!=RESULT_OK||data==null||data.getData()==null)r.success(null);
        else run(r,()->scan(data.getData()));
    }
    private void run(MethodChannel.Result r,Callable<Object> action){
        worker.execute(()->{
            try{
                Object v=action.call();
                runOnUiThread(()->r.success(v));
            }catch(Exception e){runOnUiThread(()->r.error("IO",e.getMessage(),null));}
            finally{cancelled=false;}
        });
    }
    private void progress(String s){runOnUiThread(()->{if(sink!=null)sink.success(s);});}
    private String hash(String uri,long length)throws Exception{
        MessageDigest md=MessageDigest.getInstance("SHA-256");
        long read=0;
        try(InputStream in=getContentResolver().openInputStream(Uri.parse(uri))){
            int n;
            while((n=in.read(buffer))!=-1){
                if(cancelled)throw new InterruptedIOException();
                md.update(buffer,0,n);read+=n;
            }
        }
        if(read!=length)throw new IOException("Size changed");
        return length+":"+Base64.encodeToString(md.digest(),Base64.NO_WRAP);
    }
    private String category(String name,String mime){
        String e=name.substring(name.lastIndexOf('.')+1).toLowerCase(Locale.ROOT);
        if(mime.startsWith("image/")||e.matches("jpg|jpeg|png|webp|heic|gif|bmp|svg|avif"))return "Images";
        if(mime.startsWith("video/")||e.matches("mp4|mov|mkv|avi|webm|3gp|m4v"))return "Videos";
        if(e.equals("pdf")||mime.equals("application/pdf"))return "PDF";
        return e.matches("docx?|xlsx?|pptx?|txt|csv|odt|rtf|ods|odp|epub|md")?"Documents":"Other";
    }
    private Object scan(Uri root){
        ArrayDeque<String[]> stack=new ArrayDeque<>();
        stack.push(new String[]{DocumentsContract.getTreeDocumentId(root),""});
        Set<String> seen=new HashSet<>();
        Map<Long,List<Map<String,Object>>> sizes=new HashMap<>();
        int skipped=0,count=0;
        String[] columns={Document.COLUMN_DOCUMENT_ID,Document.COLUMN_DISPLAY_NAME,Document.COLUMN_MIME_TYPE,Document.COLUMN_SIZE,Document.COLUMN_LAST_MODIFIED};
        while(!stack.isEmpty()){
            if(cancelled)return null;
            String[] folder=stack.pop();
            Uri children=DocumentsContract.buildChildDocumentsUriUsingTree(root,folder[0]);
            try(Cursor c=getContentResolver().query(children,columns,null,null,null)){
                while(c.moveToNext()){
                    if(cancelled)return null;
                    String id=c.getString(0),name=String.valueOf(c.getString(1)),mime=String.valueOf(c.getString(2));
                    if(!seen.add(id))continue;
                    String path=folder[1]+"/"+name;
                    if(Document.MIME_TYPE_DIR.equals(mime)){stack.push(new String[]{id,path});continue;}
                    long size=c.getLong(3);
                    if(size<=0){skipped++;continue;}
                    Map<String,Object> f=new HashMap<>();
                    f.put("uri",DocumentsContract.buildDocumentUriUsingTree(root,id).toString());
                    f.put("name",name);f.put("path",path);f.put("size",size);
                    f.put("date",c.getLong(4));f.put("category",category(name,mime));
                    sizes.computeIfAbsent(size,k->new ArrayList<>()).add(f);
                    if(++count%100==0)progress("Indexed "+count+" files");
                }
            }catch(Exception e){skipped++;}
        }
        Map<String,List<Map<String,Object>>> matches=new HashMap<>();
        int checked=0,total=0;
        for(List<?> bucket:sizes.values())if(bucket.size()>1)total+=bucket.size();
        for(List<Map<String,Object>> bucket:sizes.values()){
            if(bucket.size()<2)continue;
            for(Map<String,Object> f:bucket){
                if(cancelled)return null;
                if(checked++%4==0)progress("Checking "+checked+" of "+total);
                try{
                    String h=hash((String)f.get("uri"),(Long)f.get("size"));
                    f.put("hash",h);
                    matches.computeIfAbsent(h,k->new ArrayList<>()).add(f);
                }catch(Exception e){skipped++;}
            }
        }
        if(cancelled)return null;
        verified.clear();
        List<Object> groups=new ArrayList<>();
        for(List<Map<String,Object>> g:matches.values())if(g.size()>1){
            g.sort(Comparator.comparingLong(f->(Long)f.get("date")));
            groups.add(g);
            for(Map<String,Object> f:g)verified.put((String)f.get("uri"),(String)f.get("hash"));
        }
        Map<String,Object> out=new HashMap<>();
        out.put("groups",groups);out.put("skipped",skipped);out.put("count",count);
        return out;
    }
    private Object remove(List<?> requests){
        List<String> deleted=new ArrayList<>();
        int failed=0;
        Set<String> protectedUris=new HashSet<>();
        for(Object o:requests)protectedUris.add((String)((Map<?,?>)o).get("keep"));
        for(Object o:requests){
            Map<?,?> g=(Map<?,?>)o;
            String keep=(String)g.get("keep"),h=(String)g.get("hash");
            for(Object item:(List<?>)g.get("delete")){
                String uri=(String)item;
                if(cancelled)break;
                try{
                    long size=Long.parseLong(h.split(":")[0]);
                    if(!protectedUris.contains(uri)&&h.equals(verified.get(uri))&&h.equals(verified.get(keep))
                        &&h.equals(hash(uri,size))&&h.equals(hash(keep,size))&&!cancelled
                        &&DocumentsContract.deleteDocument(getContentResolver(),Uri.parse(uri))){
                        deleted.add(uri);verified.remove(uri);continue;
                    }
                }catch(Exception ignored){}
                failed++;
            }
        }
        Map<String,Object> out=new HashMap<>();
        out.put("deleted",deleted);out.put("failed",failed);return out;
    }
}
