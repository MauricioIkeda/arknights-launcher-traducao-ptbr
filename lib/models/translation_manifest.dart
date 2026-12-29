import 'dart:convert';

class ManifestFileEntry {
  const ManifestFileEntry({
    required this.sha256,
    required this.bytes,
  });

  final String sha256;
  final int bytes;

  factory ManifestFileEntry.fromJson(Map<String, dynamic> json) {
    return ManifestFileEntry(
      sha256: (json['sha256'] as String? ?? '').toLowerCase(),
      bytes: (json['bytes'] as num? ?? 0).toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'sha256': sha256,
        'bytes': bytes,
      };
}

class TranslationManifest {
  const TranslationManifest({
    required this.schema,
    required this.version,
    required this.gameVersion,
    required this.releasedAtUtc,
    required this.assetName,
    required this.sizeBytes,
    required this.sha256,
    required this.fileCount,
    required this.contentsSummary,
    required this.files,
    this.downloadUrl,
    this.bepinexUrl,
    this.bepinexSha256,
    this.bepinexSizeBytes,
    this.unityLibsUrl,
    this.unityLibsSha256,
    this.unityLibsSizeBytes,
    this.releaseNotes,
  });

  final int schema;
  final String version;
  final String gameVersion;
  final String releasedAtUtc;
  final String assetName;
  final int sizeBytes;
  final String sha256;
  final int fileCount;
  final Map<String, dynamic> contentsSummary;
  final Map<String, ManifestFileEntry> files;
  final String? downloadUrl;
  final String? bepinexUrl;
  final String? bepinexSha256;
  final int? bepinexSizeBytes;
  final String? unityLibsUrl;
  final String? unityLibsSha256;
  final int? unityLibsSizeBytes;
  final String? releaseNotes;

  bool get isValid =>
      schema >= 1 &&
      version.isNotEmpty &&
      gameVersion.isNotEmpty &&
      assetName.isNotEmpty &&
      sizeBytes > 0 &&
      sha256.length == 64;

  String get shortSummary {
    final pack = contentsSummary['pack'];
    final story = contentsSummary['story_preview'];
    final parts = <String>[];
    if (pack is Map<String, dynamic>) {
      final exact = pack['exact_count'];
      final ctx = pack['context_ui_count'];
      if (exact != null) parts.add('$exact UI/tabelas');
      if (ctx != null) parts.add('$ctx contextuais');
    }
    if (story is Map<String, dynamic>) {
      final lines = story['active_targets'];
      final scenes = story['scenes_count'];
      if (lines != null && scenes != null) {
        parts.add('$lines falas ($scenes cenas)');
      }
    }
    if (parts.isEmpty) {
      return '$fileCount arquivos (${(sizeBytes / (1024 * 1024)).toStringAsFixed(2)} MB)';
    }
    return parts.join(' • ');
  }

  factory TranslationManifest.fromJsonString(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('translation-manifest.json deve ser um objeto JSON.');
    }
    return TranslationManifest.fromJson(decoded);
  }

  factory TranslationManifest.fromJson(Map<String, dynamic> json) {
    final rawFiles = json['files'];
    final parsedFiles = <String, ManifestFileEntry>{};
    if (rawFiles is Map<String, dynamic>) {
      for (final entry in rawFiles.entries) {
        if (entry.value is Map<String, dynamic>) {
          parsedFiles[entry.key] = ManifestFileEntry.fromJson(
            entry.value as Map<String, dynamic>,
          );
        }
      }
    }

    final rawSummary = json['contents_summary'];
    return TranslationManifest(
      schema: (json['schema'] as num? ?? 0).toInt(),
      version: json['version'] as String? ?? '',
      gameVersion: json['game_version'] as String? ?? '',
      releasedAtUtc: json['released_at_utc'] as String? ?? '',
      assetName: json['asset_name'] as String? ?? '',
      sizeBytes: (json['size_bytes'] as num? ?? 0).toInt(),
      sha256: (json['sha256'] as String? ?? '').toLowerCase(),
      fileCount: (json['file_count'] as num? ?? parsedFiles.length).toInt(),
      contentsSummary: rawSummary is Map<String, dynamic> ? rawSummary : const {},
      files: parsedFiles,
      downloadUrl: _optString(json['download_url']),
      bepinexUrl: _optString(json['bepinex_url']),
      bepinexSha256: _optString(json['bepinex_sha256'])?.toLowerCase(),
      bepinexSizeBytes: (json['bepinex_size_bytes'] as num?)?.toInt(),
      unityLibsUrl: _optString(json['unity_libs_url']),
      unityLibsSha256: _optString(json['unity_libs_sha256'])?.toLowerCase(),
      unityLibsSizeBytes: (json['unity_libs_size_bytes'] as num?)?.toInt(),
      releaseNotes: _optString(json['release_notes']),
    );
  }

  static String? _optString(Object? value) {
    if (value is String && value.trim().isNotEmpty) return value.trim();
    return null;
  }
}
