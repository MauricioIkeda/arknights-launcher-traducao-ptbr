import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../core/app_paths.dart';
import '../core/bootstrap_diagnostics.dart';
import '../core/launcher_log.dart';
import '../core/runtime_environment.dart';
import '../models/translation_installation.dart';
import '../models/translation_manifest.dart';
import 'game_discovery_service.dart';
import 'metadata_v29_normalizer.dart';
import 'receipt_repository.dart';

class DiagnosticService {
  DiagnosticService({
    required this.paths,
    required this.log,
    required this.discovery,
    required this.receipts,
  });

  static const int _maxGameLogBytes = 128 * 1024;
  static const List<String> _knownProxyDlls = [
    'winhttp.dll',
    'version.dll',
    'winmm.dll',
    'dsound.dll',
    'dinput8.dll',
    'dxgi.dll',
  ];

  final AppPaths paths;
  final LauncherLog log;
  final GameDiscoveryService discovery;
  final ReceiptRepository receipts;

  Future<void> recordEvent(
    String event, {
    Map<String, Object?> details = const {},
  }) async {
    try {
      await paths.diagnostics.create(recursive: true);
      final file = paths.diagnosticEventsFile;
      final line = jsonEncode({
        'at': DateTime.now().toUtc().toIso8601String(),
        'event': event,
        'details': BootstrapDiagnostics.redactObject(details),
      });
      await file.writeAsString('$line\n', mode: FileMode.append, flush: true);
    } catch (_) {
      // Never block user flow on diagnostic telemetry.
    }
  }

  Future<File> exportBundle({
    required File destination,
    required String appVersion,
    required String? gameDirectory,
    required String? manifestSource,
    required TranslationManifest? manifest,
    required TranslationVerificationResult verification,
  }) async {
    await recordEvent(
      'diagnostic_exported',
      details: {
        'appVersion': appVersion,
        'manifestSource': manifestSource,
        'verificationStatus': verification.status.name,
      },
    );

    final gameInfo = await _collectGameInfo(gameDirectory);
    final events = await _readRecentEvents();
    final bootstrap = await BootstrapDiagnostics.readRecent();
    final launcherLogs = await log.diagnosticExcerpts();

    final bundle = <String, Object?>{
      'schema': 'arknights-ptbr-diagnostic-v1',
      'exportedAtUtc': DateTime.now().toUtc().toIso8601String(),
      'launcher': {
        'version': appVersion,
        'manifestSource': manifestSource,
        'manifestVersion': manifest?.translationVersion,
        'manifestGameVersion': manifest?.gameVersion,
      },
      'environment': RuntimeEnvironment.snapshot(),
      'verification': verification.toDiagnosticJson(),
      'game': gameInfo,
      'recentEvents': events,
      'bootstrapEvents': bootstrap,
      'launcherLogs': launcherLogs,
    };

    await destination.parent.create(recursive: true);
    await destination.writeAsString(
      '${const JsonEncoder.withIndent('  ').convert(bundle)}\n',
      flush: true,
    );
    await log.info('Diagnóstico autocontido salvo.');
    return destination;
  }

  Future<Map<String, Object?>> _collectGameInfo(String? gameDir) async {
    if (gameDir == null || gameDir.trim().isEmpty) {
      return {'configured': false};
    }
    final canonical = p.normalize(p.absolute(gameDir));
    final receipt = await receipts.load(canonical);
    final metadataFile = discovery.metadataFileFor(canonical);
    final meta = await MetadataV29Normalizer.inspectFile(metadataFile);

    final proxyDlls = <String>[];
    for (final name in _knownProxyDlls) {
      if (await File(p.join(canonical, name)).exists()) {
        proxyDlls.add(name);
      }
    }

    return {
      'configured': true,
      'directory': LauncherLog.redactSensitiveValues(canonical),
      'validStructure': discovery.isValidGameDir(canonical),
      'metadata': meta.toJson(),
      'proxyDlls': proxyDlls,
      'receipt': receipt != null
          ? {
              'schemaVersion': receipt.schemaVersion,
              'translationVersion': receipt.translationVersion,
              'gameVersion': receipt.gameVersion,
              'installedAtUtc': receipt.installedAtUtc.toIso8601String(),
              'installedFileCount': receipt.installedFiles.length,
              'backedUpOriginalCount': receipt.backedUpOriginals.length,
            }
          : null,
      'bepinexLogTail': await _readTail(
        File(p.join(canonical, 'BepInEx', 'LogOutput.log')),
      ),
      'fontAudit': await _readTail(
        File(
          p.join(
            canonical,
            'BepInEx',
            'plugins',
            'ArknightsPTBR',
            'font-audit.json',
          ),
        ),
        maxBytes: 32 * 1024,
      ),
      'runtimeStatus': await _readTail(
        File(
          p.join(
            canonical,
            'BepInEx',
            'plugins',
            'ArknightsPTBR',
            'runtime-status.json',
          ),
        ),
        maxBytes: 32 * 1024,
      ),
    };
  }

  Future<String?> _readTail(
    File file, {
    int maxBytes = _maxGameLogBytes,
  }) async {
    try {
      if (!await file.exists()) return null;
      final length = await file.length();
      final readLen = length < maxBytes ? length : maxBytes;
      final handle = await file.open();
      try {
        await handle.setPosition(length - readLen);
        final bytes = await handle.read(readLen);
        return LauncherLog.redactSensitiveValues(
          utf8.decode(bytes, allowMalformed: true),
        );
      } finally {
        await handle.close();
      }
    } catch (_) {
      return null;
    }
  }

  Future<List<Map<String, Object?>>> _readRecentEvents() async {
    try {
      final file = paths.diagnosticEventsFile;
      if (!await file.exists()) return const [];
      final lines = await file.readAsLines();
      final start = lines.length > 100 ? lines.length - 100 : 0;
      final result = <Map<String, Object?>>[];
      for (var i = start; i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.isEmpty) continue;
        try {
          final decoded = jsonDecode(line);
          if (decoded is Map) {
            result.add(Map<String, Object?>.from(decoded));
          }
        } catch (_) {
          // Ignore malformed event line.
        }
      }
      return result;
    } catch (_) {
      return const [];
    }
  }
}
