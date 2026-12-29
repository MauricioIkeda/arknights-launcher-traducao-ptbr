import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../core/app_paths.dart';
import '../core/launcher_log.dart';
import '../core/trusted_http_client.dart';

class DownloadService {
  DownloadService(this.paths, this.log);

  static const Set<String> allowedHosts = {
    'github.com',
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
    'raw.githubusercontent.com',
  };

  final AppPaths paths;
  final LauncherLog log;

  static Uri validateHttpsUrl(String url) {
    final uri = Uri.parse(url.trim());
    if (uri.scheme != 'https') {
      throw FormatException('Apenas downloads HTTPS são permitidos: $url');
    }
    if (!allowedHosts.contains(uri.host.toLowerCase())) {
      throw FormatException('Host de download não autorizado: ${uri.host}');
    }
    return uri;
  }

  Future<File> downloadVerified({
    required String url,
    required String fileName,
    required int expectedSize,
    required String expectedSha256,
    Directory? destinationDir,
    void Function(int received, int total)? onProgress,
  }) async {
    final uri = validateHttpsUrl(url);
    final dir = destinationDir ?? paths.staging;
    await dir.create(recursive: true);

    final finalFile = File(p.join(dir.path, fileName));
    final expectedLower = expectedSha256.trim().toLowerCase();

    // Reuse cached file only if exact size and SHA-256 already match.
    if (await finalFile.exists()) {
      final existingSize = await finalFile.length();
      if (existingSize == expectedSize) {
        final digest = await sha256.bind(finalFile.openRead()).first;
        if (digest.toString().toLowerCase() == expectedLower) {
          onProgress?.call(expectedSize, expectedSize);
          return finalFile;
        }
      }
      await finalFile.delete();
    }

    final partFile = File('${finalFile.path}.part');
    if (await partFile.exists()) {
      await partFile.delete();
    }

    final client = TrustedHttpClientFactory.create();
    try {
      await log.info('Baixando $fileName de ${uri.host}...');
      var currentUri = uri;
      HttpClientResponse? response;
      for (var redirects = 0; redirects < 6; redirects++) {
        final request = await client.getUrl(currentUri);
        request.followRedirects = false;
        final res = await request.close();
        if (res.isRedirect &&
            res.headers.value(HttpHeaders.locationHeader) != null) {
          final next = currentUri.resolve(
            res.headers.value(HttpHeaders.locationHeader)!,
          );
          validateHttpsUrl(next.toString());
          await res.drain<void>();
          currentUri = next;
          continue;
        }
        response = res;
        break;
      }

      if (response == null) {
        throw HttpException(
          'Excesso de redirecionamentos ao baixar $fileName.',
        );
      }
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Falha HTTP ${response.statusCode} ao baixar $fileName.',
        );
      }

      final sink = partFile.openWrite();
      var received = 0;
      try {
        await for (final chunk in response) {
          received += chunk.length;
          if (received > expectedSize) {
            throw FormatException(
              'Download de $fileName excedeu o tamanho esperado ($expectedSize bytes).',
            );
          }
          sink.add(chunk);
          onProgress?.call(received, expectedSize);
        }
      } finally {
        await sink.flush();
        await sink.close();
      }

      if (received != expectedSize) {
        throw FormatException(
          'Tamanho divergente para $fileName: $received != $expectedSize bytes.',
        );
      }

      final actualDigest = await sha256.bind(partFile.openRead()).first;
      if (actualDigest.toString().toLowerCase() != expectedLower) {
        throw FormatException('SHA-256 inválido para $fileName.');
      }

      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await partFile.rename(finalFile.path);
      await log.info(
        'Download verificado com SHA-256: $fileName ($expectedSize bytes).',
      );
      return finalFile;
    } catch (error) {
      if (await partFile.exists()) {
        await partFile.delete();
      }
      rethrow;
    } finally {
      client.close(force: true);
    }
  }
}
