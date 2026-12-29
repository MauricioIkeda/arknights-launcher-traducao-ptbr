import 'dart:convert';

import 'package:arknights_ptbr_launcher/models/launcher_update_manifest.dart';
import 'package:arknights_ptbr_launcher/models/translation_manifest.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses TranslationManifest and builds short summary', () {
    final raw = jsonEncode({
      'schema': 1,
      'version': '0.4.1-wave2-v47',
      'game_version': '043.0.0',
      'released_at_utc': '2026-12-28T21:00:00Z',
      'asset_name': 'arknights-ptbr-0.4.1-wave2-v47.zip',
      'download_url': 'https://example.invalid/arknights-ptbr-0.4.1-wave2-v47.zip',
      'size_bytes': 8341790,
      'sha256': 'a' * 64,
      'file_count': 17,
      'contents_summary': {
        'pack': {'exact_count': 15985, 'context_ui_count': 3674},
        'story_preview': {'active_targets': 74055, 'scenes_count': 813},
      },
      'files': {
        'ArknightsPTBR/ptbr-pack.json': {'sha256': 'b' * 64, 'bytes': 123},
      },
    });

    final manifest = TranslationManifest.fromJsonString(raw);
    expect(manifest.isValid, isTrue);
    expect(manifest.version, '0.4.1-wave2-v47');
    expect(manifest.shortSummary, contains('15985 UI/tabelas'));
    expect(manifest.shortSummary, contains('74055 falas (813 cenas)'));
  });

  test('compares versions and detects mandatory launcher update', () {
    expect(compareVersions('0.1.0', '0.2.0'), lessThan(0));
    expect(compareVersions('0.4.1-wave2', '0.4.1'), lessThan(0));
    expect(compareVersions('1.0.0', '0.9.9'), greaterThan(0));
    expect(compareVersions('0.1.0', '0.1.0'), 0);

    final lm = LauncherUpdateManifest.fromJsonString(jsonEncode({
      'schema': 1,
      'version': '0.3.0',
      'mandatory': false,
      'min_supported_version': '0.2.0',
      'asset_name': 'Setup.exe',
      'download_url': 'https://example.invalid/Setup.exe',
      'size_bytes': 1000,
      'sha256': 'c' * 64,
      'release_notes': 'Correções',
    }));

    expect(lm.isValid, isTrue);
    expect(lm.isUpdateAvailable('0.1.0'), isTrue);
    expect(lm.isMandatoryFor('0.1.0'), isTrue);
    expect(lm.isMandatoryFor('0.2.0'), isFalse);
  });

  test('parses canonical NTE-style launcher_manifest.json schema', () {
    final lm = LauncherUpdateManifest.fromJsonString(jsonEncode({
      'schemaVersion': 1,
      'version': '0.2.0',
      'publishedAt': '2026-12-29T00:00:00Z',
      'installer': {
        'url': 'https://github.com/MauricioIkeda/arknights-launcher-traducao-ptbr/releases/download/v0.2.0/Arknights-Launcher-Traducao-PTBR-Setup.exe',
        'size': 12345678,
        'sha256': 'd' * 64,
      },
      'releaseNotes': 'Auto-update via Inno Setup',
      'mandatory': true,
    }));

    expect(lm.isValid, isTrue);
    expect(lm.assetName, 'Arknights-Launcher-Traducao-PTBR-Setup.exe');
    expect(lm.sizeBytes, 12345678);
    expect(lm.isUpdateAvailable('0.1.0'), isTrue);
    expect(lm.isMandatoryFor('0.1.0'), isTrue);
  });
}
