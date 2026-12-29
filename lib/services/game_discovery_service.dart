import 'dart:io';

import 'package:path/path.dart' as p;

class GameDiscoveryService {
  static const List<String> relativeInstallSubpaths = [
    r'YostarGames\Arknights_EN',
    r'Games\Arknights_EN',
    r'Program Files\YostarGames\Arknights_EN',
    r'Program Files (x86)\YostarGames\Arknights_EN',
  ];

  bool isValidGameDir(String? rawPath) {
    if (rawPath == null || rawPath.trim().isEmpty) return false;
    final dir = rawPath.trim();
    final exe = File(p.join(dir, 'Arknights.exe'));
    final dataDir = Directory(p.join(dir, 'Arknights_Data'));
    final meta = File(
      p.join(dir, 'Arknights_Data', 'il2cpp_data', 'Metadata', 'global-metadata.dat'),
    );
    return exe.existsSync() && dataDir.existsSync() && meta.existsSync();
  }

  /// Aceita a pasta raiz ou uma subpasta (ex.: Arknights_Data) e normaliza.
  String? normalizeGameDir(String? rawPath) {
    if (rawPath == null || rawPath.trim().isEmpty) return null;
    final trimmed = p.normalize(rawPath.trim());
    if (isValidGameDir(trimmed)) return trimmed;
    final parent = p.dirname(trimmed);
    if (parent != trimmed && isValidGameDir(parent)) return parent;
    return null;
  }

  Future<String?> autoDetectGameDir() async {
    for (var code = 'C'.codeUnitAt(0); code <= 'Z'.codeUnitAt(0); code++) {
      final drive = '${String.fromCharCode(code)}:\\';
      if (!Directory(drive).existsSync()) continue;
      for (final sub in relativeInstallSubpaths) {
        final candidate = p.join(drive, sub);
        if (isValidGameDir(candidate)) return candidate;
      }
    }
    return null;
  }

  Future<bool> isGameRunning() async {
    if (!Platform.isWindows) return false;
    try {
      final result = await Process.run(
        'tasklist',
        const ['/FI', 'IMAGENAME eq Arknights.exe', '/NH'],
      );
      final out = (result.stdout as String? ?? '');
      return out.toLowerCase().contains('arknights.exe');
    } catch (_) {
      return false;
    }
  }
}
