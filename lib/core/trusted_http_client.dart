import 'dart:io';

import 'package:flutter/services.dart';

class TrustedHttpClientFactory {
  static const _certificateAsset = 'assets/certificates/cacert.pem';
  static Uint8List? _certificateBytes;

  static Future<void> initialize() async {
    final data = await rootBundle.load(_certificateAsset);
    _certificateBytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
  }

  /// Permite inicializar em testes unitários sem bundle Flutter.
  static void initializeForTesting() {
    _certificateBytes ??= Uint8List(0);
  }

  static HttpClient create() {
    final bytes = _certificateBytes;
    final context = SecurityContext(withTrustedRoots: true);
    if (bytes != null && bytes.isNotEmpty) {
      context.setTrustedCertificatesBytes(bytes);
    }
    final client = HttpClient(context: context);
    client.connectionTimeout = const Duration(seconds: 15);
    client.idleTimeout = const Duration(seconds: 30);
    client.userAgent = 'Arknights-Launcher-Traducao-PTBR/1.0';
    return client;
  }
}
