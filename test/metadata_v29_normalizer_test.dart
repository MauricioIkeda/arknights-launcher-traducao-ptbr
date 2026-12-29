import 'dart:typed_data';

import 'package:arknights_ptbr_launcher/services/metadata_v29_normalizer.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _buildSyntheticMetadata({required int recordWidth}) {
  const typeCount = 2;
  const headerSize = 44 * 4; // 176 bytes
  final typeOff = headerSize;
  final typeSize = typeCount * recordWidth;
  final imgOff = typeOff + typeSize;
  const imgSize = 40;
  final total = imgOff + imgSize;

  final buf = Uint8List(total);
  final bd = ByteData.sublistView(buf);
  bd.setUint32(0, MetadataV29Normalizer.il2cppMetadataMagic, Endian.little);
  bd.setUint32(4, 29, Endian.little);
  // Header indices 40..43
  bd.setUint32(40 * 4, typeOff, Endian.little);
  bd.setUint32(41 * 4, typeSize, Endian.little);
  bd.setUint32(42 * 4, imgOff, Endian.little);
  bd.setUint32(43 * 4, imgSize, Endian.little);

  // Image[0] with typeCount = 2 at offset +12
  bd.setUint32(imgOff + 12, typeCount, Endian.little);

  // Fill type definitions with sentinel = 2 at last byte and 0 member counts
  for (var i = 0; i < typeCount; i++) {
    final pos = typeOff + i * recordWidth;
    // Put recognizable pattern in [0..63]
    for (var j = 0; j < 64; j++) {
      buf[pos + j] = (i * 17 + j) & 0xFF;
    }
    if (recordWidth == 92) {
      // Extra 4 bytes in [64..67] to be removed
      buf[pos + 64] = 0xDE;
      buf[pos + 65] = 0xAD;
      buf[pos + 66] = 0xBE;
      buf[pos + 67] = 0xEF;
    }
    buf[pos + recordWidth - 1] = 2;
  }

  return buf;
}

void main() {
  test('normalizes v29 metadata from 92B to 88B preserving payload', () {
    final raw = _buildSyntheticMetadata(recordWidth: 92);
    final res = MetadataV29Normalizer.normalize(raw);

    expect(res.info['normalized'], 1);
    expect(res.info['input_record_width'], 92);
    expect(res.info['output_record_width'], 88);
    expect(res.info['type_count'], 2);

    final outBd = ByteData.sublistView(res.bytes);
    expect(
      outBd.getUint32(MetadataV29Normalizer.typeDefSizeOffset, Endian.little),
      2 * 88,
    );
    // Sentinel preserved at 87 and 175
    expect(res.bytes[176 + 87], 2);
    expect(res.bytes[176 + 88 + 87], 2);
    // Padding zeros at tail of old typeDefinitions
    expect(res.bytes.sublist(176 + 2 * 88, 176 + 2 * 92), everyElement(0));
  });

  test('is no-op when metadata already uses 88B', () {
    final raw = _buildSyntheticMetadata(recordWidth: 88);
    final res = MetadataV29Normalizer.normalize(raw);

    expect(res.info['normalized'], 0);
    expect(res.info['input_record_width'], 88);
    expect(res.bytes, raw);
  });

  test('rejects invalid magic', () {
    final bad = Uint8List(200);
    expect(
      () => MetadataV29Normalizer.normalize(bad),
      throwsA(isA<FormatException>()),
    );
  });
}
