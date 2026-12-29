import 'translation_manifest.dart';

enum ManifestSource { remote, cache, bundled }

class LoadedTranslationManifest {
  const LoadedTranslationManifest({
    required this.manifest,
    required this.source,
  });

  final TranslationManifest manifest;
  final ManifestSource source;

  String get sourceLabel => switch (source) {
    ManifestSource.remote => 'Online (oficial)',
    ManifestSource.cache => 'Cache local',
    ManifestSource.bundled => 'Embutido',
  };
}
