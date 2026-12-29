import 'dart:convert';
import 'dart:io';

class OfficialFileBaseline {
  const OfficialFileBaseline({
    required this.sha256,
    required this.bytes,
  });

  final String sha256;
  final int bytes;

  factory OfficialFileBaseline.fromJson(Map<String, dynamic> json) =>
      OfficialFileBaseline(
        sha256: (json['sha256'] as String? ?? '').toLowerCase(),
        bytes: (json['bytes'] as num? ?? 0).toInt(),
      );

  Map<String, dynamic> toJson() => {
        'sha256': sha256,
        'bytes': bytes,
      };
}

class TrackedOwnedFile {
  const TrackedOwnedFile({
    required this.path,
    required this.sha256,
    required this.bytes,
    required this.role,
    this.mutable = false,
    this.sourceSha256,
  });

  final String path;
  final String sha256;
  final int bytes;
  final String role;
  final bool mutable;
  final String? sourceSha256;

  factory TrackedOwnedFile.fromJson(Map<String, dynamic> json) => TrackedOwnedFile(
        path: (json['path'] as String? ?? '').replaceAll('\\', '/'),
        sha256: (json['sha256'] as String? ?? '').toLowerCase(),
        bytes: (json['bytes'] as num? ?? 0).toInt(),
        role: json['role'] as String? ?? 'unknown',
        mutable: json['mutable'] as bool? ?? false,
        sourceSha256: json['source_sha256'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'path': path,
        'sha256': sha256,
        'bytes': bytes,
        'role': role,
        if (mutable) 'mutable': true,
        if (sourceSha256 != null) 'source_sha256': sourceSha256,
      };
}

/// Interoperável com arknights-ptbr.install.json gerado por tools/ak_installer/installer.py.
class InstallReceipt {
  const InstallReceipt({
    required this.schema,
    required this.installedAt,
    required this.bepinexArchive,
    required this.metadataNormalization,
    required this.officialBaseline,
    required this.files,
    this.translationVersion,
  });

  static const String fileName = 'arknights-ptbr.install.json';

  final int schema;
  final String installedAt;
  final String bepinexArchive;
  final Map<String, dynamic> metadataNormalization;
  final Map<String, OfficialFileBaseline> officialBaseline;
  final List<TrackedOwnedFile> files;
  final String? translationVersion;

  factory InstallReceipt.fromJson(Map<String, dynamic> json) {
    final baseline = <String, OfficialFileBaseline>{};
    final rawBase = json['official_baseline'];
    if (rawBase is Map<String, dynamic>) {
      for (final entry in rawBase.entries) {
        if (entry.value is Map<String, dynamic>) {
          baseline[entry.key] = OfficialFileBaseline.fromJson(
            entry.value as Map<String, dynamic>,
          );
        }
      }
    }

    final rawFiles = json['files'];
    final parsedFiles = <TrackedOwnedFile>[];
    if (rawFiles is List) {
      for (final item in rawFiles) {
        if (item is Map<String, dynamic>) {
          parsedFiles.add(TrackedOwnedFile.fromJson(item));
        }
      }
    }

    return InstallReceipt(
      schema: (json['schema'] as num? ?? 1).toInt(),
      installedAt: json['installed_at'] as String? ?? '',
      bepinexArchive: json['bepinex_archive'] as String? ?? '',
      metadataNormalization:
          json['metadata_normalization'] is Map<String, dynamic>
              ? json['metadata_normalization'] as Map<String, dynamic>
              : const {},
      officialBaseline: baseline,
      files: parsedFiles,
      translationVersion: json['translation_version'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'schema': schema,
        'installed_at': installedAt,
        'bepinex_archive': bepinexArchive,
        if (translationVersion != null) 'translation_version': translationVersion,
        'metadata_normalization': metadataNormalization,
        'official_baseline': officialBaseline.map((k, v) => MapEntry(k, v.toJson())),
        'files': files.map((f) => f.toJson()).toList(),
      };

  static Future<InstallReceipt?> readFromGameDir(String gameDir) async {
    final file = File('$gameDir${Platform.pathSeparator}$fileName');
    if (!await file.exists()) return null;
    final raw = await file.readAsString();
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return null;
    return InstallReceipt.fromJson(decoded);
  }

  Future<void> writeToGameDir(String gameDir) async {
    final file = File('$gameDir${Platform.pathSeparator}$fileName');
    const encoder = JsonEncoder.withIndent('  ');
    await file.writeAsString('${encoder.convert(toJson())}\n');
  }
}
