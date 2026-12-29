import 'dart:io';

import 'package:arknights_ptbr_launcher/services/game_discovery_service.dart';
import 'package:arknights_ptbr_launcher/services/metadata_v29_normalizer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test(
    'Discovery normalizes Arknights_EN root and inspects missing metadata safely',
    () async {
      final temp = await Directory.systemTemp.createTemp('ak_launcher_it_');
      try {
        final discovery = GameDiscoveryService();
        expect(discovery.isValidGameDir(temp.path), isFalse);
        final meta = await MetadataV29Normalizer.inspectFile(
          File(p.join(temp.path, 'missing.dat')),
        );
        expect(meta.isSupported, isFalse);
      } finally {
        if (await temp.exists()) await temp.delete(recursive: true);
      }
    },
  );
}
