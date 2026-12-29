import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:arknights_ptbr_launcher/core/app_paths.dart';
import 'package:arknights_ptbr_launcher/core/launcher_log.dart';
import 'package:arknights_ptbr_launcher/models/app_update_manifest.dart';
import 'package:arknights_ptbr_launcher/models/translation_installation.dart';
import 'package:arknights_ptbr_launcher/models/translation_manifest.dart';
import 'package:arknights_ptbr_launcher/services/diagnostic_service.dart';
import 'package:arknights_ptbr_launcher/services/download_service.dart';
import 'package:arknights_ptbr_launcher/services/file_integrity_service.dart';
import 'package:arknights_ptbr_launcher/services/first_boot_progress_parser.dart';
import 'package:arknights_ptbr_launcher/services/game_discovery_service.dart';
import 'package:arknights_ptbr_launcher/services/installation_service.dart';
import 'package:arknights_ptbr_launcher/services/receipt_repository.dart';
import 'package:arknights_ptbr_launcher/services/safe_path_service.dart';
import 'package:arknights_ptbr_launcher/services/translation_verification_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Uint8List _buildSyntheticMetadataV29({required int width}) {
  const typeCount = 2;
  const headerBytes = 176;
  const typeOff = headerBytes;
  final typeSize = typeCount * width;
  const imgOff = typeOff + 92 * typeCount;
  const imgSize = 80;
  final raw = Uint8List(imgOff + imgSize);
  final bd = ByteData.sublistView(raw);
  bd.setUint32(0, 0xFAB11BAF, Endian.little);
  bd.setUint32(4, 29, Endian.little);
  bd.setUint32(40 * 4, typeOff, Endian.little);
  bd.setUint32(41 * 4, typeSize, Endian.little);
  bd.setUint32(42 * 4, imgOff, Endian.little);
  bd.setUint32(43 * 4, imgSize, Endian.little);
  bd.setUint32(imgOff + 12, 1, Endian.little);
  bd.setUint32(imgOff + 40 + 12, 1, Endian.little);
  for (var i = 0; i < typeCount; i++) {
    raw[typeOff + i * width + width - 1] = 2;
  }
  return raw;
}

File _makeZip(Directory dir, String name, Map<String, List<int>> entries) {
  final archive = Archive();
  entries.forEach((path, bytes) {
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  });
  final encoded = ZipEncoder().encode(archive);
  final file = File(p.join(dir.path, name));
  file.writeAsBytesSync(encoded, flush: true);
  return file;
}

void main() {
  test('SafePathService blocks traversal and absolute paths', () {
    const safe = SafePathService();
    expect(
      safe.resolveWithin(r'C:\Game', 'BepInEx/plugins/a.dll'),
      p.normalize(r'C:\Game\BepInEx\plugins\a.dll'),
    );
    expect(
      () => safe.resolveWithin(r'C:\Game', '../evil.dll'),
      throwsFormatException,
    );
    expect(
      () => safe.resolveWithin(r'C:\Game', r'C:\Windows\a.dll'),
      throwsFormatException,
    );
    expect(
      () => safe.resolveWithin(r'C:\Game', '/etc/passwd'),
      throwsFormatException,
    );
  });

  test('DownloadService restricts HTTPS and official GitHub hosts', () {
    expect(
      () => DownloadService.validateHttpsUrl('http://github.com/a/b'),
      throwsFormatException,
    );
    expect(
      () => DownloadService.validateHttpsUrl('https://evil.example.com/a.zip'),
      throwsFormatException,
    );
    expect(
      DownloadService.validateHttpsUrl(
        'https://github.com/MauricioIkeda/arknights-ptbr-releases/releases/download/tag/a.zip',
      ).host,
      'github.com',
    );
  });

  test('LauncherLog redacts tokens, user paths, and YoSDK IDs', () {
    const input =
        r'Path C:\Users\Maria\AppData token=abc123 uid=998877 ghp_123456789012345678901234';
    final out = LauncherLog.redactSensitiveValues(input);
    expect(out, isNot(contains('Maria')));
    expect(out, isNot(contains('abc123')));
    expect(out, isNot(contains('998877')));
    expect(out, isNot(contains('ghp_123456')));
    expect(out, contains('[REDACTED_USER]'));
    expect(out, contains('[REDACTED_TOKEN]'));
  });

  test('AppUpdateManifest compares semantic versions correctly', () {
    expect(AppUpdateManifest.isNewerVersion('1.0.0', '1.0.1'), isTrue);
    expect(AppUpdateManifest.isNewerVersion('1.0.0', '1.1.0'), isTrue);
    expect(AppUpdateManifest.isNewerVersion('1.0.0', '1.0.0'), isFalse);
    expect(AppUpdateManifest.isNewerVersion('1.2.0', '1.1.9'), isFalse);
  });

  test(
    'Full transactional install, verify, tamper detection, diagnostic export, and safe uninstall',
    () async {
      final temp = await Directory.systemTemp.createTemp('ak_launcher_e2e_');
      try {
        final gameDir = Directory(p.join(temp.path, 'Arknights_EN'));
        final metaFile = File(
          p.join(
            gameDir.path,
            'Arknights_Data',
            'il2cpp_data',
            'Metadata',
            'global-metadata.dat',
          ),
        );
        await metaFile.parent.create(recursive: true);
        final origMeta = _buildSyntheticMetadataV29(width: 92);
        await metaFile.writeAsBytes(origMeta, flush: true);
        final origMetaHash = sha256.convert(origMeta).toString();
        await File(
          p.join(gameDir.path, 'Arknights.exe'),
        ).writeAsBytes([1, 2, 3]);

        final paths = await AppPaths.forTesting(
          Directory(p.join(temp.path, 'appdata')),
        );
        final log = LauncherLog(paths.logFile);
        const integrity = FileIntegrityService();
        const safePaths = SafePathService();
        final receipts = ReceiptRepository(paths, log);
        final discovery = GameDiscoveryService();
        final installer = InstallationService(
          paths: paths,
          log: log,
          integrity: integrity,
          safePaths: safePaths,
          receipts: receipts,
        );
        final verifier = TranslationVerificationService(
          integrity: integrity,
          receipts: receipts,
          safePaths: safePaths,
          log: log,
        );

        final archivesDir = Directory(p.join(temp.path, 'archives'));
        await archivesDir.create();
        final dllBytes = utf8.encode('fake-plugin-dll');
        final packBytes = utf8.encode('{"exact":{}}');
        final bepZip = _makeZip(archivesDir, 'bep.zip', {
          'winhttp.dll': [9, 8, 7],
          'doorstop_config.ini': utf8.encode('[General]'),
        });
        final libsZip = _makeZip(archivesDir, 'libs.zip', {
          'unity-libs/mscorlib.dll': [4, 5, 6],
        });
        final transZip = _makeZip(archivesDir, 'trans.zip', {
          'ArknightsPTBR/ArknightsPTBR.Runtime.dll': dllBytes,
          'ArknightsPTBR/ptbr-pack.json': packBytes,
        });

        final manifest = TranslationManifest(
          schemaVersion: 2,
          translationVersion: 'ak-auto-20261229-010000-aaaaaaaaaaaa',
          publishedAt: DateTime.parse('2026-12-29T01:00:00Z'),
          gameVersion: '043.0.0',
          sourceHash: 'a' * 64,
          releaseNotes: 'Teste E2E',
          translationPackage: PackageEntry(
            fileName: 'arknights-ptbr-ak-auto-20261229-010000-aaaaaaaaaaaa.zip',
            url:
                'https://github.com/MauricioIkeda/arknights-ptbr-releases/releases/download/tag/a.zip',
            size: await transZip.length(),
            sha256: await integrity.computeSha256(transZip),
          ),
          bepinexPackage: PackageEntry(
            fileName: 'bep.zip',
            url:
                'https://github.com/MauricioIkeda/arknights-ptbr-releases/releases/download/tag/bep.zip',
            size: await bepZip.length(),
            sha256: await integrity.computeSha256(bepZip),
          ),
          unityLibsPackage: PackageEntry(
            fileName: 'libs.zip',
            url:
                'https://github.com/MauricioIkeda/arknights-ptbr-releases/releases/download/tag/libs.zip',
            size: await libsZip.length(),
            sha256: await integrity.computeSha256(libsZip),
          ),
          files: {
            'ArknightsPTBR/ArknightsPTBR.Runtime.dll': ManifestFilePin(
              size: dllBytes.length,
              sha256: sha256.convert(dllBytes).toString(),
            ),
            'ArknightsPTBR/ptbr-pack.json': ManifestFilePin(
              size: packBytes.length,
              sha256: sha256.convert(packBytes).toString(),
            ),
          },
          isPlaceholder: false,
        );

        // Install
        await installer.installFromArchives(
          gameDir: gameDir.path,
          manifest: manifest,
          bepinexZip: bepZip,
          unityLibsZip: libsZip,
          translationZip: transZip,
        );

        // Original metadata untouched
        expect(await integrity.computeSha256(metaFile), origMetaHash);
        // Normalized metadata written in BepInEx/interop-input
        expect(
          await File(
            p.join(
              gameDir.path,
              'BepInEx',
              'interop-input',
              'global-metadata-v29-norm.dat',
            ),
          ).exists(),
          isTrue,
        );

        // Verify exact BepInEx.cfg keys & unity-libs zip placement
        final cfgFile = File(
          p.join(gameDir.path, 'BepInEx', 'config', 'BepInEx.cfg'),
        );
        final cfgContent = await cfgFile.readAsString();
        expect(cfgContent, contains('[Logging]'));
        expect(cfgContent, contains('UnityLogListening = false'));
        expect(cfgContent, contains('WriteUnityLog = false'));
        expect(
          cfgContent,
          contains('UnityBaseLibrariesSource = 2021.3.39.zip'),
        );
        expect(
          cfgContent,
          contains(
            'GlobalMetadataPath = BepInEx/interop-input/global-metadata-v29-norm.dat',
          ),
        );
        expect(
          await File(
            p.join(gameDir.path, 'BepInEx', 'unity-libs', '2021.3.39.zip'),
          ).exists(),
          isTrue,
        );

        // Simulate BepInEx first-boot writes (comments in cfg + interop/cache/LogOutput.log)
        await cfgFile.writeAsString(
          '## Generated by BepInEx\n$cfgContent',
          flush: true,
        );
        final interopDir = Directory(
          p.join(gameDir.path, 'BepInEx', 'interop'),
        );
        final cacheDir = Directory(p.join(gameDir.path, 'BepInEx', 'cache'));
        await interopDir.create(recursive: true);
        await cacheDir.create(recursive: true);
        await File(
          p.join(interopDir.path, 'Assembly-CSharp.dll'),
        ).writeAsBytes([1]);
        await File(
          p.join(cacheDir.path, 'chainloader.cache'),
        ).writeAsBytes([2]);
        await File(
          p.join(gameDir.path, 'BepInEx', 'LogOutput.log'),
        ).writeAsString('ok');
        await File(
          p.join(gameDir.path, 'BepInEx', 'ErrorLog.log'),
        ).writeAsString('');
        final unityLibsDir = Directory(
          p.join(gameDir.path, 'BepInEx', 'unity-libs'),
        );
        await unityLibsDir.create(recursive: true);
        await File(
          p.join(unityLibsDir.path, 'UnityEngine.CoreModule.dll'),
        ).writeAsBytes([3, 4]);
        await File(
          p.join(unityLibsDir.path, 'UnityEngine.UI.dll'),
        ).writeAsBytes([5, 6]);
        await File(
          p.join(
            gameDir.path,
            'BepInEx',
            'plugins',
            'ArknightsPTBR',
            'runtime-hits.jsonl',
          ),
        ).writeAsString('{}\n');

        // Verify current (must NOT false-positive on BepInEx.cfg comment rewrite!)
        final v1 = await verifier.verify(
          gameDir: gameDir.path,
          manifest: manifest,
        );
        expect(v1.status, TranslationInstallationStatus.installedCurrent);

        // Export self-contained diagnostic
        final diag = DiagnosticService(
          paths: paths,
          log: log,
          discovery: discovery,
          receipts: receipts,
        );
        final diagFile = File(p.join(temp.path, 'arknights-diagnostico.json'));
        await diag.exportBundle(
          destination: diagFile,
          appVersion: '1.0.2',
          gameDirectory: gameDir.path,
          manifestSource: 'Teste',
          manifest: manifest,
          verification: v1,
        );
        expect(await diagFile.exists(), isTrue);
        final diagJson = jsonDecode(await diagFile.readAsString()) as Map;
        expect(diagJson['schema'], 'arknights-ptbr-diagnostic-v1');

        // Tamper detection
        final packTarget = File(
          p.join(
            gameDir.path,
            'BepInEx',
            'plugins',
            'ArknightsPTBR',
            'ptbr-pack.json',
          ),
        );
        await packTarget.writeAsString('tampered');
        final v2 = await verifier.verify(
          gameDir: gameDir.path,
          manifest: manifest,
        );
        expect(v2.status, TranslationInstallationStatus.modified);

        // Uninstall preserves externally modified file
        final partialUninstall = await installer.uninstall(gameDir.path);
        expect(partialUninstall.isComplete, isFalse);
        expect(partialUninstall.preservedModifiedFiles, hasLength(1));

        // Reinstall cleanly and do complete uninstall
        await installer.installFromArchives(
          gameDir: gameDir.path,
          manifest: manifest,
          bepinexZip: bepZip,
          unityLibsZip: libsZip,
          translationZip: transZip,
        );
        final fullUninstall = await installer.uninstall(gameDir.path);
        expect(fullUninstall.isComplete, isTrue);
        expect(
          await File(p.join(gameDir.path, 'winhttp.dll')).exists(),
          isFalse,
        );
        expect(
          await File(p.join(gameDir.path, 'doorstop_config.ini')).exists(),
          isFalse,
        );
        expect(
          await File(p.join(gameDir.path, '.doorstop_version')).exists(),
          isFalse,
        );
        expect(
          await Directory(p.join(gameDir.path, 'BepInEx')).exists(),
          isFalse,
        );
        expect(
          await Directory(p.join(gameDir.path, 'dotnet')).exists(),
          isFalse,
        );
        expect(await integrity.computeSha256(metaFile), origMetaHash);
      } finally {
        if (await temp.exists()) await temp.delete(recursive: true);
      }
    },
  );

  test('describeUserFriendlyError explains running Arknights.exe lock', () {
    final accessErr = const PathAccessException(
      '0Harmony.dll',
      OSError('Acesso negado', 5),
    );
    final msg1 = InstallationService.describeUserFriendlyError(accessErr);
    expect(msg1, contains('Arknights.exe'));
    expect(msg1, contains('Gerenciador de Tarefas'));

    final sharingErr = const FileSystemException(
      'in use',
      'x',
      OSError('sharing violation', 32),
    );
    final msg2 = InstallationService.describeUserFriendlyError(sharingErr);
    expect(msg2, contains('Arknights.exe'));
    expect(msg2, contains('Gerenciador de Tarefas'));

    expect(
      InstallationService.describeUserFriendlyError(StateError('boom')),
      contains('boom'),
    );
  });

  test('FirstBootProgressParser tracks real BepInEx cold-boot stages', () {
    final steps = [
      FirstBootProgressParser.evaluate(
        logContent: '',
        unityLibsDllCount: 0,
        interopDllCount: 0,
      ),
      FirstBootProgressParser.evaluate(
        logContent: 'Extracting unity base libraries',
        unityLibsDllCount: 33,
        interopDllCount: 0,
      ),
      FirstBootProgressParser.evaluate(
        logContent: 'Running Cpp2IL to generate dummy assemblies',
        unityLibsDllCount: 66,
        interopDllCount: 0,
      ),
      FirstBootProgressParser.evaluate(
        logContent: 'Generating interop assemblies',
        unityLibsDllCount: 66,
        interopDllCount: 0,
      ),
      FirstBootProgressParser.evaluate(
        logContent: 'Creating field accessors',
        unityLibsDllCount: 66,
        interopDllCount: 0,
      ),
      FirstBootProgressParser.evaluate(
        logContent: 'Filling methods',
        unityLibsDllCount: 66,
        interopDllCount: 0,
      ),
      FirstBootProgressParser.evaluate(
        logContent: 'Writing xref cache',
        unityLibsDllCount: 66,
        interopDllCount: 0,
      ),
      FirstBootProgressParser.evaluate(
        logContent: 'Writing assemblies',
        unityLibsDllCount: 66,
        interopDllCount: 62,
      ),
      FirstBootProgressParser.evaluate(
        logContent: 'Chainloader initialized',
        unityLibsDllCount: 66,
        interopDllCount: 124,
      ),
      FirstBootProgressParser.evaluate(
        logContent: 'Chainloader startup complete',
        unityLibsDllCount: 66,
        interopDllCount: 124,
      ),
    ];

    expect(steps.first.progress, closeTo(0.04, 0.001));
    expect(steps[1].stageLabel, contains('33/66'));
    expect(steps[7].progress, inInclusiveRange(0.70, 0.80));
    expect(steps[7].stageLabel, contains('62/124'));
    expect(steps[8].progress, closeTo(0.91, 0.001));
    expect(steps.last.progress, 1.0);
    expect(steps.last.completed, isTrue);

    for (var i = 1; i < steps.length; i++) {
      expect(
        steps[i].progress,
        greaterThan(steps[i - 1].progress),
        reason: 'Progresso deve ser estritamente crescente no passo $i',
      );
    }
  });
}
