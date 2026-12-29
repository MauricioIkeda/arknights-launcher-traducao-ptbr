import 'dart:convert';
import 'dart:io';

import '../core/app_paths.dart';
import '../core/launcher_log.dart';
import '../models/install_receipt.dart';

class ReceiptRepository {
  const ReceiptRepository(this.paths, this.log);

  final AppPaths paths;
  final LauncherLog log;

  Future<InstallReceipt?> load(String canonicalGameDir) async {
    final file = paths.receiptFileFor(canonicalGameDir);
    if (!await file.exists()) return null;
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return InstallReceipt.fromJson(Map<String, dynamic>.from(decoded));
    } catch (error, stackTrace) {
      await log.error(
        'Falha ao ler recibo de instalação.',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<void> save(InstallReceipt receipt) async {
    final file = paths.receiptFileFor(receipt.canonicalGameDir);
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    final encoded =
        '${const JsonEncoder.withIndent('  ').convert(receipt.toJson())}\n';
    await temp.writeAsString(encoded, flush: true);
    if (await file.exists()) {
      await file.delete();
    }
    await temp.rename(file.path);
  }

  Future<void> delete(String canonicalGameDir) async {
    final file = paths.receiptFileFor(canonicalGameDir);
    if (await file.exists()) {
      await file.delete();
    }
  }
}
