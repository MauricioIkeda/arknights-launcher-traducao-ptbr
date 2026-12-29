class InstalledFileRecord {
  const InstalledFileRecord({
    required this.relativePath,
    required this.size,
    required this.sha256,
  });

  final String relativePath;
  final int size;
  final String sha256;

  factory InstalledFileRecord.fromJson(Map<String, dynamic> json) {
    return InstalledFileRecord(
      relativePath: (json['relativePath'] as String? ?? '').replaceAll(
        '\\',
        '/',
      ),
      size: (json['size'] as num?)?.toInt() ?? 0,
      sha256: (json['sha256'] as String? ?? '').toLowerCase(),
    );
  }

  Map<String, dynamic> toJson() => {
    'relativePath': relativePath,
    'size': size,
    'sha256': sha256,
  };
}

class InstallReceipt {
  const InstallReceipt({
    required this.schemaVersion,
    required this.installationId,
    required this.canonicalGameDir,
    required this.translationVersion,
    required this.gameVersion,
    required this.sourceHash,
    required this.publishedAtUtc,
    required this.installedAtUtc,
    required this.metadataOriginalSha256,
    required this.metadataNormalizedSha256,
    required this.installedFiles,
    required this.backedUpOriginals,
    required this.createdDirectories,
  });

  final int schemaVersion;
  final String installationId;
  final String canonicalGameDir;
  final String translationVersion;
  final String gameVersion;
  final String? sourceHash;
  final DateTime? publishedAtUtc;
  final DateTime installedAtUtc;
  final String? metadataOriginalSha256;
  final String? metadataNormalizedSha256;
  final List<InstalledFileRecord> installedFiles;
  final List<String> backedUpOriginals;
  final List<String> createdDirectories;

  factory InstallReceipt.fromJson(Map<String, dynamic> json) {
    final files = (json['installedFiles'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => InstalledFileRecord.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    return InstallReceipt(
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 2,
      installationId: json['installationId'] as String? ?? '',
      canonicalGameDir: json['canonicalGameDir'] as String? ?? '',
      translationVersion: json['translationVersion'] as String? ?? '',
      gameVersion: json['gameVersion'] as String? ?? '',
      sourceHash: json['sourceHash'] as String?,
      publishedAtUtc: (json['publishedAtUtc'] as String?)?.isNotEmpty == true
          ? DateTime.parse(json['publishedAtUtc'] as String).toUtc()
          : null,
      installedAtUtc: DateTime.parse(
        json['installedAtUtc'] as String? ??
            DateTime.now().toUtc().toIso8601String(),
      ).toUtc(),
      metadataOriginalSha256: json['metadataOriginalSha256'] as String?,
      metadataNormalizedSha256: json['metadataNormalizedSha256'] as String?,
      installedFiles: files,
      backedUpOriginals:
          (json['backedUpOriginals'] as List<dynamic>? ?? const [])
              .map((e) => e.toString().replaceAll('\\', '/'))
              .toList(),
      createdDirectories:
          (json['createdDirectories'] as List<dynamic>? ?? const [])
              .map((e) => e.toString().replaceAll('\\', '/'))
              .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
    'schemaVersion': schemaVersion,
    'installationId': installationId,
    'canonicalGameDir': canonicalGameDir,
    'translationVersion': translationVersion,
    'gameVersion': gameVersion,
    if (sourceHash != null) 'sourceHash': sourceHash,
    if (publishedAtUtc != null)
      'publishedAtUtc': publishedAtUtc!.toUtc().toIso8601String(),
    'installedAtUtc': installedAtUtc.toUtc().toIso8601String(),
    if (metadataOriginalSha256 != null)
      'metadataOriginalSha256': metadataOriginalSha256,
    if (metadataNormalizedSha256 != null)
      'metadataNormalizedSha256': metadataNormalizedSha256,
    'installedFiles': installedFiles.map((e) => e.toJson()).toList(),
    'backedUpOriginals': backedUpOriginals,
    'createdDirectories': createdDirectories,
  };
}
