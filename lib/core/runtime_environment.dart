import 'dart:io';

class RuntimeEnvironment {
  static bool get isWineOrProton {
    final env = Platform.environment;
    return env.containsKey('WINEPREFIX') ||
        env.containsKey('WINEARCH') ||
        env.containsKey('WINEDLLOVERRIDES') ||
        env.containsKey('STEAM_COMPAT_DATA_PATH');
  }

  static Map<String, Object?> snapshot() => {
    'operatingSystem': Platform.operatingSystem,
    'operatingSystemVersion': Platform.operatingSystemVersion,
    'numberOfProcessors': Platform.numberOfProcessors,
    'isWineOrProton': isWineOrProton,
    'localeName': Platform.localeName,
  };
}
