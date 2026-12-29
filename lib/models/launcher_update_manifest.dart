import 'dart:convert';

/// Compara duas versões semver/calver simples (ex.: "0.4.1-wave2-v47" vs "0.4.2").
/// Retorna < 0 se a < b, 0 se iguais, > 0 se a > b.
int compareVersions(String a, String b) {
  List<int> parseCore(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final core = cleaned.split(RegExp(r'[-+]')).first;
    final parts = core.split('.');
    return parts.map((p) => int.tryParse(p) ?? 0).toList();
  }

  final pa = parseCore(a);
  final pb = parseCore(b);
  final maxLen = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < maxLen; i++) {
    final va = i < pa.length ? pa[i] : 0;
    final vb = i < pb.length ? pb[i] : 0;
    if (va != vb) return va.compareTo(vb);
  }

  final hasPreA = a.contains('-');
  final hasPreB = b.contains('-');
  if (hasPreA == hasPreB) {
    if (!hasPreA) return 0;
    return a.substring(a.indexOf('-') + 1).compareTo(b.substring(b.indexOf('-') + 1));
  }
  // Versão estável sem sufixo é maior que pré-release com o mesmo core.
  return hasPreA ? -1 : 1;
}

class LauncherUpdateManifest {
  const LauncherUpdateManifest({
    required this.schema,
    required this.version,
    required this.mandatory,
    required this.minSupportedVersion,
    required this.assetName,
    required this.downloadUrl,
    required this.sizeBytes,
    required this.sha256,
    required this.releaseNotes,
    this.publishedAt = '',
  });

  final int schema;
  final String version;
  final bool mandatory;
  final String minSupportedVersion;
  final String assetName;
  final String downloadUrl;
  final int sizeBytes;
  final String sha256;
  final String releaseNotes;
  final String publishedAt;

  bool get isValid =>
      schema >= 1 &&
      version.isNotEmpty &&
      assetName.isNotEmpty &&
      downloadUrl.isNotEmpty &&
      sizeBytes > 0 &&
      sha256.length == 64;

  bool isUpdateAvailable(String currentVersion) =>
      compareVersions(version, currentVersion) > 0;

  bool isMandatoryFor(String currentVersion) {
    if (!isUpdateAvailable(currentVersion)) return false;
    if (mandatory) return true;
    if (minSupportedVersion.isNotEmpty &&
        compareVersions(currentVersion, minSupportedVersion) < 0) {
      return true;
    }
    return false;
  }

  factory LauncherUpdateManifest.fromJsonString(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('launcher_manifest.json deve ser um objeto JSON.');
    }
    return LauncherUpdateManifest.fromJson(decoded);
  }

  /// Aceita tanto o formato canônico do generate_launcher_manifest.py (padrão NTE)
  /// quanto o formato plano legado.
  factory LauncherUpdateManifest.fromJson(Map<String, dynamic> json) {
    final installer = json['installer'];
    if (installer is Map<String, dynamic>) {
      final url = installer['url'] as String? ?? '';
      final uri = Uri.tryParse(url);
      final inferredName = (uri != null && uri.pathSegments.isNotEmpty)
          ? uri.pathSegments.last
          : 'Arknights-Launcher-Traducao-PTBR-Setup.exe';
      return LauncherUpdateManifest(
        schema: (json['schemaVersion'] as num? ?? json['schema'] as num? ?? 0).toInt(),
        version: json['version'] as String? ?? '',
        mandatory: json['mandatory'] as bool? ?? false,
        minSupportedVersion: json['min_supported_version'] as String? ?? '',
        assetName: json['asset_name'] as String? ?? inferredName,
        downloadUrl: url,
        sizeBytes: (installer['size'] as num? ?? 0).toInt(),
        sha256: (installer['sha256'] as String? ?? '').toLowerCase(),
        releaseNotes: (json['releaseNotes'] as String? ?? json['release_notes'] as String? ?? ''),
        publishedAt: json['publishedAt'] as String? ?? '',
      );
    }

    return LauncherUpdateManifest(
      schema: (json['schema'] as num? ?? json['schemaVersion'] as num? ?? 0).toInt(),
      version: json['version'] as String? ?? '',
      mandatory: json['mandatory'] as bool? ?? false,
      minSupportedVersion: json['min_supported_version'] as String? ?? '',
      assetName: json['asset_name'] as String? ?? '',
      downloadUrl: json['download_url'] as String? ?? '',
      sizeBytes: (json['size_bytes'] as num? ?? 0).toInt(),
      sha256: (json['sha256'] as String? ?? '').toLowerCase(),
      releaseNotes: json['release_notes'] as String? ?? json['releaseNotes'] as String? ?? '',
      publishedAt: json['publishedAt'] as String? ?? '',
    );
  }
}
