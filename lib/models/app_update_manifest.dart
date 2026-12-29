class AppUpdateManifest {
  const AppUpdateManifest({
    required this.schemaVersion,
    required this.version,
    required this.publishedAt,
    required this.installerUrl,
    required this.installerSize,
    required this.installerSha256,
    required this.releaseNotes,
    required this.mandatory,
  });

  final int schemaVersion;
  final String version;
  final DateTime publishedAt;
  final String installerUrl;
  final int installerSize;
  final String installerSha256;
  final String releaseNotes;
  final bool mandatory;

  factory AppUpdateManifest.fromJson(Map<String, dynamic> json) {
    final installer = Map<String, dynamic>.from(
      json['installer'] as Map? ?? const {},
    );
    final url = (installer['url'] as String? ?? '').trim();
    final sha = (installer['sha256'] as String? ?? '').trim().toLowerCase();
    final size = (installer['size'] as num?)?.toInt() ?? 0;
    final version = (json['version'] as String? ?? '').trim();
    if (version.isEmpty) {
      throw const FormatException('Manifesto do launcher sem versão.');
    }
    if (!url.startsWith('https://')) {
      throw FormatException('URL do instalador não é HTTPS: $url');
    }
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)) {
      throw const FormatException('SHA-256 inválido no manifesto do launcher.');
    }
    if (size <= 0) {
      throw const FormatException('Tamanho inválido no manifesto do launcher.');
    }
    return AppUpdateManifest(
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
      version: version,
      publishedAt: DateTime.parse(json['publishedAt'] as String).toUtc(),
      installerUrl: url,
      installerSize: size,
      installerSha256: sha,
      releaseNotes: (json['releaseNotes'] as String? ?? '').trim(),
      mandatory: json['mandatory'] != false,
    );
  }

  /// Compara versões semânticas `MAJOR.MINOR.PATCH`. Retorna true se `remote` > `current`.
  static bool isNewerVersion(String current, String remote) {
    List<int> parse(String v) =>
        v.split('+').first.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final a = parse(current);
    final b = parse(remote);
    final len = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < len; i++) {
      final ai = i < a.length ? a[i] : 0;
      final bi = i < b.length ? b[i] : 0;
      if (bi != ai) return bi > ai;
    }
    return false;
  }
}
