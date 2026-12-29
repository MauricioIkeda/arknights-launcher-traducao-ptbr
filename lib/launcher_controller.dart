import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models/launcher_update_manifest.dart';
import 'models/translation_manifest.dart';
import 'services/diagnostic_service.dart';
import 'services/download_service.dart';
import 'services/game_discovery_service.dart';
import 'services/game_launch_service.dart';
import 'services/installer_service.dart';
import 'services/manifest_service.dart';

const String kFallbackLauncherVersion = '0.1.0';
const String kDefaultTranslationManifestUrl = String.fromEnvironment(
  'ARKNIGHTS_MANIFEST_URL',
  defaultValue:
      'https://raw.githubusercontent.com/MauricioIkeda/'
      'arknights-launcher-traducao-ptbr/main/assets/manifest/'
      'translation_manifest.json',
);
const String kDefaultLauncherManifestUrl = String.fromEnvironment(
  'ARKNIGHTS_LAUNCHER_MANIFEST_URL',
  defaultValue:
      'https://raw.githubusercontent.com/MauricioIkeda/'
      'arknights-launcher-traducao-ptbr/main/assets/manifest/'
      'launcher_manifest.json',
);

const String _prefGameDir = 'arknights_ptbr_game_dir';
const String _prefTranslationManifestUrl = 'arknights_ptbr_translation_manifest_url';
const String _prefLauncherManifestUrl = 'arknights_ptbr_launcher_manifest_url';

enum LauncherBusyAction {
  none,
  checking,
  installing,
  verifying,
  removing,
  updatingLauncher,
  exportingDiagnostic,
}

class LauncherController extends ChangeNotifier {
  LauncherController({
    GameDiscoveryService? discovery,
    ManifestService? manifestService,
    DownloadService? downloadService,
    InstallerService? installerService,
    DiagnosticService? diagnosticService,
    GameLaunchService? launchService,
  })  : _discovery = discovery ?? GameDiscoveryService(),
        _manifestService = manifestService ?? ManifestService(),
        _downloadService = downloadService ?? DownloadService(),
        _installerService = installerService ?? InstallerService(),
        _diagnosticService = diagnosticService ?? DiagnosticService(),
        _launchService = launchService ?? GameLaunchService();

  final GameDiscoveryService _discovery;
  final ManifestService _manifestService;
  final DownloadService _downloadService;
  final InstallerService _installerService;
  final DiagnosticService _diagnosticService;
  final GameLaunchService _launchService;

  String? gameDir;
  String currentLauncherVersion = kFallbackLauncherVersion;
  String translationManifestUrl = kDefaultTranslationManifestUrl;
  String launcherManifestUrl = kDefaultLauncherManifestUrl;

  TranslationManifest? latestTranslation;
  LauncherUpdateManifest? latestLauncher;
  VerifyResult? verifyResult;

  LauncherBusyAction busyAction = LauncherBusyAction.none;
  double progress = 0;
  String statusMessage = 'Pronto.';
  String? errorMessage;
  final List<String> logs = <String>[];

  bool get isBusy => busyAction != LauncherBusyAction.none;
  bool get hasValidGameDir => _discovery.isValidGameDir(gameDir);
  bool get isInstalled => verifyResult?.installed ?? false;
  String? get installedVersion => verifyResult?.translationVersion;

  bool get hasLauncherUpdate =>
      latestLauncher != null &&
      latestLauncher!.isUpdateAvailable(currentLauncherVersion);

  bool get isLauncherUpdateMandatory =>
      latestLauncher != null &&
      latestLauncher!.isMandatoryFor(currentLauncherVersion);

  bool get hasTranslationUpdate {
    if (latestTranslation == null) return false;
    if (!isInstalled) return true;
    final cur = installedVersion;
    if (cur == null || cur.isEmpty) return true;
    return cur != latestTranslation!.version &&
        compareVersions(latestTranslation!.version, cur) >= 0;
  }

  void _log(String line) {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final ss = now.second.toString().padLeft(2, '0');
    logs.add('[$hh:$mm:$ss] $line');
    if (logs.length > 200) {
      logs.removeRange(0, logs.length - 200);
    }
    notifyListeners();
  }

  void _setProgress(double value, String text) {
    progress = value.clamp(0.0, 1.0);
    statusMessage = text;
    notifyListeners();
  }

  Future<void> initialize() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.isNotEmpty) {
        currentLauncherVersion = info.version;
      }
    } catch (_) {
      currentLauncherVersion = kFallbackLauncherVersion;
    }

    final prefs = await SharedPreferences.getInstance();
    final savedTr = prefs.getString(_prefTranslationManifestUrl);
    final savedLn = prefs.getString(_prefLauncherManifestUrl);
    translationManifestUrl =
        (savedTr != null && savedTr.trim().isNotEmpty) ? savedTr.trim() : kDefaultTranslationManifestUrl;
    launcherManifestUrl =
        (savedLn != null && savedLn.trim().isNotEmpty) ? savedLn.trim() : kDefaultLauncherManifestUrl;

    final savedDir = prefs.getString(_prefGameDir);
    if (_discovery.isValidGameDir(savedDir)) {
      gameDir = savedDir;
      _log('Pasta do jogo carregada das preferências.');
    } else {
      final detected = await _discovery.autoDetectGameDir();
      if (detected != null) {
        gameDir = detected;
        await prefs.setString(_prefGameDir, detected);
        _log('Arknights_EN detectado automaticamente em $detected');
      } else {
        _log('Nenhuma instalação padrão encontrada. Selecione a pasta do jogo.');
      }
    }

    if (hasValidGameDir) {
      await verifyIntegrity(silent: true);
    }
    await checkUpdates();
    if (isLauncherUpdateMandatory) {
      _log('Atualização obrigatória do launcher detectada; iniciando download automático...');
      await updateSelf();
    }
    notifyListeners();
  }

  Future<void> pickGameDirectory() async {
    final selected = await FilePicker.pickDirectory(
      dialogTitle: 'Selecione a pasta do jogo Arknights_EN',
    );
    if (selected == null) return;
    await setGameDirectory(selected.toFilePath());
  }

  Future<void> setGameDirectory(String rawPath) async {
    final normalized = _discovery.normalizeGameDir(rawPath);
    if (normalized == null) {
      errorMessage = 'Pasta inválida. Selecione a pasta que contém Arknights.exe e Arknights_Data.';
      _log('Pasta rejeitada: $rawPath');
      notifyListeners();
      return;
    }
    errorMessage = null;
    gameDir = normalized;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefGameDir, normalized);
    _log('Pasta definida: $normalized');
    await verifyIntegrity(silent: true);
    notifyListeners();
  }

  Future<void> saveManifestUrls({
    required String translationUrl,
    required String launcherUrl,
  }) async {
    translationManifestUrl = translationUrl.trim();
    launcherManifestUrl = launcherUrl.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefTranslationManifestUrl, translationManifestUrl);
    await prefs.setString(_prefLauncherManifestUrl, launcherManifestUrl);
    _log('URLs/caminhos de manifestos atualizados.');
    notifyListeners();
    if (translationManifestUrl.isNotEmpty || launcherManifestUrl.isNotEmpty) {
      await checkUpdates();
    }
  }

  Future<void> checkUpdates() async {
    if (isBusy) return;
    errorMessage = null;
    busyAction = LauncherBusyAction.checking;
    _setProgress(0.2, 'Verificando atualizações...');

    try {
      if (launcherManifestUrl.isNotEmpty) {
        try {
          final lm = await _manifestService.fetchLauncherManifest(launcherManifestUrl);
          latestLauncher = lm;
          _log(
            lm.isUpdateAvailable(currentLauncherVersion)
                ? 'Nova versão do launcher disponível: v${lm.version}'
                : 'Launcher atualizado (v$currentLauncherVersion).',
          );
        } catch (e) {
          _log('Aviso ao checar manifesto do launcher: $e');
        }
      }
      if (translationManifestUrl.isNotEmpty) {
        try {
          final tm = await _manifestService.fetchTranslationManifest(translationManifestUrl);
          latestTranslation = tm;
          _log('Manifesto remoto lido: ${tm.version} (${tm.gameVersion}) — ${tm.shortSummary}');
        } catch (e) {
          _log('Falha no manifesto remoto ($e); tentando manifesto embutido...');
          final bundled = await _manifestService.loadBundledTranslationManifest();
          if (bundled != null) {
            latestTranslation = bundled;
            _log('Manifesto embutido carregado: ${bundled.version} (${bundled.gameVersion}).');
          } else {
            rethrow;
          }
        }
      }
      statusMessage = 'Verificação concluída.';
      progress = 1.0;
    } catch (e) {
      errorMessage = 'Falha ao verificar atualizações: $e';
      _log('ERRO: $errorMessage');
    } finally {
      busyAction = LauncherBusyAction.none;
      notifyListeners();
    }
  }

  Future<void> installFromManifest() async {
    final manifest = latestTranslation;
    if (isBusy || !hasValidGameDir || manifest == null) return;
    if (await _discovery.isGameRunning()) {
      errorMessage = 'Feche o Arknights.exe antes de instalar ou atualizar.';
      _log(errorMessage!);
      notifyListeners();
      return;
    }

    final url = manifest.downloadUrl;
    if (url == null || url.isEmpty) {
      errorMessage = 'O manifesto não contém download_url. Use "Instalar de .zip local".';
      _log(errorMessage!);
      notifyListeners();
      return;
    }

    errorMessage = null;
    busyAction = LauncherBusyAction.installing;
    _setProgress(0.05, 'Preparando download da tradução ${manifest.version}...');

    try {
      final supportDir = await getApplicationSupportDirectory();
      final cacheDir = p.join(supportDir.path, 'cache');
      final zipDest = p.join(cacheDir, manifest.assetName);

      await _downloadService.downloadAndVerify(
        source: url,
        destinationPath: zipDest,
        expectedSha256: manifest.sha256,
        expectedSizeBytes: manifest.sizeBytes,
        onProgress: (pct, text) => _setProgress(pct * 0.5, text),
      );

      String? bepPath;
      if (manifest.bepinexUrl != null && !File(p.join(gameDir!, 'winhttp.dll')).existsSync()) {
        bepPath = p.join(cacheDir, p.basename(manifest.bepinexUrl!));
        await _downloadService.downloadAndVerify(
          source: manifest.bepinexUrl!,
          destinationPath: bepPath,
          expectedSha256: manifest.bepinexSha256 ?? '',
          expectedSizeBytes: manifest.bepinexSizeBytes,
          onProgress: (pct, text) => _setProgress(0.5 + pct * 0.15, 'BepInEx: $text'),
        );
      }

      String? libsPath;
      if (manifest.unityLibsUrl != null &&
          !File(p.join(gameDir!, InstallerService.unityLibsRel)).existsSync()) {
        libsPath = p.join(cacheDir, p.basename(manifest.unityLibsUrl!));
        await _downloadService.downloadAndVerify(
          source: manifest.unityLibsUrl!,
          destinationPath: libsPath,
          expectedSha256: manifest.unityLibsSha256 ?? '',
          expectedSizeBytes: manifest.unityLibsSizeBytes,
          onProgress: (pct, text) => _setProgress(0.65 + pct * 0.10, 'Unity Libs: $text'),
        );
      }

      await _installerService.installFromArchives(
        gameDir: gameDir!,
        translationZipPath: zipDest,
        translationVersion: manifest.version,
        bepinexZipPath: bepPath,
        unityLibsZipPath: libsPath,
        onProgress: (pct, text) => _setProgress(0.75 + pct * 0.25, text),
      );
      _log('Tradução ${manifest.version} instalada com sucesso!');
      await verifyIntegrity(silent: true);
    } catch (e) {
      errorMessage = 'Falha na instalação: $e';
      _log('ERRO: $errorMessage');
    } finally {
      busyAction = LauncherBusyAction.none;
      notifyListeners();
    }
  }

  Future<void> installFromLocalZip() async {
    if (isBusy || !hasValidGameDir) return;
    if (await _discovery.isGameRunning()) {
      errorMessage = 'Feche o Arknights.exe antes de instalar ou atualizar.';
      _log(errorMessage!);
      notifyListeners();
      return;
    }

    final files = await FilePicker.pickFiles(
      dialogTitle: 'Selecione o pacote .zip da tradução (ex.: arknights-ptbr-0.4.1-wave2-v47.zip)',
      type: FileType.custom,
      allowedExtensions: const ['zip'],
    );
    final zipPath = files.isEmpty ? null : files.first.path;
    if (zipPath == null) return;

    errorMessage = null;
    busyAction = LauncherBusyAction.installing;
    final inferredVersion = p
        .basenameWithoutExtension(zipPath)
        .replaceFirst(RegExp(r'^arknights-ptbr-'), '');
    _setProgress(0.1, 'Instalando pacote local $inferredVersion...');

    try {
      final needsRuntime = !File(p.join(gameDir!, 'winhttp.dll')).existsSync();
      String? bepPath;
      String? libsPath;

      if (needsRuntime) {
        final searchDirs = <String>[
          p.dirname(zipPath),
          p.join(p.dirname(zipPath), 'runtime-cache'),
        ];
        for (final dirPath in searchDirs) {
          final dir = Directory(dirPath);
          if (!dir.existsSync()) continue;
          for (final entity in dir.listSync()) {
            if (entity is! File) continue;
            final name = p.basename(entity.path);
            final lower = name.toLowerCase();
            if (bepPath == null &&
                lower.startsWith('bepinex') &&
                lower.endsWith('.zip')) {
              bepPath = entity.path;
            }
            if (libsPath == null && lower == '2021.3.39.zip') {
              libsPath = entity.path;
            }
          }
        }

        if (bepPath == null || libsPath == null) {
          final missing = <String>[
            if (bepPath == null) 'BepInEx*.zip',
            if (libsPath == null) '2021.3.39.zip',
          ].join(' e ');
          throw StateError(
            'Primeira instalação detectada, mas faltam $missing na mesma pasta do pacote selecionado (ou em runtime-cache/).',
          );
        }
        _log('Arquivos base encontrados localmente: ${p.basename(bepPath)} e ${p.basename(libsPath)}.');
      }

      await _installerService.installFromArchives(
        gameDir: gameDir!,
        translationZipPath: zipPath,
        translationVersion: inferredVersion,
        bepinexZipPath: bepPath,
        unityLibsZipPath: libsPath,
        onProgress: _setProgress,
      );
      _log('Pacote local instalado: $inferredVersion');
      await verifyIntegrity(silent: true);
    } catch (e) {
      errorMessage = 'Falha ao instalar .zip local: $e';
      _log('ERRO: $errorMessage');
    } finally {
      busyAction = LauncherBusyAction.none;
      notifyListeners();
    }
  }

  Future<void> verifyIntegrity({bool silent = false}) async {
    if (!hasValidGameDir) return;
    if (!silent) {
      busyAction = LauncherBusyAction.verifying;
      _setProgress(0.5, 'Verificando integridade SHA-256...');
    }
    try {
      final res = await _installerService.verifyInstall(gameDir!);
      verifyResult = res;
      if (!silent) {
        if (res.ok) {
          _log(
            res.installed
                ? 'Integridade OK: ${res.officialFilesChecked} oficiais + ${res.ownedFilesChecked} arquivos do mod intactos.'
                : 'Nenhuma tradução instalada ainda. ${res.officialFilesChecked} arquivos oficiais detectados.',
          );
          statusMessage = 'Integridade verificada.';
        } else {
          errorMessage = 'Problemas encontrados: ${res.issues.join(', ')}';
          _log('ALERTA: $errorMessage');
        }
      }
    } catch (e) {
      errorMessage = 'Erro ao verificar integridade: $e';
      _log('ERRO: $errorMessage');
    } finally {
      if (!silent) {
        busyAction = LauncherBusyAction.none;
        progress = 1.0;
        notifyListeners();
      }
    }
  }

  Future<void> removeTranslation() async {
    if (isBusy || !hasValidGameDir) return;
    if (await _discovery.isGameRunning()) {
      errorMessage = 'Feche o Arknights.exe antes de remover a tradução.';
      _log(errorMessage!);
      notifyListeners();
      return;
    }

    errorMessage = null;
    busyAction = LauncherBusyAction.removing;
    _setProgress(0.4, 'Removendo tradução PT-BR e restaurando pasta...');

    try {
      final res = await _installerService.uninstall(gameDir!);
      _log('Remoção concluída: ${res.removed} arquivo(s) removido(s), oficiais OK: ${res.officialIssues.isEmpty}.');
      if (!res.ok) {
        errorMessage = 'Avisos na remoção: skipped=${res.skippedModified.length}, official=${res.officialIssues.length}';
      }
      await verifyIntegrity(silent: true);
      statusMessage = 'Tradução removida.';
      progress = 1.0;
    } catch (e) {
      errorMessage = 'Falha ao remover: $e';
      _log('ERRO: $errorMessage');
    } finally {
      busyAction = LauncherBusyAction.none;
      notifyListeners();
    }
  }

  Future<void> updateSelf() async {
    final lm = latestLauncher;
    if (isBusy || lm == null || !hasLauncherUpdate) return;
    errorMessage = null;
    busyAction = LauncherBusyAction.updatingLauncher;
    _setProgress(0.1, 'Baixando Launcher v${lm.version}...');

    try {
      final supportDir = await getApplicationSupportDirectory();
      final dest = p.join(supportDir.path, 'updates', lm.assetName);
      final installerFile = await _downloadService.downloadAndVerify(
        source: lm.downloadUrl,
        destinationPath: dest,
        expectedSha256: lm.sha256,
        expectedSizeBytes: lm.sizeBytes,
        onProgress: _setProgress,
      );
      _log('Instalador v${lm.version} verificado. Abrindo atualização...');
      await _launchService.launchInstaller(installerFile.path);
    } catch (e) {
      errorMessage = 'Falha ao atualizar launcher: $e';
      _log('ERRO: $errorMessage');
    } finally {
      busyAction = LauncherBusyAction.none;
      notifyListeners();
    }
  }

  Future<void> launchGame() async {
    if (!hasValidGameDir) return;
    try {
      await _launchService.launchGame(gameDir!);
      _log('Arknights.exe acionado (respeitando UAC do Windows).');
    } catch (e) {
      errorMessage = 'Não foi possível abrir o jogo: $e';
      _log('ERRO: $errorMessage');
      notifyListeners();
    }
  }

  Future<void> exportDiagnostic() async {
    if (isBusy) return;
    busyAction = LauncherBusyAction.exportingDiagnostic;
    _setProgress(0.5, 'Gerando diagnóstico anonimizado...');
    try {
      final file = await _diagnosticService.exportReport(
        launcherVersion: currentLauncherVersion,
        gameDir: gameDir,
        verifyResult: verifyResult,
        sessionLogs: logs,
      );
      _log('Diagnóstico salvo em: ${file.path}');
      statusMessage = 'Diagnóstico exportado.';
    } catch (e) {
      errorMessage = 'Falha ao exportar diagnóstico: $e';
      _log('ERRO: $errorMessage');
    } finally {
      busyAction = LauncherBusyAction.none;
      progress = 1.0;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _manifestService.dispose();
    _downloadService.dispose();
    super.dispose();
  }
}
