import 'dart:io';

import 'package:path/path.dart' as p;

class GameDiscoveryService {
  static const List<String> relativeInstallSubpaths = [
    r'YostarGames\Arknights_EN',
    r'Games\Arknights_EN',
    r'Program Files\YostarGames\Arknights_EN',
    r'Program Files (x86)\YostarGames\Arknights_EN',
  ];

  File metadataFileFor(String gameDir) => File(
    p.join(
      gameDir,
      'Arknights_Data',
      'il2cpp_data',
      'Metadata',
      'global-metadata.dat',
    ),
  );

  bool isValidGameDir(String? rawPath) {
    if (rawPath == null || rawPath.trim().isEmpty) return false;
    final dir = rawPath.trim();
    final exe = File(p.join(dir, 'Arknights.exe'));
    final dataDir = Directory(p.join(dir, 'Arknights_Data'));
    final meta = metadataFileFor(dir);
    return exe.existsSync() && dataDir.existsSync() && meta.existsSync();
  }

  /// Aceita a pasta raiz ou subpastas (ex.: Arknights_Data) e normaliza.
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
    if (Platform.isWindows) {
      final regPath = await _discoverFromRegistry();
      if (regPath != null && isValidGameDir(regPath)) return regPath;
    }
    return null;
  }

  Future<String?> _discoverFromRegistry() async {
    try {
      const cmd =
          r"Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',"
          r" 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',"
          r" 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall' "
          r'-ErrorAction SilentlyContinue | ForEach-Object { Get-ItemProperty $_.PSPath } | '
          r"Where-Object { $_.DisplayName -match 'Arknights' -and $_.InstallLocation } | "
          r'Select-Object -First 1 -ExpandProperty InstallLocation';
      final res = await Process.run('powershell', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        cmd,
      ]);
      if (res.exitCode != 0) return null;
      final out = (res.stdout as String? ?? '').trim();
      return normalizeGameDir(out);
    } catch (_) {
      return null;
    }
  }

  Future<bool> isGameRunning() async {
    if (!Platform.isWindows) return false;
    try {
      final result = await Process.run('tasklist', const [
        '/FI',
        'IMAGENAME eq Arknights.exe',
        '/NH',
      ]);
      final out = (result.stdout as String? ?? '');
      return out.toLowerCase().contains('arknights.exe');
    } catch (_) {
      return false;
    }
  }

  Future<int?> getFreeDiskBytes(String path) async {
    if (!Platform.isWindows) return null;
    try {
      final normalized = p.normalize(p.absolute(path));
      final match = RegExp(r'^([A-Za-z]):').firstMatch(normalized);
      if (match == null) return null;
      final driveLetter = match.group(1)!.toUpperCase();
      final res = await Process.run('powershell', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        "(Get-PSDrive -Name '$driveLetter').Free",
      ]);
      if (res.exitCode != 0) return null;
      return int.tryParse((res.stdout as String? ?? '').trim());
    } catch (_) {
      return null;
    }
  }
}
