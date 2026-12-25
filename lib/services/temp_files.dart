import 'dart:async';
import 'dart:io';

/// Exports (customer names, phones, backups) are written to the temp folder
/// so they can be shared. They are removed shortly after and, as a safety
/// net, every leftover from an earlier session is deleted at startup.
class TempFiles {
  TempFiles._();

  static const _prefixes = ['makari_'];

  static void scheduleDelete(File file,
      {Duration after = const Duration(minutes: 10)}) {
    Timer(after, () async {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    });
  }

  static Future<void> cleanupStale() async {
    try {
      await for (final entity in Directory.systemTemp.list()) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (_prefixes.any(name.startsWith)) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }
}
