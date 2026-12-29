import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

typedef ProgressCallback = void Function(double progress, String statusText);

class DownloadService {
  DownloadService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static Future<String> sha256File(String filePath) async {
    final file = File(filePath);
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString().toLowerCase();
  }

  /// Baixa (com até 3 tentativas) ou copia se local, validando tamanho e SHA-256.
  Future<File> downloadAndVerify({
    required String source,
    required String destinationPath,
    required String expectedSha256,
    int? expectedSizeBytes,
    int maxAttempts = 3,
    ProgressCallback? onProgress,
  }) async {
    final target = File(destinationPath);
    await target.parent.create(recursive: true);

    final trimmed = source.trim();
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      final srcPath = trimmed.startsWith('file://')
          ? Uri.parse(trimmed).toFilePath()
          : trimmed;
      final srcFile = File(srcPath);
      if (!await srcFile.exists()) {
        throw FileSystemException('Arquivo local não encontrado.', srcPath);
      }
      await srcFile.copy(destinationPath);
      await _verifyFile(target, expectedSha256, expectedSizeBytes, onProgress);
      return target;
    }

    final uri = Uri.parse(trimmed);
    if (uri.scheme != 'https') {
      throw const FormatException('Downloads remotos precisam usar HTTPS.');
    }

    Object? lastError;
    final partial = File('$destinationPath.part');
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        if (await partial.exists()) {
          await partial.delete();
        }
        await _downloadOnce(uri, partial, expectedSizeBytes, onProgress);
        await _verifyFile(partial, expectedSha256, expectedSizeBytes, onProgress);
        if (await target.exists()) {
          await target.delete();
        }
        await partial.rename(destinationPath);
        return target;
      } catch (e) {
        lastError = e;
        if (await partial.exists()) {
          try {
            await partial.delete();
          } catch (_) {}
        }
        if (attempt < maxAttempts) {
          onProgress?.call(0.0, 'Tentativa $attempt/$maxAttempts falhou; tentando novamente...');
          await Future<void>.delayed(Duration(milliseconds: 500 * attempt));
        }
      }
    }
    throw StateError('Falha ao baixar após $maxAttempts tentativas: $lastError');
  }

  Future<void> _downloadOnce(
    Uri uri,
    File partial,
    int? expectedSizeBytes,
    ProgressCallback? onProgress,
  ) async {
    final req = http.Request('GET', uri);
    final resp = await _client.send(req).timeout(const Duration(seconds: 60));
    if (resp.statusCode != 200) {
      throw HttpException('Erro ao baixar pacote (HTTP ${resp.statusCode}).', uri: uri);
    }

    final total = resp.contentLength ?? expectedSizeBytes ?? 0;
    var received = 0;
    final sink = partial.openWrite();
    try {
      await for (final chunk in resp.stream.timeout(const Duration(seconds: 45))) {
        received += chunk.length;
        if (expectedSizeBytes != null && expectedSizeBytes > 0 && received > expectedSizeBytes) {
          throw StateError('Arquivo excedeu o tamanho esperado ($expectedSizeBytes bytes).');
        }
        sink.add(chunk);
        if (onProgress != null && total > 0) {
          final pct = (received / total).clamp(0.0, 1.0);
          final mbRec = (received / (1024 * 1024)).toStringAsFixed(1);
          final mbTot = (total / (1024 * 1024)).toStringAsFixed(1);
          onProgress(pct, 'Baixando... $mbRec / $mbTot MB');
        }
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
  }

  Future<void> _verifyFile(
    File file,
    String expectedSha256,
    int? expectedSizeBytes,
    ProgressCallback? onProgress,
  ) async {
    final actualSize = await file.length();
    if (expectedSizeBytes != null && expectedSizeBytes > 0 && actualSize != expectedSizeBytes) {
      await file.delete();
      throw StateError(
        'Tamanho divergente após download: esperado $expectedSizeBytes B, obtido $actualSize B.',
      );
    }

    if (expectedSha256.isNotEmpty) {
      onProgress?.call(1.0, 'Verificando integridade SHA-256...');
      final actualHash = await sha256File(file.path);
      if (actualHash != expectedSha256.toLowerCase()) {
        await file.delete();
        throw StateError(
          'SHA-256 inválido após download (esperado ${expectedSha256.substring(0, 12)}..., obtido ${actualHash.substring(0, 12)}...).',
        );
      }
    }
  }

  void dispose() => _client.close();
}
