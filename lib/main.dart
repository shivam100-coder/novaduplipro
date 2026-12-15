import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() => runApp(const Nova());

class Nova extends StatelessWidget {
  const Nova({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'NovaDupliPro',
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xff087f8c),
        brightness: Brightness.light,
      ),
    ),
    darkTheme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.teal,
        brightness: Brightness.dark,
      ),
    ),
    home: const Cleaner(),
  );
}

class Cleaner extends StatefulWidget {
  const Cleaner({super.key});
  @override
  State<Cleaner> createState() => _CleanerState();
}

class _CleanerState extends State<Cleaner> {
  static const api = MethodChannel('nova/cleaner');
  static const events = EventChannel('nova/progress');
  List<List<Map<String, dynamic>>> groups = [];
  final selected = <String>{};
  bool scanning = false;
  bool busy = false;
  String status = 'Choose a folder to scan';
  String category = 'All';
  String query = '';
  String sort = 'Largest';
  dynamic subscription;
  @override
  void initState() {
    super.initState();
    subscription = events.receiveBroadcastStream().listen((e) {
      if (mounted) setState(() => status = e.toString());
    });
  }

  @override
  void dispose() {
    subscription?.cancel();
    super.dispose();
  }

  String size(int n) {
    if (n >= 1073741824) return '${(n / 1073741824).toStringAsFixed(2)} GB';
    if (n >= 1048576) return '${(n / 1048576).toStringAsFixed(1)} MB';
    if (n >= 1024) return '${(n / 1024).toStringAsFixed(1)} KB';
    return '$n B';
  }

  int bytes(Map<String, dynamic> f) => f['size'] as int;
  int get recoverable =>
      groups.fold(0, (s, g) => s + bytes(g.first) * (g.length - 1));
  int get chosen => groups
      .expand((g) => g)
      .where((f) => selected.contains(f['uri']))
      .fold(0, (s, f) => s + bytes(f));
  List<List<Map<String, dynamic>>> get visible {
    final v = groups
        .where(
          (g) =>
              (category == 'All' || g.any((f) => f['category'] == category)) &&
              g.any(
                (f) => f['name'].toString().toLowerCase().contains(
                  query.toLowerCase(),
                ),
              ),
        )
        .toList();
    v.sort(
      (a, b) => sort == 'Name'
          ? a.first['name'].toString().compareTo(b.first['name'].toString())
          : (bytes(b.first) * (b.length - 1)).compareTo(
              bytes(a.first) * (a.length - 1),
            ),
    );
    return v;
  }

  Future<void> scan() async {
    setState(() {
      busy = true;
      scanning = true;
      status = 'Select a folder';
    });
    try {
      final r = await api.invokeMethod<dynamic>('scan');
      if (!mounted) return;
      if (r != null) {
        setState(() {
          groups = (r['groups'] as List)
              .map(
                (g) => (g as List)
                    .map((f) => Map<String, dynamic>.from(f as Map))
                    .toList(),
              )
              .toList();
          selected.clear();
          status =
              '${r['count']} files scanned • ${r['skipped']} files or folders skipped';
        });
      } else {
        setState(() => status = 'Scan cancelled');
      }
    } catch (e) {
      if (mounted) setState(() => status = 'Scan failed: $e');
    } finally {
      if (mounted)
        setState(() {
          busy = false;
          scanning = false;
        });
    }
  }

  void toggle(List<Map<String, dynamic>> g, String uri, bool val) {
    setState(() {
      if (!val) {
        selected.remove(uri);
      } else if (g.where((f) => selected.contains(f['uri'])).length <
          g.length - 1) {
        selected.add(uri);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Keep at least one copy in each group.'),
          ),
        );
      }
    });
  }

  Future<void> remove() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Permanently delete files?'),
        content: SizedBox(
          width: 360,
          height: 280,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${selected.length} files • ${size(chosen)}\nThis cannot be undone. Review every path below.',
              ),
              const Divider(),
              Expanded(
                child: ListView(
                  children: [
                    for (final f in groups.expand((g) => g))
                      if (selected.contains(f['uri']))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(f['path']),
                        ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      busy = true;
      status = 'Rechecking copies before deletion…';
    });
    try {
      final requests = groups
          .where((g) => g.any((f) => selected.contains(f['uri'])))
          .map(
            (g) => {
              'keep': g.firstWhere((f) => !selected.contains(f['uri']))['uri'],
              'hash': g.first['hash'],
              'delete': g
                  .where((f) => selected.contains(f['uri']))
                  .map((f) => f['uri'])
                  .toList(),
            },
          )
          .toList();
      final r = Map.from(await api.invokeMethod('delete', requests));
      if (!mounted) return;
      final done = Set<String>.from(r['deleted']);
      setState(() {
        groups = groups
            .map((g) => g.where((f) => !done.contains(f['uri'])).toList())
            .where((g) => g.length > 1)
            .toList();
        selected.removeAll(done);
        selected.retainAll(
          groups.expand((g) => g).map((f) => f['uri'] as String).toSet(),
        );
        status = 'Deleted ${done.length} • ${r['failed']} failed or changed';
      });
    } catch (e) {
      if (mounted) setState(() => status = 'Deletion failed: $e');
    } finally {
      if (mounted)
        setState(() {
          busy = false;
          scanning = false;
        });
    }
  }

  Future<void> open(String uri) async {
    try {
      await api.invokeMethod('open', uri);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No compatible viewer or file unavailable.'),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final results = visible;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        leading: const Icon(Icons.layers_rounded),
        titleSpacing: 0,
        title: const Text(
          'NovaDupliPro',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.info_outline),
            tooltip: 'Scan guide',
            onPressed: () => showAboutDialog(
              context: context,
              applicationName: 'NovaDupliPro',
              applicationVersion: '1.0.0',
              children: const [
                Text(
                  'Each scan checks one folder and its subfolders. Matches have identical size and SHA-256. Smart select replaces your selection and keeps the first file per matching group, oldest modified first. Unknown dates come first. Deletion is permanent.',
                ),
              ],
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.all(16),
              sliver: SliverList.list(
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(26),
                      gradient: const LinearGradient(
                        colors: [Color(0xff102844), Color(0xff086964)],
                        end: Alignment.bottomRight,
                      ),
                    ),
                    child: DefaultTextStyle(
                      style: const TextStyle(color: Colors.white, height: 1.4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'POTENTIAL SAVINGS',
                            style: TextStyle(
                              color: Color(0xff86f7db),
                              letterSpacing: 1.6,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            size(recoverable),
                            style: const TextStyle(
                              fontSize: 38,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '${groups.length} groups  •  ${groups.fold<int>(0, (n, g) => n + g.length - 1)} extra copies',
                          ),
                          const SizedBox(height: 18),
                          if (!busy)
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xff97f5db),
                                foregroundColor: const Color(0xff102844),
                              ),
                              onPressed: scan,
                              icon: const Icon(Icons.folder_open),
                              label: Text(
                                groups.isEmpty
                                    ? 'Scan folder'
                                    : 'Start new scan',
                              ),
                            ),
                          if (busy) const LinearProgressIndicator(),
                          if (scanning)
                            TextButton(
                              onPressed: () => api.invokeMethod('cancel'),
                              child: const Text(
                                'Stop scan',
                                style: TextStyle(color: Colors.white),
                              ),
                            ),
                          const SizedBox(height: 8),
                          Text(status, style: const TextStyle(fontSize: 13)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (groups.isEmpty && !busy) ...[
                    Text(
                      'What gets checked',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    for (final x in [
                      (
                        Icons.photo_outlined,
                        'Images',
                        'Photos, screenshots and graphics',
                      ),
                      (Icons.movie_outlined, 'Videos', 'Clips and recordings'),
                      (
                        Icons.picture_as_pdf_outlined,
                        'PDFs',
                        'Scans, receipts and books',
                      ),
                      (
                        Icons.description_outlined,
                        'Documents',
                        'Word, Excel, text and more',
                      ),
                    ])
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          backgroundColor: cs.primaryContainer,
                          child: Icon(x.$1),
                        ),
                        title: Text(x.$2),
                        subtitle: Text(x.$3),
                      ),
                    const Text(
                      'Choose a folder such as DCIM or Pictures. Only identical files in that folder and its subfolders are grouped.',
                    ),
                  ] else if (groups.isNotEmpty) ...[
                    TextField(
                      onChanged: (v) => setState(() => query = v),
                      decoration: InputDecoration(
                        filled: true,
                        prefixIcon: const Icon(Icons.search),
                        hintText: 'Search by file name',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(18),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final c in [
                            'All',
                            'Images',
                            'Videos',
                            'PDF',
                            'Documents',
                            'Other',
                          ])
                            Padding(
                              padding: const EdgeInsets.fromLTRB(0, 8, 8, 4),
                              child: ChoiceChip(
                                label: Text(c),
                                selected: category == c,
                                onSelected: (_) => setState(() => category = c),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TextButton(
                          onPressed: busy || results.isEmpty
                              ? null
                              : () => setState(() {
                                  selected.clear();
                                  for (final g in results) {
                                    selected.addAll(
                                      g.skip(1).map((f) => f['uri'] as String),
                                    );
                                  }
                                }),
                          child: const Text('Smart select'),
                        ),
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => setState(() => selected.clear()),
                          child: const Text('Clear'),
                        ),
                        DropdownButton<String>(
                          value: sort,
                          items: [
                            for (final s in ['Largest', 'Name'])
                              DropdownMenuItem(value: s, child: Text(s)),
                          ],
                          onChanged: (v) => setState(() => sort = v!),
                        ),
                      ],
                    ),
                    Text(
                      results.isEmpty
                          ? 'No groups match these filters.'
                          : '${results.length} matching groups • First copy kept by Smart select',
                    ),
                  ],
                ],
              ),
            ),
            SliverList.builder(
              itemCount: results.length,
              itemBuilder: (context, i) {
                final g = results[i];
                return Card(
                  key: ValueKey(g.first['uri']),
                  margin: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  child: ExpansionTile(
                    initiallyExpanded: true,
                    title: Text('${g.length} identical files'),
                    subtitle: Text(
                      '${size(bytes(g.first))} each • Save ${size(bytes(g.first) * (g.length - 1))}',
                    ),
                    children: [
                      for (final f in g)
                        CheckboxListTile(
                          value: selected.contains(f['uri']),
                          onChanged: busy
                              ? null
                              : (v) => toggle(g, f['uri'], v!),
                          title: Text(
                            f['name'],
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            "${f['path']}\n${f['date'] == 0 ? 'Unknown date' : DateTime.fromMillisecondsSinceEpoch(f['date']).toLocal().toString().split(' ').first}",
                          ),
                          secondary: IconButton(
                            tooltip: 'Open file',
                            onPressed: () => open(f['uri']),
                            icon: const Icon(Icons.visibility_outlined),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
      bottomNavigationBar: groups.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: cs.error,
                    foregroundColor: cs.onError,
                    minimumSize: const Size.fromHeight(52),
                  ),
                  onPressed: busy || selected.isEmpty ? null : remove,
                  icon: const Icon(Icons.delete_outline),
                  label: Text(
                    'Review deletion • ${selected.length} • ${size(chosen)}',
                  ),
                ),
              ),
            ),
    );
  }
}
