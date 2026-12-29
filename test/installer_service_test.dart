import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:arknights_ptbr_launcher/services/installer_service.dart';
import 'package:arknights_ptbr_launcher/services/metadata_v29_normalizer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Uint8List _synthetic88Metadata() {
  const typeCount = 1;
  final buf = Uint8List(176 + 88 + 40);
  final bd = ByteData.sublistView(buf);
  bd.setUint32(0, MetadataV29Normalizer.il2cppMetadataMagic, Endian.little);
  bd.setUint32(4, 29, Endian.little);
  bd.setUint32(40 * 4, 176, Endian.little);
  bd.setUint32(41 * 4, 88, Endian.little);
  bd.setUint32(42 * 4, 176 + 88, Endian.little);
  bd.setUint32(43 * 4, 40, Endian.little);
  bd.setUint32(176 + 88 + 12, typeCount, Endian.little);
  buf[176 + 87] = 2;
  return buf;
}

Future<String> _writeZip(String path, Map<String, List<int>> files) async {
  final archive = Archive();
  for (final e in files.entries) {
    archive.addFile(ArchiveFile(e.key, e.value.length, e.value));
  }
  final encoded = ZipEncoder().encode(archive);
  await File(path).writeAsBytes(encoded, flush: true);
  return path;
}

void main() {
  test('sandbox install -> verify -> uninstall preserves official files', () async {
    final tmp = await Directory.systemTemp.createTemp('ak_launcher_test_');
    addTearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    final gameDir = p.join(tmp.path, 'Arknights_EN');
    final metaPath = p.join(gameDir, 'Arknights_Data', 'il2cpp_data', 'Metadata', 'global-metadata.dat');
    await File(metaPath).parent.create(recursive: true);
    await File(metaPath).writeAsBytes(_synthetic88Metadata());
    await File(p.join(gameDir, 'Arknights.exe')).writeAsString('exe');
    await File(p.join(gameDir, 'GameAssembly.dll')).writeAsString('ga');

    final bepZip = await _writeZip(p.join(tmp.path, 'bep.zip'), {
      'winhttp.dll': utf8.encode('doorstop'),
      'BepInEx/core/BepInEx.Core.dll': utf8.encode('core'),
    });
    final libsZip = p.join(tmp.path, '2021.3.39.zip');
    await File(libsZip).writeAsString('libs');
    final trZip = await _writeZip(p.join(tmp.path, 'tr.zip'), {
      'ArknightsPTBR/ArknightsPTBR.Runtime.dll': utf8.encode('dll'),
      'ArknightsPTBR/ptbr-pack.json': utf8.encode('{}'),
      'ArknightsPTBR/sprites/btn_squad.png': [1, 2, 3],
    });

    final svc = InstallerService();
    await svc.installFromArchives(
      gameDir: gameDir,
      translationZipPath: trZip,
      translationVersion: '0.4.1-test',
      bepinexZipPath: bepZip,
      unityLibsZipPath: libsZip,
    );

    expect(File(p.join(gameDir, 'winhttp.dll')).existsSync(), isTrue);
    expect(
      File(p.join(gameDir, 'BepInEx', 'plugins', 'ArknightsPTBR', 'sprites', 'btn_squad.png')).existsSync(),
      isTrue,
    );

    final ver = await svc.verifyInstall(gameDir);
    expect(ver.installed, isTrue);
    expect(ver.ok, isTrue);
    expect(ver.translationVersion, '0.4.1-test');
    expect(ver.issues, isEmpty);

    final un = await svc.uninstall(gameDir);
    expect(un.uninstalled, isTrue);
    expect(un.ok, isTrue);
    expect(File(p.join(gameDir, 'winhttp.dll')).existsSync(), isFalse);
    expect(File(p.join(gameDir, 'Arknights.exe')).existsSync(), isTrue);
    expect(File(metaPath).existsSync(), isTrue);
  });

  test('rejects zip path traversal', () {
    expect(
      () => InstallerService.assertSafeRelativeZipPath('../evil.dll'),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => InstallerService.assertSafeRelativeZipPath('C:/windows/system32/x.dll'),
      throwsA(isA<FormatException>()),
    );
  });
}
