import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'installer_service.dart';

class DiagnosticService {
  Future<File> exportReport({
    required String launcherVersion,
    required String? gameDir,
    required VerifyResult? verifyResult,
    required List<String> sessionLogs,
  }) async {
    final supportDir = await getApplicationSupportDirectory();
    final outDir = Directory(p.join(supportDir.path, 'diagnostics'));
    await outDir.create(recursive: true);

    String maskPath(String raw) {
      final user = Platform.environment['USERPROFILE'];
      if (user != null && user.isNotEmpty) {
        return raw.replaceAll(user, '<USER_PROFILE>');
      }
      return raw;
    }

    Map<String, dynamic>? fontAudit;
    List<String> logTail = const [];
    if (gameDir != null) {
      final fa = File(
        p.join(gameDir, 'BepInEx', 'plugins', 'ArknightsPTBR', 'font-audit.json'),
      );
      if (await fa.exists()) {
        try {
          fontAudit = jsonDecode(await fa.readAsString()) as Map<String, dynamic>;
        } catch (_) {}
      }
      final logFile = File(p.join(gameDir, 'BepInEx', 'LogOutput.log'));
      if (await logFile.exists()) {
        final lines = await logFile.readAsLines();
        final start = lines.length > 60 ? lines.length - 60 : 0;
        logTail = lines.sublist(start).map(maskPath).toList();
      }
    }

    final report = {
      'generated_at_utc': DateTime.now().toUtc().toIso8601String(),
      'launcher_version': launcherVersion,
      'os': Platform.operatingSystemVersion,
      'game_dir_detected': gameDir != null,
      'verify': verifyResult == null
          ? null
          : {
              'installed': verifyResult.installed,
              'ok': verifyResult.ok,
              'translation_version': verifyResult.translationVersion,
              'official_files_checked': verifyResult.officialFilesChecked,
              'owned_files_checked': verifyResult.ownedFilesChecked,
              'issues': verifyResult.issues,
            },
      'font_audit': fontAudit,
      'bepinex_log_tail': logTail,
      'launcher_session_logs': sessionLogs.map(maskPath).toList(),
    };

    final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(':', '-');
    final outFile = File(p.join(outDir.path, 'arknights-ptbr-diag-$stamp.json'));
    const encoder = JsonEncoder.withIndent('  ');
    await outFile.writeAsString('${encoder.convert(report)}\n');
    return outFile;
  }
}
