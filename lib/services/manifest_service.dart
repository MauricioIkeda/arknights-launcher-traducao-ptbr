import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../models/launcher_update_manifest.dart';
import '../models/translation_manifest.dart';

class ManifestService {
  ManifestService({http.Client? client}) : _client = client ?? http.Client();

  static const String bundledTranslationManifestPath =
      'assets/manifest/translation_manifest.json';

  final http.Client _client;

  Future<String> _readSource(String source) async {
    final trimmed = source.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('URL ou caminho do manifesto está vazio.');
    }

    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      final baseUri = Uri.parse(trimmed);
      if (baseUri.scheme != 'https') {
        throw const FormatException('O manifesto remoto precisa usar HTTPS.');
      }
      final uri = baseUri.replace(
        queryParameters: {
          ...baseUri.queryParameters,
          '_ak_cache_bust': DateTime.now().toUtc().microsecondsSinceEpoch.toString(),
        },
      );
      final resp = await _client.get(
        uri,
        headers: const {
          'Accept': 'application/json',
          'Cache-Control': 'no-cache',
          'Pragma': 'no-cache',
        },
      ).timeout(const Duration(seconds: 20));
      if (resp.statusCode != 200) {
        throw HttpException(
          'Falha ao consultar manifesto (HTTP ${resp.statusCode}).',
          uri: uri,
        );
      }
      return resp.body;
    }

    final filePath = trimmed.startsWith('file://')
        ? Uri.parse(trimmed).toFilePath()
        : trimmed;
    final file = File(filePath);
    if (!await file.exists()) {
      throw FileSystemException('Manifesto local não encontrado.', filePath);
    }
    return file.readAsString();
  }

  Future<TranslationManifest> fetchTranslationManifest(String source) async {
    final raw = await _readSource(source);
    final manifest = TranslationManifest.fromJsonString(raw);
    if (!manifest.isValid) {
      throw const FormatException('translation_manifest.json inválido ou incompleto.');
    }
    return manifest;
  }

  Future<TranslationManifest?> loadBundledTranslationManifest() async {
    try {
      final raw = await rootBundle.loadString(bundledTranslationManifestPath);
      final manifest = TranslationManifest.fromJsonString(raw);
      return manifest.isValid ? manifest : null;
    } catch (_) {
      return null;
    }
  }

  Future<LauncherUpdateManifest> fetchLauncherManifest(String source) async {
    final raw = await _readSource(source);
    final manifest = LauncherUpdateManifest.fromJsonString(raw);
    if (!manifest.isValid) {
      throw const FormatException('launcher_manifest.json inválido ou incompleto.');
    }
    return manifest;
  }

  void dispose() => _client.close();
}
