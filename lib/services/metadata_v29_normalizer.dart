import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

class MetadataInspection {
  const MetadataInspection({
    required this.validMagic,
    required this.magicHex,
    required this.version,
    required this.typeCount,
    required this.recordWidth,
    required this.fileBytes,
    this.error,
  });

  final bool validMagic;
  final String magicHex;
  final int version;
  final int typeCount;
  final int recordWidth;
  final int fileBytes;
  final String? error;

  bool get needsNormalization => version == 29 && recordWidth == 92;
  bool get isSupported =>
      validMagic && version == 29 && (recordWidth == 88 || recordWidth == 92);

  Map<String, Object?> toJson() => {
    'validMagic': validMagic,
    'magicHex': magicHex,
    'version': version,
    'typeCount': typeCount,
    'recordWidth': recordWidth,
    'needsNormalization': needsNormalization,
    'fileBytes': fileBytes,
    if (error != null) 'error': error,
  };
}

class MetadataNormalizationResult {
  const MetadataNormalizationResult({required this.bytes, required this.info});

  final Uint8List bytes;
  final Map<String, int> info;
}

/// Porte exato em Dart puro de tools/ak_installer/metadata_v29.py.
/// Converte Il2CppTypeDefinition v29 de 92B para 88B sem tocar no arquivo original do jogo.
class MetadataV29Normalizer {
  static const int il2cppMetadataMagic = 0xFAB11BAF;
  static const int typeDefSizeOffset = 164;
  static const int headerUint32Count = 44; // 176 bytes

  static MetadataInspection inspectBytes(Uint8List raw) {
    if (raw.length < headerUint32Count * 4) {
      return MetadataInspection(
        validMagic: false,
        magicHex: '0x00000000',
        version: 0,
        typeCount: 0,
        recordWidth: 0,
        fileBytes: raw.length,
        error: 'Arquivo truncado (menor que 176 bytes).',
      );
    }
    final bd = ByteData.sublistView(raw);
    final magic = bd.getUint32(0, Endian.little);
    final version = bd.getUint32(4, Endian.little);
    final magicHex =
        '0x${magic.toRadixString(16).toUpperCase().padLeft(8, '0')}';
    if (magic != il2cppMetadataMagic) {
      return MetadataInspection(
        validMagic: false,
        magicHex: magicHex,
        version: version,
        typeCount: 0,
        recordWidth: 0,
        fileBytes: raw.length,
        error: 'Magic IL2CPP inválido ($magicHex).',
      );
    }
    if (version != 29) {
      return MetadataInspection(
        validMagic: true,
        magicHex: magicHex,
        version: version,
        typeCount: 0,
        recordWidth: 0,
        fileBytes: raw.length,
        error: 'Versão de metadata não esperada: $version (esperada 29).',
      );
    }
    final typeOff = bd.getUint32(40 * 4, Endian.little);
    final typeSize = bd.getUint32(41 * 4, Endian.little);
    final imgOff = bd.getUint32(42 * 4, Endian.little);
    final imgSize = bd.getUint32(43 * 4, Endian.little);
    if (typeOff < headerUint32Count * 4 ||
        imgOff < typeOff + typeSize ||
        imgSize == 0 ||
        imgSize % 40 != 0 ||
        imgOff + imgSize > raw.length) {
      return MetadataInspection(
        validMagic: true,
        magicHex: magicHex,
        version: version,
        typeCount: 0,
        recordWidth: 0,
        fileBytes: raw.length,
        error: 'Limites inválidos de typeDefinitions/images.',
      );
    }
    var typeCount = 0;
    for (var pos = imgOff; pos < imgOff + imgSize; pos += 40) {
      typeCount += bd.getUint32(pos + 12, Endian.little);
    }
    final width = typeCount > 0 ? typeSize ~/ typeCount : 0;
    if (typeCount <= 0 || typeSize != width * typeCount) {
      return MetadataInspection(
        validMagic: true,
        magicHex: magicHex,
        version: version,
        typeCount: typeCount,
        recordWidth: 0,
        fileBytes: raw.length,
        error: 'Tamanho de typeDefinitions não divisível pelo número de tipos.',
      );
    }
    return MetadataInspection(
      validMagic: true,
      magicHex: magicHex,
      version: version,
      typeCount: typeCount,
      recordWidth: width,
      fileBytes: raw.length,
    );
  }

  static Future<MetadataInspection> inspectFile(File file) async {
    if (!await file.exists()) {
      return const MetadataInspection(
        validMagic: false,
        magicHex: '0x00000000',
        version: 0,
        typeCount: 0,
        recordWidth: 0,
        fileBytes: 0,
        error: 'global-metadata.dat não encontrado.',
      );
    }
    final bytes = await file.readAsBytes();
    return inspectBytes(bytes);
  }

  static MetadataNormalizationResult normalize(Uint8List raw) {
    if (raw.length < headerUint32Count * 4) {
      throw const FormatException(
        'global-metadata.dat truncado (menor que 176 bytes).',
      );
    }

    final bd = ByteData.sublistView(raw);
    final header = List<int>.generate(
      headerUint32Count,
      (i) => bd.getUint32(i * 4, Endian.little),
    );
    final magic = header[0];
    final version = header[1];
    if (magic != il2cppMetadataMagic) {
      throw FormatException(
        'Magic IL2CPP inválido: 0x${magic.toRadixString(16).toUpperCase().padLeft(8, '0')}',
      );
    }

    if (version != 29) {
      return MetadataNormalizationResult(
        bytes: raw,
        info: {
          'version': version,
          'input_record_width': 0,
          'type_count': 0,
          'normalized': 0,
        },
      );
    }

    final typeOff = header[40];
    final typeSize = header[41];
    final imgOff = header[42];
    final imgSize = header[43];

    if (typeOff < headerUint32Count * 4 ||
        imgOff < typeOff + typeSize ||
        imgSize == 0 ||
        imgSize % 40 != 0 ||
        imgOff + imgSize > raw.length) {
      throw const FormatException(
        'Limites inválidos de typeDefinitions/images no metadata v29.',
      );
    }

    var typeCount = 0;
    for (var pos = imgOff; pos < imgOff + imgSize; pos += 40) {
      typeCount += bd.getUint32(pos + 12, Endian.little);
    }
    if (typeCount <= 0) {
      throw const FormatException(
        'Contagem total de tipos zerada no metadata v29.',
      );
    }

    if (typeSize != 88 * typeCount && typeSize != 92 * typeCount) {
      throw FormatException(
        'Tamanho inesperado de typeDefinitions: $typeSize bytes para $typeCount tipos.',
      );
    }

    final width = typeSize ~/ typeCount;
    final totals = List<int>.filled(8, 0);
    for (var idx = 0; idx < typeCount; idx++) {
      final pos = typeOff + idx * width;
      final sentinel = raw[pos + width - 1];
      if (sentinel != 2) {
        throw FormatException('Sentinela inválido no tipo $idx: $sentinel');
      }
      for (var k = 0; k < 8; k++) {
        totals[k] += bd.getUint16(pos + width - 24 + k * 2, Endian.little);
      }
    }

    const expectedTables = <(int, int)>[
      (13, 32), // methods
      (11, 20), // properties
      (25, 12), // fields
      (9, 24), // events
      (33, 4), // nestedTypes
      (37, 4), // vtableMethods
      (35, 4), // interfaces
      (39, 8), // interfaceOffsets
    ];
    for (var i = 0; i < expectedTables.length; i++) {
      final (hdrIdx, stride) = expectedTables[i];
      if (totals[i] * stride != header[hdrIdx]) {
        throw FormatException(
          'Contagem de membros divergente para tabela header[$hdrIdx]: '
          '${totals[i] * stride} != ${header[hdrIdx]}',
        );
      }
    }

    if (width == 88) {
      return MetadataNormalizationResult(
        bytes: raw,
        info: {
          'version': version,
          'input_record_width': 88,
          'output_record_width': 88,
          'type_count': typeCount,
          'normalized': 0,
        },
      );
    }

    final out = Uint8List.fromList(raw);
    for (var idx = 0; idx < typeCount; idx++) {
      final src = typeOff + idx * 92;
      final dst = typeOff + idx * 88;
      // Remove o campo extra de 4 bytes em +64, preservando [0:64] e [68:92].
      out.setRange(dst, dst + 64, raw, src);
      out.setRange(dst + 64, dst + 88, raw, src + 68);
    }

    final newTypeSize = typeCount * 88;
    ByteData.sublistView(
      out,
    ).setUint32(typeDefSizeOffset, newTypeSize, Endian.little);
    out.fillRange(typeOff + newTypeSize, typeOff + typeSize, 0);

    return MetadataNormalizationResult(
      bytes: out,
      info: {
        'version': version,
        'input_record_width': 92,
        'output_record_width': 88,
        'type_count': typeCount,
        'normalized': 1,
      },
    );
  }

  static Future<Map<String, dynamic>> writeNormalizedMetadata({
    required String gameDir,
    required String destinationPath,
  }) async {
    final srcPath = p.join(
      gameDir,
      'Arknights_Data',
      'il2cpp_data',
      'Metadata',
      'global-metadata.dat',
    );
    final raw = await File(srcPath).readAsBytes();
    final res = normalize(raw);
    final destFile = File(destinationPath);
    await destFile.parent.create(recursive: true);
    await destFile.writeAsBytes(res.bytes, flush: true);
    return {
      'source_sha256': sha256.convert(raw).toString(),
      'output_sha256': sha256.convert(res.bytes).toString(),
      'output_bytes': res.bytes.length,
      ...res.info,
    };
  }
}
