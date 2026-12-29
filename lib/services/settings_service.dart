import 'package:shared_preferences/shared_preferences.dart';

import '../core/launcher_log.dart';

class SettingsService {
  SettingsService({this.log});

  static const _gameDirectoryKey = 'arknights_game_directory';
  final LauncherLog? log;

  Future<String?> loadGameDirectory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = prefs.getString(_gameDirectoryKey)?.trim();
      return (value != null && value.isNotEmpty) ? value : null;
    } catch (error, stackTrace) {
      await log?.error(
        'Falha ao ler pasta do jogo nas preferências.',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<void> saveGameDirectory(String? gameDirectory) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (gameDirectory == null || gameDirectory.trim().isEmpty) {
        await prefs.remove(_gameDirectoryKey);
      } else {
        await prefs.setString(_gameDirectoryKey, gameDirectory.trim());
      }
    } catch (error, stackTrace) {
      await log?.error(
        'Falha ao salvar pasta do jogo nas preferências.',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}
