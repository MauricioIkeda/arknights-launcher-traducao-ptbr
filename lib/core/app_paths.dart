import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class AppPaths {
  const AppPaths._(this.root);

  final Directory root;

  Directory get logs => Directory(p.join(root.path, 'logs'));
  Directory get cache => Directory(p.join(root.path, 'cache'));
  Directory get diagnostics => Directory(p.join(root.path, 'diagnostics'));
  Directory get staging => Directory(p.join(root.path, 'staging'));
  Directory get updates => Directory(p.join(root.path, 'updates'));
  Directory get installations => Directory(p.join(root.path, 'installations'));

  File get logFile => File(p.join(logs.path, 'launcher.log'));
  File get cachedManifestFile =>
      File(p.join(cache.path, 'translation_manifest.json'));
  File get diagnosticEventsFile =>
      File(p.join(diagnostics.path, 'events.jsonl'));

  static Future<AppPaths> create() async {
    Directory base;
    if (Platform.isWindows) {
      final localAppData = Platform.environment['LOCALAPPDATA'];
      if (localAppData != null && localAppData.trim().isNotEmpty) {
        base = Directory(
          p.join(localAppData.trim(), 'ArknightsLauncherTraducaoPTBR'),
        );
      } else {
        final support = await getApplicationSupportDirectory();
        base = Directory(p.join(support.path, 'ArknightsLauncherTraducaoPTBR'));
      }
    } else {
      final support = await getApplicationSupportDirectory();
      base = Directory(p.join(support.path, 'ArknightsLauncherTraducaoPTBR'));
    }

    final paths = AppPaths._(base);
    await paths.ensureDirectories();
    return paths;
  }

  static Future<AppPaths> forTesting(Directory root) async {
    final paths = AppPaths._(root);
    await paths.ensureDirectories();
    return paths;
  }

  Future<void> ensureDirectories() async {
    for (final dir in [
      root,
      logs,
      cache,
      diagnostics,
      staging,
      updates,
      installations,
    ]) {
      await dir.create(recursive: true);
    }
  }

  String installationIdFor(String canonicalGameDir) {
    final normalized = p
        .normalize(canonicalGameDir)
        .replaceAll('\\', '/')
        .toLowerCase();
    return sha256.convert(utf8.encode(normalized)).toString().substring(0, 16);
  }

  Directory installationDirFor(String canonicalGameDir) => Directory(
    p.join(installations.path, installationIdFor(canonicalGameDir)),
  );

  File receiptFileFor(String canonicalGameDir) =>
      File(p.join(installationDirFor(canonicalGameDir).path, 'receipt.json'));

  Directory originalsDirFor(String canonicalGameDir) =>
      Directory(p.join(installationDirFor(canonicalGameDir).path, 'originals'));

  Directory transactionsDirFor(String canonicalGameDir) => Directory(
    p.join(installationDirFor(canonicalGameDir).path, 'transactions'),
  );
}
