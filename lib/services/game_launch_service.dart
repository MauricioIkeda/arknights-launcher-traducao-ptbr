import 'dart:io';

import 'package:path/path.dart' as p;

class GameLaunchService {
  /// Inicia Arknights.exe respeitando o prompt nativo de UAC do Windows (sem contorno).
  Future<void> launchGame(String gameDir) async {
    final exePath = p.join(gameDir, 'Arknights.exe');
    if (!await File(exePath).exists()) {
      throw FileSystemException('Arknights.exe não encontrado.', exePath);
    }

    final escapedExe = exePath.replaceAll("'", "''");
    final escapedDir = gameDir.replaceAll("'", "''");
    final result = await Process.run(
      'powershell',
      [
        '-NoProfile',
        '-Command',
        "Start-Process -FilePath '$escapedExe' -WorkingDirectory '$escapedDir'",
      ],
    );
    if (result.exitCode != 0) {
      throw ProcessException(
        'powershell',
        const ['Start-Process'],
        (result.stderr as String? ?? 'Falha ao iniciar o jogo.'),
        result.exitCode,
      );
    }
  }

  /// Executa o instalador Inno Setup validado em modo silencioso (fecha, atualiza e reabre).
  Future<void> launchInstaller(String installerPath) async {
    if (!await File(installerPath).exists()) {
      throw FileSystemException('Instalador não encontrado.', installerPath);
    }
    await Process.start(
      installerPath,
      const [
        '/SP-',
        '/VERYSILENT',
        '/SUPPRESSMSGBOXES',
        '/NORESTART',
        '/CLOSEAPPLICATIONS',
        '/RESTARTAPPLICATIONS',
      ],
      mode: ProcessStartMode.detached,
    );
  }
}
