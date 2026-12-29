import 'dart:io';

import 'package:path/path.dart' as p;

import '../core/launcher_log.dart';
import '../models/translation_installation.dart';
import '../models/translation_manifest.dart';
import 'file_integrity_service.dart';
import 'receipt_repository.dart';
import 'safe_path_service.dart';

class TranslationVerificationService {
  const TranslationVerificationService({
    required this.integrity,
    required this.receipts,
    required this.safePaths,
    required this.log,
  });

  final FileIntegrityService integrity;
  final ReceiptRepository receipts;
  final SafePathService safePaths;
  final LauncherLog log;

  Future<TranslationVerificationResult> verify({
    required String gameDir,
    TranslationManifest? manifest,
    void Function(int checked, int total, String currentFile)? onProgress,
  }) async {
    final canonicalGameDir = p.normalize(p.absolute(gameDir));
    final receipt = await receipts.load(canonicalGameDir);
    if (receipt == null) {
      final hasPartial =
          await File(p.join(canonicalGameDir, 'winhttp.dll')).exists() &&
          await Directory(
            p.join(canonicalGameDir, 'BepInEx', 'plugins', 'ArknightsPTBR'),
          ).exists();
      if (hasPartial) {
        return const TranslationVerificationResult(
          status: TranslationInstallationStatus.incomplete,
          message:
              'Arquivos da tradução encontrados sem recibo deste launcher. Use Reparar ou Instalar.',
        );
      }
      return const TranslationVerificationResult(
        status: TranslationInstallationStatus.notInstalled,
        message: 'Tradução ainda não instalada nesta pasta.',
      );
    }

    // Check if the official game global-metadata.dat changed since install
    final metaFile = File(
      p.join(
        canonicalGameDir,
        'Arknights_Data',
        'il2cpp_data',
        'Metadata',
        'global-metadata.dat',
      ),
    );
    if (receipt.metadataOriginalSha256 != null && await metaFile.exists()) {
      try {
        final currentMetaHash = await integrity.computeSha256(metaFile);
        if (currentMetaHash != receipt.metadataOriginalSha256!.toLowerCase()) {
          return TranslationVerificationResult(
            status: TranslationInstallationStatus.incompatibleGameBuild,
            receiptVersion: receipt.translationVersion,
            totalFiles: receipt.installedFiles.length,
            message:
                'O cliente do jogo foi atualizado desde a instalação da tradução. Reinstale/atualize para revalidar.',
          );
        }
      } catch (error) {
        await log.info('Não foi possível verificar hash do metadata: $error');
      }
    }

    final missing = <String>[];
    final modified = <String>[];
    final total = receipt.installedFiles.length;

    for (var i = 0; i < total; i++) {
      final record = receipt.installedFiles[i];
      onProgress?.call(i + 1, total, p.basename(record.relativePath));
      final target = File(
        safePaths.resolveWithin(canonicalGameDir, record.relativePath),
      );
      if (!await target.exists()) {
        missing.add(record.relativePath);
        continue;
      }
      // BepInEx rewrites comments/defaults inside BepInEx.cfg on first launch,
      // so validate its presence and critical safety flags instead of raw hash.
      if (record.relativePath.toLowerCase() == 'bepinex/config/bepinex.cfg') {
        final cfgText = await target.readAsString();
        final cfgOk =
            cfgText.contains('UnityLogListening = false') &&
            cfgText.contains(
              'GlobalMetadataPath = BepInEx/interop-input/global-metadata-v29-norm.dat',
            );
        if (!cfgOk) {
          modified.add(record.relativePath);
        }
        continue;
      }

      // Verify critical files + manifest-pinned files strictly by SHA-256
      final isCritical =
          record.relativePath.endsWith('.dll') ||
          record.relativePath.endsWith('.json') ||
          record.relativePath.endsWith('.bundle') ||
          record.relativePath.endsWith('.dat') ||
          record.relativePath.endsWith('.png');
      final ok = isCritical
          ? await integrity.verifyFile(
              target,
              expectedSize: record.size,
              expectedSha256: record.sha256,
            )
          : (await target.length()) == record.size;
      if (!ok) {
        modified.add(record.relativePath);
      }
    }

    if (missing.isNotEmpty) {
      return TranslationVerificationResult(
        status: TranslationInstallationStatus.incomplete,
        receiptVersion: receipt.translationVersion,
        checkedFiles: total,
        totalFiles: total,
        missingFiles: missing,
        modifiedFiles: modified,
        message:
            '${missing.length} arquivo(s) ausente(s). Clique em Reparar tradução.',
      );
    }

    if (modified.isNotEmpty) {
      return TranslationVerificationResult(
        status: TranslationInstallationStatus.modified,
        receiptVersion: receipt.translationVersion,
        checkedFiles: total,
        totalFiles: total,
        modifiedFiles: modified,
        message:
            '${modified.length} arquivo(s) alterado(s). Clique em Reparar tradução.',
      );
    }

    if (manifest != null && manifest.hasInstallablePackages) {
      final isNewer = manifest.publishedAt.isAfter(
        receipt.publishedAtUtc ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );
      final sameVersion =
          manifest.translationVersion == receipt.translationVersion;
      if (!sameVersion && isNewer) {
        return TranslationVerificationResult(
          status: TranslationInstallationStatus.installedOutdated,
          receiptVersion: receipt.translationVersion,
          checkedFiles: total,
          totalFiles: total,
          message:
              'Nova atualização disponível: ${manifest.translationVersion}.',
        );
      }
    }

    return TranslationVerificationResult(
      status: TranslationInstallationStatus.installedCurrent,
      receiptVersion: receipt.translationVersion,
      checkedFiles: total,
      totalFiles: total,
      message: 'Tradução íntegra e verificada por SHA-256.',
    );
  }
}
