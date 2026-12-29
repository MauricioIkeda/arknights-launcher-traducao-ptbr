import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../core/app_paths.dart';
import '../core/launcher_log.dart';
import '../core/trusted_http_client.dart';
import '../models/loaded_translation_manifest.dart';
import '../models/translation_manifest.dart';

class ManifestRepository {
  ManifestRepository(this.paths, this.log, {String? remoteUrl})
    : remoteUrl =
          remoteUrl ??
          const String.fromEnvironment(
            'ARKNIGHTS_MANIFEST_URL',
            defaultValue:
                'https://raw.githubusercontent.com/MauricioIkeda/arknights-launcher-traducao-ptbr/main/assets/manifest/translation_manifest.json',
          );

  static const _bundledAsset = 'assets/manifest/translation_manifest.json';

  final AppPaths paths;
  final LauncherLog log;
  final String remoteUrl;

  Future<LoadedTranslationManifest> load() async {
    // 1. Remote authoritative static manifest
    try {
      final raw = await _fetchText(remoteUrl);
      final parsed = TranslationManifest.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
      await _writeCache(raw);
      return LoadedTranslationManifest(
        manifest: parsed,
        source: ManifestSource.remote,
      );
    } catch (error) {
      await log.info(
        'Manifesto remoto indisponível; usando fallback local: $error',
      );
    }

    // 2. Last valid cached manifest
    try {
      final cacheFile = paths.cachedManifestFile;
      if (await cacheFile.exists()) {
        final raw = await cacheFile.readAsString();
        final parsed = TranslationManifest.fromJson(
          Map<String, dynamic>.from(jsonDecode(raw) as Map),
        );
        return LoadedTranslationManifest(
          manifest: parsed,
          source: ManifestSource.cache,
        );
      }
    } catch (error) {
      await log.info('Cache local do manifesto inválido: $error');
    }

    // 3. Bundled fallback
    final bundledRaw = await rootBundle.loadString(_bundledAsset);
    final bundled = TranslationManifest.fromJson(
      Map<String, dynamic>.from(jsonDecode(bundledRaw) as Map),
    );
    return LoadedTranslationManifest(
      manifest: bundled,
      source: ManifestSource.bundled,
    );
  }

  Future<void> _writeCache(String raw) async {
    try {
      await paths.cache.create(recursive: true);
      final temp = File('${paths.cachedManifestFile.path}.tmp');
      await temp.writeAsString(raw, flush: true);
      if (await paths.cachedManifestFile.exists()) {
        await paths.cachedManifestFile.delete();
      }
      await temp.rename(paths.cachedManifestFile.path);
    } catch (_) {
      // Cache write failure is non-fatal.
    }
  }

  Future<String> _fetchText(String url) async {
    final uri = Uri.parse(url);
    if (uri.scheme != 'https') {
      throw FormatException('URL de manifesto não HTTPS: $url');
    }
    final client = TrustedHttpClientFactory.create();
    try {
      final req = await client.getUrl(uri);
      final res = await req.close();
      if (res.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${res.statusCode} ao consultar manifesto.');
      }
      return await utf8.decoder.bind(res).join();
    } finally {
      client.close(force: true);
    }
  }
}
