import 'dart:convert';
import 'dart:io';

import '../core/app_paths.dart';
import '../core/launcher_log.dart';
import '../core/trusted_http_client.dart';
import '../models/app_update_manifest.dart';
import 'download_service.dart';

class AppUpdateService {
  AppUpdateService(this.paths, this.log, {String? manifestUrl})
    : manifestUrl =
          manifestUrl ??
          const String.fromEnvironment(
            'ARKNIGHTS_LAUNCHER_MANIFEST_URL',
            defaultValue:
                'https://raw.githubusercontent.com/MauricioIkeda/arknights-launcher-traducao-ptbr/main/assets/manifest/launcher_manifest.json',
          );

  final AppPaths paths;
  final LauncherLog log;
  final String manifestUrl;

  Future<AppUpdateManifest?> checkForUpdate(String currentVersion) async {
    final client = TrustedHttpClientFactory.create();
    try {
      final uri = Uri.parse(manifestUrl);
      if (uri.scheme != 'https') return null;
      final req = await client.getUrl(uri);
      final res = await req.close();
      if (res.statusCode != HttpStatus.ok) return null;
      final raw = await utf8.decoder.bind(res).join();
      final remote = AppUpdateManifest.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
      if (AppUpdateManifest.isNewerVersion(currentVersion, remote.version)) {
        await log.info(
          'Nova versão do launcher disponível: ${remote.version} (atual: $currentVersion).',
        );
        return remote;
      }
      return null;
    } catch (error) {
      await log.info('Falha ao consultar atualização do launcher: $error');
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<File> downloadUpdate(
    AppUpdateManifest update, {
    required DownloadService downloads,
    void Function(int received, int total)? onProgress,
  }) {
    final fileName = Uri.parse(update.installerUrl).pathSegments.last;
    return downloads.downloadVerified(
      url: update.installerUrl,
      fileName: fileName,
      expectedSize: update.installerSize,
      expectedSha256: update.installerSha256,
      destinationDir: paths.updates,
      onProgress: onProgress,
    );
  }
}
