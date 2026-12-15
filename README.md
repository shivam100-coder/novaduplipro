# NovaDupliPro

Android 10+ Flutter duplicate finder. Run `bash bootstrap.sh` from a fresh checkout with Flutter 3.35.7, JDK 17 and the Android SDK, then `flutter build apk --release`. Configure your own release signing before distribution. Private keys are excluded.

Choose a folder in Android's document picker. Each scan replaces the previous results and includes descendants exposed by the provider. Empty files, inaccessible entries and unknown sizes are skipped. A cloud provider may download files. No internet permission is requested by the release app.

Files are grouped by length and full SHA-256. Smart select replaces the selection and keeps the first file in each matching group, sorted by modification date ascending (unknown dates first). Search matches whole groups. Tap the eye to open a file with an installed viewer. Review all selected paths before confirming permanent deletion. Both files are rehashed before each deletion. Android providers may refuse deletion. Avoid editing files during cleanup and keep a backup.

## Device checks before distribution

Use disposable copies in nested folders. Include renamed identical images, videos, PDFs, office files and unrelated files of equal size. Check picker cancellation, scan cancellation, manual last-copy protection, filtered selection, confirmation cancellation and rescan. Change or remove the retained copy before deletion and verify its duplicates survive. Repeat with read-only storage.
