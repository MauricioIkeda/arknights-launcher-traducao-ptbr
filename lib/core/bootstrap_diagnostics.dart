import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'launcher_log.dart';

class BootstrapDiagnostics {
  static const int _maxEntries = 120;
  static const int _maxBytes = 256 * 1024;
  static final List<Map<String, Object?>> _memory = [];

  static File _defaultFile() {
    final localAppData = Platform.environment['LOCALAPPDATA'];
    if (localAppData != null && localAppData.trim().isNotEmpty) {
      return File(
        p.join(
          localAppData.trim(),
          'ArknightsLauncherTraducaoPTBR',
          'diagnostics',
          'bootstrap.jsonl',
        ),
      );
    }
    return File(
      p.join(Directory.systemTemp.path, 'arknights-launcher-bootstrap.jsonl'),
    );
  }

  static void recordSync(
    String event, {
    Map<String, Object?> details = const {},
  }) {
    final entry = <String, Object?>{
      'at': DateTime.now().toUtc().toIso8601String(),
      'event': event,
      'details': redactObject(details),
    };
    _memory.add(entry);
    if (_memory.length > _maxEntries) {
      _memory.removeRange(0, _memory.length - _maxEntries);
    }
    try {
      final file = _defaultFile();
      file.parent.createSync(recursive: true);
      if (file.existsSync() && file.lengthSync() > _maxBytes) {
        file.writeAsStringSync('', flush: true);
      }
      file.writeAsStringSync(
        '${jsonEncode(entry)}\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {
      // Never block startup on diagnostic persistence.
    }
  }

  static Future<void> record(
    String event, {
    Map<String, Object?> details = const {},
  }) async {
    recordSync(event, details: details);
  }

  static Future<List<Map<String, Object?>>> readRecent() async {
    try {
      final file = _defaultFile();
      if (!await file.exists()) {
        return List<Map<String, Object?>>.unmodifiable(_memory);
      }
      final lines = await file.readAsLines();
      final result = <Map<String, Object?>>[];
      final start = lines.length > _maxEntries ? lines.length - _maxEntries : 0;
      for (var i = start; i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.isEmpty) continue;
        try {
          final parsed = jsonDecode(line);
          if (parsed is Map) {
            result.add(Map<String, Object?>.from(parsed));
          }
        } catch (_) {
          // Ignore malformed line.
        }
      }
      return List<Map<String, Object?>>.unmodifiable(result);
    } catch (_) {
      return List<Map<String, Object?>>.unmodifiable(_memory);
    }
  }

  static Future<void> exportStandalone(File destination) async {
    await destination.parent.create(recursive: true);
    final payload = <String, Object?>{
      'schema': 'arknights-ptbr-bootstrap-diagnostic-v1',
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'operatingSystem': Platform.operatingSystem,
      'operatingSystemVersion': Platform.operatingSystemVersion,
      'events': await readRecent(),
    };
    await destination.writeAsString(
      '${const JsonEncoder.withIndent('  ').convert(payload)}\n',
      flush: true,
    );
  }

  static Object? redactObject(Object? value) {
    if (value is String) {
      return LauncherLog.redactSensitiveValues(value);
    }
    if (value is List) {
      return value.map(redactObject).toList();
    }
    if (value is Map) {
      return value.map(
        (key, entryValue) => MapEntry(key.toString(), redactObject(entryValue)),
      );
    }
    return value;
  }
}
