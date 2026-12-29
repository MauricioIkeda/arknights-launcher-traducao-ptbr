class PackageEntry {
  const PackageEntry({
    required this.fileName,
    required this.url,
    required this.size,
    required this.sha256,
  });

  final String fileName;
  final String url;
  final int size;
  final String sha256;

  factory PackageEntry.fromJson(Map<String, dynamic> json) {
    final url = (json['url'] as String? ?? '').trim();
    final sha = (json['sha256'] as String? ?? '').trim().toLowerCase();
    final size = (json['size'] as num?)?.toInt() ?? 0;
    final fileName = (json['fileName'] as String? ?? '').trim();
    if (url.isEmpty || !url.startsWith('https://')) {
      throw FormatException('URL de pacote inválida ou não HTTPS: $url');
    }
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)) {
      throw FormatException('SHA-256 inválido para pacote $fileName');
    }
    if (size <= 0) {
      throw FormatException('Tamanho inválido para pacote $fileName');
    }
    return PackageEntry(fileName: fileName, url: url, size: size, sha256: sha);
  }

  Map<String, dynamic> toJson() => {
    'fileName': fileName,
    'url': url,
    'size': size,
    'sha256': sha256,
  };
}

class ManifestFilePin {
  const ManifestFilePin({required this.size, required this.sha256});

  final int size;
  final String sha256;

  factory ManifestFilePin.fromJson(Map<String, dynamic> json) {
    return ManifestFilePin(
      size:
          (json['size'] as num?)?.toInt() ??
          (json['bytes'] as num?)?.toInt() ??
          0,
      sha256: (json['sha256'] as String? ?? '').trim().toLowerCase(),
    );
  }

  Map<String, dynamic> toJson() => {'size': size, 'sha256': sha256};
}

class TranslationManifest {
  const TranslationManifest({
    required this.schemaVersion,
    required this.translationVersion,
    required this.publishedAt,
    required this.gameVersion,
    required this.sourceHash,
    required this.releaseNotes,
    required this.translationPackage,
    required this.bepinexPackage,
    required this.unityLibsPackage,
    required this.files,
    required this.isPlaceholder,
  });

  final int schemaVersion;
  final String translationVersion;
  final DateTime publishedAt;
  final String gameVersion;
  final String? sourceHash;
  final String releaseNotes;
  final PackageEntry? translationPackage;
  final PackageEntry? bepinexPackage;
  final PackageEntry? unityLibsPackage;
  final Map<String, ManifestFilePin> files;
  final bool isPlaceholder;

  bool get hasInstallablePackages =>
      !isPlaceholder &&
      translationPackage != null &&
      bepinexPackage != null &&
      unityLibsPackage != null;

  int get totalDownloadBytes =>
      (translationPackage?.size ?? 0) +
      (bepinexPackage?.size ?? 0) +
      (unityLibsPackage?.size ?? 0);

  factory TranslationManifest.fromJson(Map<String, dynamic> json) {
    final schema =
        (json['schemaVersion'] as num?)?.toInt() ??
        (json['schema'] as num?)?.toInt() ??
        1;
    final version =
        (json['translationVersion'] as String? ??
                json['version'] as String? ??
                '')
            .trim();
    final publishedRaw =
        (json['publishedAt'] as String? ??
                json['released_at_utc'] as String? ??
                '')
            .trim();
    final publishedAt = publishedRaw.isNotEmpty
        ? DateTime.parse(publishedRaw).toUtc()
        : DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    final gameVersion =
        (json['gameVersion'] as String? ??
                json['game_version'] as String? ??
                '043.0.0')
            .trim();
    final sourceHashRaw = (json['sourceHash'] as String?)?.trim().toLowerCase();
    final releaseNotes =
        (json['releaseNotes'] as String? ??
                json['release_notes'] as String? ??
                '')
            .trim();
    final isPlaceholder = json['placeholder'] == true || version.isEmpty;

    PackageEntry? transPkg;
    PackageEntry? bepPkg;
    PackageEntry? libsPkg;
    if (json['packages'] is Map) {
      final pkgs = Map<String, dynamic>.from(json['packages'] as Map);
      if (pkgs['translation'] is Map) {
        transPkg = PackageEntry.fromJson(
          Map<String, dynamic>.from(pkgs['translation'] as Map),
        );
      }
      if (pkgs['bepinex'] is Map) {
        bepPkg = PackageEntry.fromJson(
          Map<String, dynamic>.from(pkgs['bepinex'] as Map),
        );
      }
      if (pkgs['unityLibs'] is Map) {
        libsPkg = PackageEntry.fromJson(
          Map<String, dynamic>.from(pkgs['unityLibs'] as Map),
        );
      }
    }

    final filesMap = <String, ManifestFilePin>{};
    if (json['files'] is Map) {
      final rawFiles = Map<String, dynamic>.from(json['files'] as Map);
      rawFiles.forEach((key, value) {
        if (value is Map) {
          filesMap[key.replaceAll('\\', '/')] = ManifestFilePin.fromJson(
            Map<String, dynamic>.from(value),
          );
        }
      });
    }

    return TranslationManifest(
      schemaVersion: schema,
      translationVersion: version,
      publishedAt: publishedAt,
      gameVersion: gameVersion,
      sourceHash: (sourceHashRaw != null && sourceHashRaw.isNotEmpty)
          ? sourceHashRaw
          : null,
      releaseNotes: releaseNotes,
      translationPackage: transPkg,
      bepinexPackage: bepPkg,
      unityLibsPackage: libsPkg,
      files: Map.unmodifiable(filesMap),
      isPlaceholder: isPlaceholder,
    );
  }

  Map<String, dynamic> toJson() => {
    'schemaVersion': schemaVersion,
    'translationVersion': translationVersion,
    'publishedAt': publishedAt.toUtc().toIso8601String(),
    'gameVersion': gameVersion,
    if (sourceHash != null) 'sourceHash': sourceHash,
    'releaseNotes': releaseNotes,
    if (isPlaceholder) 'placeholder': true,
    if (hasInstallablePackages)
      'packages': {
        'translation': translationPackage!.toJson(),
        'bepinex': bepinexPackage!.toJson(),
        'unityLibs': unityLibsPackage!.toJson(),
      },
    'files': files.map((k, v) => MapEntry(k, v.toJson())),
  };
}
