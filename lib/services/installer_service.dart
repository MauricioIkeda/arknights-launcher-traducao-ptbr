import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../models/install_receipt.dart';
import 'download_service.dart';
import 'metadata_v29_normalizer.dart';

class VerifyResult {
  const VerifyResult({
    required this.installed,
    required this.ok,
    required this.officialFilesChecked,
    required this.ownedFilesChecked,
    required this.issues,
    this.translationVersion,
  });

  final bool installed;
  final bool ok;
  final int officialFilesChecked;
  final int ownedFilesChecked;
  final List<String> issues;
  final String? translationVersion;
}

class UninstallResult {
  const UninstallResult({
    required this.uninstalled,
    required this.ok,
    required this.removed,
    required this.skippedModified,
    required this.officialIssues,
  });

  final bool uninstalled;
  final bool ok;
  final int removed;
  final List<String> skippedModified;
  final List<String> officialIssues;
}

/// Instalador/verificador/desinstalador interoperável com tools/ak_installer/installer.py.
class InstallerService {
  static const String metadataNormRel = 'BepInEx/interop-input/global-metadata-v29-norm.dat';
  static const String bepinexCfgRel = 'BepInEx/config/BepInEx.cfg';
  static const String unityLibsRel = 'BepInEx/unity-libs/2021.3.39.zip';
  static const String pluginRelDir = 'BepInEx/plugins/ArknightsPTBR';

  static const List<String> officialBaselineFiles = [
    'Arknights.exe',
    'GameAssembly.dll',
    'UnityPlayer.dll',
    'Arknights_Data/il2cpp_data/Metadata/global-metadata.dat',
    'Arknights_Data/StreamingAssets/AB/Windows/hot_update_list.json',
    'Arknights_Data/PersistentData/Bundles/hot_update_list.json',
  ];

  static const List<String> generatedRuntimeDirs = [
    'BepInEx/interop',
    'BepInEx/cache',
    'BepInEx/unity-libs',
    'BepInEx/interop-input',
    'BepInEx/config',
  ];

  static const List<String> generatedRuntimeFiles = [
    'BepInEx/LogOutput.log',
    'BepInEx/ErrorLog.log',
    'BepInEx/plugins/ArknightsPTBR/runtime-hits.jsonl',
    'BepInEx/plugins/ArknightsPTBR/runtime-seen-sample.txt',
    'BepInEx/plugins/ArknightsPTBR/runtime-story-context.jsonl',
    'BepInEx/plugins/ArknightsPTBR/runtime-story-selftest.json',
    'BepInEx/plugins/ArknightsPTBR/font-audit.json',
  ];

  static bool isWithin(String candidate, String parent) {
    final normParent = p.normalize(p.absolute(parent)).toLowerCase();
    final normCand = p.normalize(p.absolute(candidate)).toLowerCase();
    return normCand == normParent || normCand.startsWith('$normParent${Platform.pathSeparator}');
  }

  static void assertSafeRelativeZipPath(String rawName) {
    final rel = rawName.replaceAll('\\', '/');
    if (rel.startsWith('/') || rel.contains(':')) {
      throw FormatException('Entrada insegura no zip (caminho absoluto): $rawName');
    }
    final parts = rel.split('/');
    if (parts.contains('..')) {
      throw FormatException('Entrada insegura no zip (path traversal): $rawName');
    }
  }

  static String renderBepInExCfg() =>
      '[Caching]\n'
      'EnableAssemblyCache = true\n\n'
      '[Harmony.Logger]\n'
      'LogChannels = Warn, Error\n\n'
      '[IL2CPP]\n'
      'UpdateInteropAssemblies = true\n'
      'UnityBaseLibrariesSource = 2021.3.39.zip\n'
      'GlobalMetadataPath = $metadataNormRel\n'
      'ScanMethodRefs = true\n'
      'DumpDummyAssemblies = false\n'
      'IL2CPPInteropAssembliesPath = {BepInEx}\n\n'
      '[Logging]\n'
      'UnityLogListening = false\n\n'
      '[Logging.Console]\n'
      'Enabled = false\n\n'
      '[Logging.Disk]\n'
      'AppendLog = false\n'
      'Enabled = true\n'
      'LogLevels = Fatal, Error, Warning, Message, Info\n'
      'InstantFlushing = true\n'
      'ConcurrentFileLimit = 2\n'
      'WriteUnityLog = false\n\n'
      '[Preloader]\n'
      'HarmonyBackend = auto\n'
      'DumpAssemblies = false\n'
      'LoadDumpedAssemblies = false\n'
      'BreakBeforeLoadAssemblies = false\n';

  Future<Map<String, OfficialFileBaseline>> collectOfficialBaseline(String gameDir) async {
    final out = <String, OfficialFileBaseline>{};
    for (final rel in officialBaselineFiles) {
      final f = File(p.join(gameDir, rel));
      if (await f.exists()) {
        out[rel] = OfficialFileBaseline(
          sha256: await DownloadService.sha256File(f.path),
          bytes: await f.length(),
        );
      }
    }
    return out;
  }

  Future<InstallReceipt> installFromArchives({
    required String gameDir,
    required String translationZipPath,
    required String translationVersion,
    String? bepinexZipPath,
    String? unityLibsZipPath,
    bool preserveExistingRuntimeIfNoBepInEx = true,
    ProgressCallback? onProgress,
  }) async {
    final root = p.normalize(p.absolute(gameDir));
    final existing = await InstallReceipt.readFromGameDir(root);
    if (existing == null && File(p.join(root, 'winhttp.dll')).existsSync()) {
      throw StateError(
        'winhttp.dll já existe sem recibo arknights-ptbr.install.json. '
        'Remova mods externos antes de instalar.',
      );
    }

    final officialBaseline = (existing != null && existing.officialBaseline.isNotEmpty)
        ? existing.officialBaseline
        : await collectOfficialBaseline(root);

    final tracked = <String, TrackedOwnedFile>{};
    if (existing != null && preserveExistingRuntimeIfNoBepInEx && bepinexZipPath == null) {
      for (final f in existing.files) {
        if (!f.path.startsWith('$pluginRelDir/')) {
          tracked[f.path] = f;
        }
      }
    }

    // 1. Extrai BepInEx se fornecido
    var bepinexName = existing?.bepinexArchive ?? 'BepInEx-6.0.0-be.793';
    if (bepinexZipPath != null) {
      onProgress?.call(0.15, 'Extraindo BepInEx 6 IL2CPP...');
      bepinexName = p.basename(bepinexZipPath);
      final bytes = await File(bepinexZipPath).readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);
      for (final entry in archive) {
        if (!entry.isFile) continue;
        assertSafeRelativeZipPath(entry.name);
        final rel = entry.name.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
        final destPath = p.join(root, rel);
        if (!isWithin(destPath, root)) {
          throw FormatException('Destino fora da pasta do jogo: $destPath');
        }
        final destFile = File(destPath);
        await destFile.parent.create(recursive: true);
        final content = entry.content as List<int>;
        await destFile.writeAsBytes(content, flush: true);
        tracked[rel] = TrackedOwnedFile(
          path: rel,
          sha256: await DownloadService.sha256File(destPath),
          bytes: content.length,
          role: 'bepinex',
        );
      }
    }

    // 2. Copia unity-libs locais se fornecido
    if (unityLibsZipPath != null) {
      onProgress?.call(0.35, 'Instalando unity-libs locais...');
      final destPath = p.join(root, unityLibsRel);
      final destFile = File(destPath);
      await destFile.parent.create(recursive: true);
      await File(unityLibsZipPath).copy(destPath);
      tracked[unityLibsRel] = TrackedOwnedFile(
        path: unityLibsRel,
        sha256: await DownloadService.sha256File(destPath),
        bytes: await destFile.length(),
        role: 'unity-libs',
      );
    }

    // 3. Gera cópia normalizada do global-metadata.dat v29 (92B -> 88B)
    var metaInfo = existing?.metadataNormalization ?? <String, dynamic>{};
    if (bepinexZipPath != null || !File(p.join(root, metadataNormRel)).existsSync()) {
      onProgress?.call(0.50, 'Normalizando metadados IL2CPP (não-destrutivo)...');
      metaInfo = await MetadataV29Normalizer.writeNormalizedMetadata(
        gameDir: root,
        destinationPath: p.join(root, metadataNormRel),
      );
      tracked[metadataNormRel] = TrackedOwnedFile(
        path: metadataNormRel,
        sha256: metaInfo['output_sha256'] as String,
        bytes: metaInfo['output_bytes'] as int,
        role: 'metadata-norm',
        sourceSha256: metaInfo['source_sha256'] as String?,
      );
    }

    // 4. Grava BepInEx.cfg
    if (bepinexZipPath != null || !File(p.join(root, bepinexCfgRel)).existsSync()) {
      final cfgFile = File(p.join(root, bepinexCfgRel));
      await cfgFile.parent.create(recursive: true);
      await cfgFile.writeAsString(renderBepInExCfg());
      tracked[bepinexCfgRel] = TrackedOwnedFile(
        path: bepinexCfgRel,
        sha256: await DownloadService.sha256File(cfgFile.path),
        bytes: await cfgFile.length(),
        role: 'config',
        mutable: true,
      );
    }

    // 5. Extrai release .zip da tradução (espera entradas ArknightsPTBR/... ou diretas)
    onProgress?.call(0.70, 'Instalando tradução PT-BR ($translationVersion)...');
    final trBytes = await File(translationZipPath).readAsBytes();
    final trArchive = ZipDecoder().decodeBytes(trBytes);
    for (final entry in trArchive) {
      if (!entry.isFile) continue;
      assertSafeRelativeZipPath(entry.name);
      var innerRel = entry.name.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
      if (innerRel.startsWith('ArknightsPTBR/')) {
        innerRel = innerRel.substring('ArknightsPTBR/'.length);
      }
      final rel = '$pluginRelDir/$innerRel';
      final destPath = p.join(root, rel);
      if (!isWithin(destPath, root)) {
        throw FormatException('Destino fora da pasta do jogo: $destPath');
      }
      final destFile = File(destPath);
      await destFile.parent.create(recursive: true);
      final content = entry.content as List<int>;
      await destFile.writeAsBytes(content, flush: true);
      final role = innerRel.endsWith('.dll')
          ? 'plugin'
          : innerRel == 'ptbr-pack.json'
              ? 'pack'
              : innerRel == 'ptbr-context-preview.json'
                  ? 'context-preview'
                  : innerRel.startsWith('fonts/')
                      ? 'font-asset'
                      : innerRel.startsWith('sprites/')
                          ? 'sprite-override'
                          : 'translation-asset';
      tracked[rel] = TrackedOwnedFile(
        path: rel,
        sha256: await DownloadService.sha256File(destPath),
        bytes: content.length,
        role: role,
      );
    }

    // 6. Grava recibo SHA-256
    onProgress?.call(0.95, 'Gravando recibo SHA-256...');
    final sortedKeys = tracked.keys.toList()..sort();
    final receipt = InstallReceipt(
      schema: 1,
      installedAt: DateTime.now().toUtc().toIso8601String(),
      bepinexArchive: bepinexName,
      translationVersion: translationVersion,
      metadataNormalization: metaInfo,
      officialBaseline: officialBaseline,
      files: sortedKeys.map((k) => tracked[k]!).toList(),
    );
    await receipt.writeToGameDir(root);
    onProgress?.call(1.0, 'Instalação concluída!');
    return receipt;
  }

  Future<VerifyResult> verifyInstall(String gameDir) async {
    final root = p.normalize(p.absolute(gameDir));
    final receipt = await InstallReceipt.readFromGameDir(root);
    final officialNow = await collectOfficialBaseline(root);

    if (receipt == null) {
      return VerifyResult(
        installed: false,
        ok: true,
        officialFilesChecked: officialNow.length,
        ownedFilesChecked: 0,
        issues: const [],
      );
    }

    final issues = <String>[];
    for (final entry in receipt.officialBaseline.entries) {
      final cur = officialNow[entry.key];
      if (cur == null || cur.sha256 != entry.value.sha256) {
        issues.add('OFFICIAL_CHANGED: ${entry.key}');
      }
    }

    for (final item in receipt.files) {
      final f = File(p.join(root, item.path));
      if (!await f.exists()) {
        issues.add('MISSING_OWNED: ${item.path}');
        continue;
      }
      if (!item.mutable) {
        final actual = await DownloadService.sha256File(f.path);
        if (actual != item.sha256) {
          issues.add('MODIFIED_OWNED: ${item.path}');
        }
      }
    }

    return VerifyResult(
      installed: true,
      ok: issues.isEmpty,
      officialFilesChecked: receipt.officialBaseline.length,
      ownedFilesChecked: receipt.files.length,
      issues: issues,
      translationVersion: receipt.translationVersion,
    );
  }

  Future<UninstallResult> uninstall(String gameDir) async {
    final root = p.normalize(p.absolute(gameDir));
    final receipt = await InstallReceipt.readFromGameDir(root);
    if (receipt == null) {
      return const UninstallResult(
        uninstalled: false,
        ok: true,
        removed: 0,
        skippedModified: [],
        officialIssues: [],
      );
    }

    var removed = 0;
    final skipped = <String>[];

    for (final item in receipt.files) {
      final full = p.join(root, item.path);
      if (!isWithin(full, root)) continue;
      final f = File(full);
      if (!await f.exists()) continue;
      if (item.mutable || await DownloadService.sha256File(full) == item.sha256) {
        await f.delete();
        removed++;
      } else {
        skipped.add(item.path);
      }
    }

    for (final rel in generatedRuntimeFiles) {
      final full = p.join(root, rel);
      if (!isWithin(full, root)) continue;
      final f = File(full);
      if (await f.exists()) {
        await f.delete();
        removed++;
      }
    }

    for (final rel in generatedRuntimeDirs) {
      final full = p.join(root, rel);
      if (!isWithin(full, root)) continue;
      final d = Directory(full);
      if (await d.exists()) {
        await d.delete(recursive: true);
      }
    }

    for (final top in const ['BepInEx', 'dotnet']) {
      await _removeEmptyDirs(p.join(root, top));
    }

    final officialIssues = <String>[];
    for (final entry in receipt.officialBaseline.entries) {
      final f = File(p.join(root, entry.key));
      if (!await f.exists() || await DownloadService.sha256File(f.path) != entry.value.sha256) {
        officialIssues.add(entry.key);
      }
    }

    final receiptFile = File(p.join(root, InstallReceipt.fileName));
    if (await receiptFile.exists()) {
      await receiptFile.delete();
    }

    return UninstallResult(
      uninstalled: true,
      ok: officialIssues.isEmpty && skipped.isEmpty,
      removed: removed,
      skippedModified: skipped,
      officialIssues: officialIssues,
    );
  }

  Future<void> _removeEmptyDirs(String dirPath) async {
    final root = Directory(dirPath);
    if (!await root.exists()) return;
    final subDirs = <Directory>[];
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is Directory) subDirs.add(entity);
    }
    subDirs.sort((a, b) => b.path.length.compareTo(a.path.length));
    for (final d in subDirs) {
      try {
        if (await d.list().isEmpty) await d.delete();
      } catch (_) {}
    }
    try {
      if (await root.list().isEmpty) await root.delete();
    } catch (_) {}
  }
}
