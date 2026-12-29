import 'dart:io';

import 'package:crypto/crypto.dart';

class FileDigest {
  const FileDigest({required this.size, required this.sha256});

  final int size;
  final String sha256;
}

class FileIntegrityService {
  const FileIntegrityService();

  Future<FileDigest> computeDigest(File file) async {
    final size = await file.length();
    final digest = await sha256.bind(file.openRead()).first;
    return FileDigest(size: size, sha256: digest.toString().toLowerCase());
  }

  Future<String> computeSha256(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString().toLowerCase();
  }

  Future<bool> verifyFile(
    File file, {
    required int expectedSize,
    required String expectedSha256,
  }) async {
    if (!await file.exists()) return false;
    final actual = await computeDigest(file);
    return actual.size == expectedSize &&
        actual.sha256 == expectedSha256.trim().toLowerCase();
  }
}
