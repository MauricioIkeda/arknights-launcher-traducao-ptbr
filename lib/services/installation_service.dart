import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../core/app_paths.dart';
import '../core/launcher_log.dart';
import '../models/install_receipt.dart';
import '../models/translation_manifest.dart';
import 'file_integrity_service.dart';
import 'metadata_v29_normalizer.dart';
import 'receipt_repository.dart';
import 'safe_path_service.dart';

class UninstallResult {
  const UninstallResult({
    required this.removedFiles,
    required this.restoredOriginals,
    required this.preservedModifiedFiles,
  });

  final int removedFiles;
  final int restoredOriginals;
  final List<String> preservedModifiedFiles;

  bool get isComplete => preservedModifiedFiles.isEmpty;
}

class InstallationService {
  const InstallationService({
    required this.paths,
    required this.log,
    required this.integrity,
    required this.safePaths,
    required this.receipts,
  });

  static const String normalizedMetadataRelPath =
      'BepInEx/interop-input/global-metadata-v29-norm.dat';
  static const String bepinexConfigRelPath = 'BepInEx/config/BepInEx.cfg';

  final AppPaths paths;
  final LauncherLog log;
  final FileIntegrityService integrity;
  final SafePathService safePaths;
  final ReceiptRepository receipts;

  Future<InstallReceipt> installFromArchives({
    required String gameDir,
    required TranslationManifest manifest,
    required File bepinexZip,
    required File unityLibsZip,
    required File translationZip,
    void Function(String step, double progress)? onProgress,
  }) async {
    final canonicalGameDir = p.normalize(p.absolute(gameDir));
    final txId = DateTime.now().toUtc().millisecondsSinceEpoch.toString();
    final txDir = Directory(
      p.join(paths.transactionsDirFor(canonicalGameDir).path, txId),
    );
    final stageDir = Directory(p.join(txDir.path, 'stage'));
    final backupDir = paths.originalsDirFor(canonicalGameDir);
    await stageDir.create(recursive: true);
    await backupDir.create(recursive: true);

    final previousReceipt = await receipts.load(canonicalGameDir);
    final previouslyOwned = <String>{
      for (final r
          in previousReceipt?.installedFiles ?? const <InstalledFileRecord>[])
        r.relativePath.toLowerCase(),
    };

    final backedUp = <String>{
      ...(previousReceipt?.backedUpOriginals ?? const <String>[]),
    };
    final installedBeforeFailure = <String>[];
    final createdDirs = <String>{
      ...(previousReceipt?.createdDirectories ?? const <String>[]),
    };

    try {
      onProgress?.call('Extraindo BepInEx em área segura...', 0.15);
      await _extractZipSafely(bepinexZip, stageDir);

      onProgress?.call('Copiando bibliotecas Unity...', 0.35);
      final unityLibsStage = File(
        safePaths.resolveWithin(
          stageDir.path,
          'BepInEx/unity-libs/2021.3.39.zip',
        ),
      );
      await unityLibsStage.parent.create(recursive: true);
      await unityLibsZip.copy(unityLibsStage.path);

      onProgress?.call('Extraindo tradução PT-BR...', 0.55);
      final pluginsStage = Directory(
        p.join(stageDir.path, 'BepInEx', 'plugins'),
      );
      await pluginsStage.create(recursive: true);
      await _extractZipSafely(translationZip, pluginsStage);

      onProgress?.call('Preparando metadata IL2CPP v29...', 0.68);
      final normDestStage = File(
        safePaths.resolveWithin(stageDir.path, normalizedMetadataRelPath),
      );
      final metaResult = await MetadataV29Normalizer.writeNormalizedMetadata(
        gameDir: canonicalGameDir,
        destinationPath: normDestStage.path,
      );

      onProgress?.call('Aplicando configuração segura do BepInEx...', 0.74);
      final cfgStage = File(
        safePaths.resolveWithin(stageDir.path, bepinexConfigRelPath),
      );
      await cfgStage.parent.create(recursive: true);
      await cfgStage.writeAsString(_buildBepInExConfig(), flush: true);

      // Verify manifest file pins inside stage before touching gameDir
      if (manifest.files.isNotEmpty) {
        onProgress?.call('Conferindo hashes do pacote extraído...', 0.78);
        for (final entry in manifest.files.entries) {
          final stageRel = 'BepInEx/plugins/${entry.key}';
          final stagedFile = File(
            safePaths.resolveWithin(stageDir.path, stageRel),
          );
          final ok = await integrity.verifyFile(
            stagedFile,
            expectedSize: entry.value.size,
            expectedSha256: entry.value.sha256,
          );
          if (!ok) {
            throw FormatException(
              'Arquivo do pacote falhou na verificação SHA-256: ${entry.key}',
            );
          }
        }
      }

      // Collect staged files
      final stagedFiles = <File>[];
      await for (final entity in stageDir.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File) stagedFiles.add(entity);
      }
      stagedFiles.sort((a, b) => a.path.compareTo(b.path));

      final installedRecords = <InstalledFileRecord>[];
      onProgress?.call('Aplicando arquivos de forma atômica...', 0.82);

      for (var i = 0; i < stagedFiles.length; i++) {
        final src = stagedFiles[i];
        final rel = safePaths.normalizeRelative(
          p.relative(src.path, from: stageDir.path),
        );
        final destPath = safePaths.resolveWithin(canonicalGameDir, rel);
        final dest = File(destPath);

        // Track directories created for clean uninstall later
        var parentDir = dest.parent;
        while (p.isWithin(canonicalGameDir, parentDir.path)) {
          final relDir = safePaths.normalizeRelative(
            p.relative(parentDir.path, from: canonicalGameDir),
          );
          if (!await parentDir.exists()) {
            createdDirs.add(relDir);
          }
          parentDir = parentDir.parent;
        }

        // Back up pre-existing foreign files not owned by our receipt
        if (await dest.exists() &&
            !previouslyOwned.contains(rel.toLowerCase())) {
          final backupTarget = File(
            safePaths.resolveWithin(backupDir.path, rel),
          );
          if (!await backupTarget.exists()) {
            await backupTarget.parent.create(recursive: true);
            await dest.copy(backupTarget.path);
          }
          backedUp.add(rel);
        }

        await dest.parent.create(recursive: true);
        final tempDest = File('$destPath.ak_tmp');
        await src.copy(tempDest.path);
        if (await dest.exists()) {
          await dest.delete();
        }
        await tempDest.rename(destPath);
        installedBeforeFailure.add(rel);

        final digest = await integrity.computeDigest(dest);
        installedRecords.add(
          InstalledFileRecord(
            relativePath: rel,
            size: digest.size,
            sha256: digest.sha256,
          ),
        );

        if (stagedFiles.isNotEmpty) {
          final frac = 0.82 + (0.13 * ((i + 1) / stagedFiles.length));
          onProgress?.call('Validando arquivos instalados...', frac);
        }
      }

      // Remove stale files previously owned by our receipt but no longer in the new release
      final newRelSet = {
        for (final r in installedRecords) r.relativePath.toLowerCase(),
      };
      for (final old
          in previousReceipt?.installedFiles ?? const <InstalledFileRecord>[]) {
        if (newRelSet.contains(old.relativePath.toLowerCase())) continue;
        final oldPath = safePaths.resolveWithin(
          canonicalGameDir,
          old.relativePath,
        );
        final oldFile = File(oldPath);
        if (await oldFile.exists()) {
          final ok = await integrity.verifyFile(
            oldFile,
            expectedSize: old.size,
            expectedSha256: old.sha256,
          );
          if (ok) {
            await oldFile.delete();
          }
        }
      }

      // Verify every single installed file on disk before committing receipt
      onProgress?.call('Finalizando recibo de integridade...', 0.97);
      for (final record in installedRecords) {
        final target = File(
          safePaths.resolveWithin(canonicalGameDir, record.relativePath),
        );
        final ok = await integrity.verifyFile(
          target,
          expectedSize: record.size,
          expectedSha256: record.sha256,
        );
        if (!ok) {
          throw FileSystemException(
            'Verificação pós-instalação falhou.',
            record.relativePath,
          );
        }
      }

      final receipt = InstallReceipt(
        schemaVersion: 2,
        installationId: paths.installationIdFor(canonicalGameDir),
        canonicalGameDir: canonicalGameDir,
        translationVersion: manifest.translationVersion,
        gameVersion: manifest.gameVersion,
        sourceHash: manifest.sourceHash,
        publishedAtUtc: manifest.publishedAt,
        installedAtUtc: DateTime.now().toUtc(),
        metadataOriginalSha256: metaResult['source_sha256'] as String?,
        metadataNormalizedSha256: metaResult['output_sha256'] as String?,
        installedFiles: installedRecords,
        backedUpOriginals: backedUp.toList()..sort(),
        createdDirectories: createdDirs.toList()..sort(),
      );
      await receipts.save(receipt);
      await log.info(
        'Instalação concluída: ${manifest.translationVersion} '
        '(${installedRecords.length} arquivos verificados).',
      );
      onProgress?.call('Instalação concluída com sucesso!', 1.0);
      return receipt;
    } catch (error, stackTrace) {
      await log.error(
        'Falha durante a instalação; iniciando rollback automático.',
        error: error,
        stackTrace: stackTrace,
      );
      await _rollback(
        canonicalGameDir: canonicalGameDir,
        backupDir: backupDir,
        installedFiles: installedBeforeFailure,
        backedUpOriginals: backedUp,
        createdDirs: createdDirs,
      );
      rethrow;
    } finally {
      if (await txDir.exists()) {
        try {
          await txDir.delete(recursive: true);
        } catch (_) {
          // Best-effort cleanup of temp staging.
        }
      }
    }
  }

  Future<UninstallResult> uninstall(String gameDir) async {
    final canonicalGameDir = p.normalize(p.absolute(gameDir));
    final receipt = await receipts.load(canonicalGameDir);
    if (receipt == null) {
      throw const FileSystemException(
        'Nenhum recibo de instalação encontrado para esta pasta.',
      );
    }

    final backupDir = paths.originalsDirFor(canonicalGameDir);
    final preserved = <String>[];
    var removed = 0;
    var restored = 0;

    final backedUpSet = {
      for (final b in receipt.backedUpOriginals) b.toLowerCase(),
    };

    for (final record in receipt.installedFiles) {
      final target = File(
        safePaths.resolveWithin(canonicalGameDir, record.relativePath),
      );
      if (!await target.exists()) continue;

      final isMutableOwnedConfig =
          record.relativePath.toLowerCase() == 'bepinex/config/bepinex.cfg' &&
          (await target.readAsString()).contains(
            'GlobalMetadataPath = $normalizedMetadataRelPath',
          );
      final matchesReceipt =
          isMutableOwnedConfig ||
          await integrity.verifyFile(
            target,
            expectedSize: record.size,
            expectedSha256: record.sha256,
          );
      if (!matchesReceipt) {
        preserved.add(record.relativePath);
        continue;
      }

      if (backedUpSet.contains(record.relativePath.toLowerCase())) {
        final orig = File(
          safePaths.resolveWithin(backupDir.path, record.relativePath),
        );
        if (await orig.exists()) {
          await orig.copy(target.path);
          restored++;
          continue;
        }
      }

      await target.delete();
      removed++;
    }

    // Restore any backed-up originals that weren't in installedFiles
    for (final rel in receipt.backedUpOriginals) {
      final target = File(safePaths.resolveWithin(canonicalGameDir, rel));
      final orig = File(safePaths.resolveWithin(backupDir.path, rel));
      if (!await target.exists() && await orig.exists()) {
        await target.parent.create(recursive: true);
        await orig.copy(target.path);
        restored++;
      }
    }

    // Remove runtime-generated artifacts only on a clean full uninstall
    if (preserved.isEmpty) {
      for (final relFile in _runtimeGeneratedFiles) {
        final file = File(safePaths.resolveWithin(canonicalGameDir, relFile));
        if (await file.exists()) {
          await file.delete();
        }
      }
      for (final relDir in _runtimeGeneratedDirs) {
        final dir = Directory(
          safePaths.resolveWithin(canonicalGameDir, relDir),
        );
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      }
    }

    // Remove empty created directories deepest-first
    final sortedDirs = List<String>.from(receipt.createdDirectories)
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final relDir in sortedDirs) {
      final dir = Directory(safePaths.resolveWithin(canonicalGameDir, relDir));
      if (await dir.exists()) {
        try {
          if (await dir.list().isEmpty) {
            await dir.delete();
          }
        } catch (_) {
          // Leave non-empty directories intact.
        }
      }
    }
    for (final emptyDirRel in const ['BepInEx/plugins', 'BepInEx', 'dotnet']) {
      final emptyDir = Directory(
        safePaths.resolveWithin(canonicalGameDir, emptyDirRel),
      );
      if (preserved.isEmpty && await emptyDir.exists()) {
        try {
          if (await emptyDir.list().isEmpty) {
            await emptyDir.delete();
          }
        } catch (_) {
          // Leave non-empty directories intact.
        }
      }
    }

    if (preserved.isEmpty) {
      await receipts.delete(canonicalGameDir);
      if (await backupDir.exists()) {
        await backupDir.delete(recursive: true);
      }
      await log.info(
        'Tradução removida completamente ($removed removidos, $restored restaurados).',
      );
    } else {
      await log.info(
        'Remoção parcial: ${preserved.length} arquivo(s) modificado(s) externamente foram preservados.',
      );
    }

    return UninstallResult(
      removedFiles: removed,
      restoredOriginals: restored,
      preservedModifiedFiles: preserved,
    );
  }

  Future<void> _rollback({
    required String canonicalGameDir,
    required Directory backupDir,
    required List<String> installedFiles,
    required Set<String> backedUpOriginals,
    required Set<String> createdDirs,
  }) async {
    for (final rel in installedFiles.reversed) {
      try {
        final target = File(safePaths.resolveWithin(canonicalGameDir, rel));
        if (backedUpOriginals.contains(rel)) {
          final orig = File(safePaths.resolveWithin(backupDir.path, rel));
          if (await orig.exists()) {
            await target.parent.create(recursive: true);
            await orig.copy(target.path);
            continue;
          }
        }
        if (await target.exists()) {
          await target.delete();
        }
      } catch (_) {
        // Continue restoring remaining files.
      }
    }
    final sortedDirs = createdDirs.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final relDir in sortedDirs) {
      try {
        final dir = Directory(
          safePaths.resolveWithin(canonicalGameDir, relDir),
        );
        if (await dir.exists() && await dir.list().isEmpty) {
          await dir.delete();
        }
      } catch (_) {
        // Ignore cleanup failure during rollback.
      }
    }
  }

  Future<void> _extractZipSafely(
    File zipFile,
    Directory targetDir, {
    bool stripSingleRoot = false,
  }) async {
    final bytes = await zipFile.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);

    String? commonRoot;
    if (stripSingleRoot) {
      final roots = <String>{};
      for (final file in archive) {
        final norm = file.name.replaceAll('\\', '/');
        final first = norm
            .split('/')
            .firstWhere((s) => s.isNotEmpty, orElse: () => '');
        if (first.isNotEmpty) roots.add(first);
      }
      if (roots.length == 1) {
        commonRoot = '${roots.first}/';
      }
    }

    for (final entry in archive) {
      if (!entry.isFile) continue;
      var entryName = entry.name.replaceAll('\\', '/');
      if (commonRoot != null && entryName.startsWith(commonRoot)) {
        entryName = entryName.substring(commonRoot.length);
      }
      if (entryName.isEmpty) continue;
      final outPath = safePaths.resolveWithin(targetDir.path, entryName);
      final outFile = File(outPath);
      await outFile.parent.create(recursive: true);
      final content = entry.content as List<int>;
      await outFile.writeAsBytes(content, flush: true);
    }
  }

  static const List<String> _runtimeGeneratedFiles = [
    'BepInEx/LogOutput.log',
    'BepInEx/ErrorLog.log',
    'BepInEx/plugins/ArknightsPTBR/runtime-hits.jsonl',
    'BepInEx/plugins/ArknightsPTBR/runtime-seen-sample.txt',
    'BepInEx/plugins/ArknightsPTBR/runtime-story-context.jsonl',
    'BepInEx/plugins/ArknightsPTBR/runtime-story-selftest.json',
    'BepInEx/plugins/ArknightsPTBR/runtime-status.json',
    'BepInEx/plugins/ArknightsPTBR/font-audit.json',
  ];

  static const List<String> _runtimeGeneratedDirs = [
    'BepInEx/interop',
    'BepInEx/cache',
    'BepInEx/unity-libs',
    'BepInEx/interop-input',
    'BepInEx/config',
  ];

  static String describeUserFriendlyError(Object error) {
    if (error is PathAccessException) {
      return 'Não foi possível acessar ou remover um arquivo porque o Arknights ainda está em execução (ele pode estar rodando em segundo plano no Gerenciador de Tarefas preparando a tradução). Encerre o processo Arknights.exe no Gerenciador de Tarefas e tente novamente.';
    }
    if (error is FileSystemException) {
      final code = error.osError?.errorCode;
      if (code == 5 || code == 32) {
        return 'Não foi possível acessar ou remover um arquivo porque o Arknights ainda está em execução (ele pode estar rodando em segundo plano no Gerenciador de Tarefas preparando a tradução). Encerre o processo Arknights.exe no Gerenciador de Tarefas e tente novamente.';
      }
    }
    return error.toString();
  }

  static String _buildBepInExConfig() =>
      '''
[Caching]
EnableAssemblyCache = true

[Harmony.Logger]
LogChannels = Warn, Error

[IL2CPP]
UpdateInteropAssemblies = true
UnityBaseLibrariesSource = 2021.3.39.zip
GlobalMetadataPath = $normalizedMetadataRelPath
ScanMethodRefs = true
DumpDummyAssemblies = false
IL2CPPInteropAssembliesPath = {BepInEx}

[Logging]
UnityLogListening = false

[Logging.Console]
Enabled = false

[Logging.Disk]
AppendLog = false
Enabled = true
LogLevels = Fatal, Error, Warning, Message, Info
InstantFlushing = true
ConcurrentFileLimit = 2
WriteUnityLog = false

[Preloader]
HarmonyBackend = auto
DumpAssemblies = false
LoadDumpedAssemblies = false
BreakBeforeLoadAssemblies = false
''';

  static Future<String> sha256OfFile(File file) async =>
      (await sha256.bind(file.openRead()).first).toString().toLowerCase();
}
