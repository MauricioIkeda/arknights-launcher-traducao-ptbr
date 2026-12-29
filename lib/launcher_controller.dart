import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;

import 'core/app_paths.dart';
import 'core/launcher_log.dart';
import 'models/app_update_manifest.dart';
import 'models/loaded_translation_manifest.dart';
import 'models/pre_installation_check.dart';
import 'models/translation_installation.dart';
import 'models/translation_manifest.dart';
import 'services/app_update_service.dart';
import 'services/diagnostic_service.dart';
import 'services/download_service.dart';
import 'services/game_discovery_service.dart';
import 'services/game_launch_service.dart';
import 'services/installation_service.dart';
import 'services/manifest_repository.dart';
import 'services/pre_installation_service.dart';
import 'services/settings_service.dart';
import 'services/translation_verification_service.dart';

enum LauncherStatus {
  starting,
  loadingManifest,
  verifying,
  preparing,
  ready,
  downloading,
  installing,
  updating,
  repairing,
  completed,
  removing,
  error,
}

class LauncherController extends ChangeNotifier {
  LauncherController({
    required this.paths,
    required this.log,
    required this.appUpdates,
    required this.manifests,
    required this.downloads,
    required this.discovery,
    required this.gameLaunch,
    required this.installer,
    required this.preInstallation,
    required this.settings,
    required this.verifier,
    required this.diagnostics,
  });

  final AppPaths paths;
  final LauncherLog log;
  final AppUpdateService appUpdates;
  final ManifestRepository manifests;
  final DownloadService downloads;
  final GameDiscoveryService discovery;
  final GameLaunchService gameLaunch;
  final InstallationService installer;
  final PreInstallationService preInstallation;
  final SettingsService settings;
  final TranslationVerificationService verifier;
  final DiagnosticService diagnostics;

  LauncherStatus status = LauncherStatus.starting;
  String appVersion = '1.0.2';
  Timer? _firstBootTimer;
  String? gameDirectory;
  LoadedTranslationManifest? loadedManifest;
  AppUpdateManifest? availableLauncherUpdate;
  PreInstallationReport? preInstallReport;
  TranslationVerificationResult verification =
      const TranslationVerificationResult(
        status: TranslationInstallationStatus.notInstalled,
      );
  double progress = 0;
  String currentFile = '';
  int verifiedFiles = 0;
  int verificationTotalFiles = 0;
  String? errorMessage;
  String? infoBanner;
  bool _initialized = false;

  TranslationManifest? get manifest => loadedManifest?.manifest;
  ManifestSource? get manifestSource => loadedManifest?.source;

  bool get isBusy =>
      status == LauncherStatus.starting ||
      status == LauncherStatus.loadingManifest ||
      status == LauncherStatus.verifying ||
      status == LauncherStatus.preparing ||
      status == LauncherStatus.downloading ||
      status == LauncherStatus.installing ||
      status == LauncherStatus.updating ||
      status == LauncherStatus.repairing ||
      status == LauncherStatus.removing;

  bool get hasValidGameDir =>
      gameDirectory != null && discovery.isValidGameDir(gameDirectory);

  bool get hasMandatoryLauncherUpdate =>
      availableLauncherUpdate != null && availableLauncherUpdate!.mandatory;

  bool get isInstalled => verification.isInstalled;

  bool get translationIsCurrent =>
      verification.status == TranslationInstallationStatus.installedCurrent;

  bool get translationUpdateAvailable =>
      verification.status == TranslationInstallationStatus.installedOutdated;

  bool get translationNeedsRepair =>
      verification.status == TranslationInstallationStatus.incomplete ||
      verification.status == TranslationInstallationStatus.modified ||
      verification.status ==
          TranslationInstallationStatus.incompatibleGameBuild;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    await _loadInitialState();
  }

  Future<void> _loadInitialState() async {
    status = LauncherStatus.starting;
    errorMessage = null;
    infoBanner = null;
    notifyListeners();

    try {
      final info = await PackageInfo.fromPlatform();
      appVersion = info.version;
    } catch (_) {
      appVersion = '1.0.0';
    }

    try {
      availableLauncherUpdate = await appUpdates.checkForUpdate(appVersion);
      status = LauncherStatus.loadingManifest;
      notifyListeners();

      loadedManifest = await manifests.load();

      final savedDir = await settings.loadGameDirectory();
      final normalizedSaved = discovery.normalizeGameDir(savedDir);
      if (normalizedSaved != null) {
        gameDirectory = normalizedSaved;
      } else {
        final detected = await discovery.autoDetectGameDir();
        if (detected != null) {
          gameDirectory = detected;
          await settings.saveGameDirectory(detected);
        }
      }

      if (gameDirectory != null) {
        await refreshGameState();
      } else {
        status = LauncherStatus.ready;
        notifyListeners();
      }
    } catch (error, stackTrace) {
      await log.error(
        'Erro ao inicializar estado do launcher.',
        error: error,
        stackTrace: stackTrace,
      );
      errorMessage = error.toString();
      status = LauncherStatus.error;
      notifyListeners();
    }
  }

  Future<void> selectGameDirectory(String rawPath) async {
    final normalized = discovery.normalizeGameDir(rawPath);
    if (normalized == null) {
      errorMessage =
          'Pasta inválida. Selecione a pasta que contém Arknights.exe e Arknights_Data.';
      notifyListeners();
      return;
    }
    gameDirectory = normalized;
    errorMessage = null;
    infoBanner = null;
    await settings.saveGameDirectory(normalized);
    await refreshGameState();
  }

  Future<void> refreshAll() async {
    if (isBusy) return;
    status = LauncherStatus.loadingManifest;
    errorMessage = null;
    infoBanner = null;
    notifyListeners();

    try {
      availableLauncherUpdate = await appUpdates.checkForUpdate(appVersion);
      loadedManifest = await manifests.load();
      await refreshGameState();
    } catch (error) {
      errorMessage = error.toString();
      status = LauncherStatus.error;
      notifyListeners();
    }
  }

  Future<void> refreshGameState() async {
    final dir = gameDirectory;
    if (dir == null) {
      status = LauncherStatus.ready;
      notifyListeners();
      return;
    }

    status = LauncherStatus.verifying;
    verification = const TranslationVerificationResult(
      status: TranslationInstallationStatus.checking,
    );
    verifiedFiles = 0;
    verificationTotalFiles = 0;
    currentFile = '';
    notifyListeners();

    verification = await verifier.verify(
      gameDir: dir,
      manifest: manifest,
      onProgress: (checked, total, file) {
        verifiedFiles = checked;
        verificationTotalFiles = total;
        currentFile = file;
        progress = total > 0 ? checked / total : 0;
        notifyListeners();
      },
    );
    preInstallReport = await preInstallation.run(dir);
    status = LauncherStatus.ready;
    progress =
        verification.status == TranslationInstallationStatus.installedCurrent
        ? 1.0
        : 0;
    notifyListeners();
  }

  Future<void> installOrUpdate({bool isRepair = false}) async {
    final dir = gameDirectory;
    final activeManifest = manifest;
    if (dir == null ||
        activeManifest == null ||
        !activeManifest.hasInstallablePackages) {
      errorMessage =
          'Ainda não há pacote oficial de tradução publicado para instalação automática.';
      notifyListeners();
      return;
    }

    errorMessage = null;
    infoBanner = null;
    status = LauncherStatus.preparing;
    progress = 0;
    notifyListeners();

    try {
      final report = await preInstallation.run(dir);
      preInstallReport = report;
      if (!report.canProceed) {
        final failed = report.checks
            .firstWhere((c) => c.status == PreInstallationCheckStatus.failed)
            .detail;
        errorMessage = failed;
        status = LauncherStatus.error;
        notifyListeners();
        return;
      }

      status = LauncherStatus.downloading;
      notifyListeners();

      final bep = activeManifest.bepinexPackage!;
      final libs = activeManifest.unityLibsPackage!;
      final trans = activeManifest.translationPackage!;
      final totalBytes = bep.size + libs.size + trans.size;
      var completedBytes = 0;

      Future<File> fetchPkg(PackageEntry pkg) async {
        currentFile = pkg.fileName;
        notifyListeners();
        final file = await downloads.downloadVerified(
          url: pkg.url,
          fileName: pkg.fileName,
          expectedSize: pkg.size,
          expectedSha256: pkg.sha256,
          onProgress: (received, _) {
            progress = totalBytes > 0
                ? (completedBytes + received) / totalBytes
                : 0;
            notifyListeners();
          },
        );
        completedBytes += pkg.size;
        return file;
      }

      final bepFile = await fetchPkg(bep);
      final libsFile = await fetchPkg(libs);
      final transFile = await fetchPkg(trans);

      status = isRepair
          ? LauncherStatus.repairing
          : isInstalled
          ? LauncherStatus.updating
          : LauncherStatus.installing;
      progress = 0.05;
      notifyListeners();

      await installer.installFromArchives(
        gameDir: dir,
        manifest: activeManifest,
        bepinexZip: bepFile,
        unityLibsZip: libsFile,
        translationZip: transFile,
        onProgress: (step, value) {
          currentFile = step;
          progress = value;
          notifyListeners();
        },
      );

      await diagnostics.recordEvent(
        isRepair ? 'repair_completed' : 'install_completed',
        details: {'translationVersion': activeManifest.translationVersion},
      );

      verification = await verifier.verify(
        gameDir: dir,
        manifest: activeManifest,
      );
      status = LauncherStatus.completed;
      progress = 1.0;
      infoBanner =
          'Tradução ${activeManifest.translationVersion} instalada e verificada por SHA-256.';
      notifyListeners();
    } catch (error, stackTrace) {
      await log.error(
        'Falha ao instalar/atualizar tradução.',
        error: error,
        stackTrace: stackTrace,
      );
      await diagnostics.recordEvent(
        'install_failed',
        details: {'error': error.toString()},
      );
      errorMessage = InstallationService.describeUserFriendlyError(error);
      status = LauncherStatus.error;
      notifyListeners();
    }
  }

  Future<void> uninstallTranslation() async {
    final dir = gameDirectory;
    if (dir == null || isBusy) return;

    _firstBootTimer?.cancel();
    _firstBootTimer = null;
    errorMessage = null;
    infoBanner = null;
    status = LauncherStatus.removing;
    progress = 0.1;
    notifyListeners();

    final running = await discovery.isGameRunning();
    if (running) {
      errorMessage =
          'O Arknights ainda está em execução (pode estar aberto em segundo plano no Gerenciador de Tarefas preparando a 1ª inicialização). Encerre o processo Arknights.exe no Gerenciador de Tarefas e tente novamente.';
      status = LauncherStatus.error;
      progress = 0;
      notifyListeners();
      return;
    }

    progress = 0.3;
    notifyListeners();

    try {
      final result = await installer.uninstall(dir);
      await diagnostics.recordEvent(
        'uninstall_completed',
        details: {
          'removed': result.removedFiles,
          'restored': result.restoredOriginals,
          'preserved': result.preservedModifiedFiles.length,
        },
      );
      await refreshGameState();
      if (result.isComplete) {
        infoBanner =
            'Tradução removida com segurança (${result.removedFiles} removidos, ${result.restoredOriginals} restaurados).';
      } else {
        infoBanner =
            'Remoção parcial: ${result.preservedModifiedFiles.length} arquivo(s) modificado(s) externamente foram preservados.';
      }
      notifyListeners();
    } catch (error, stackTrace) {
      await log.error(
        'Falha ao remover tradução.',
        error: error,
        stackTrace: stackTrace,
      );
      errorMessage = InstallationService.describeUserFriendlyError(error);
      status = LauncherStatus.error;
      notifyListeners();
    }
  }

  bool _hasInteropCache(String gameDir) => File(
    p.join(gameDir, 'BepInEx', 'interop', 'Assembly-CSharp.dll'),
  ).existsSync();

  void _startFirstBootMonitor(String gameDir) {
    _firstBootTimer?.cancel();
    var ticks = 0;
    final logFile = File(p.join(gameDir, 'BepInEx', 'LogOutput.log'));

    _firstBootTimer = Timer.periodic(const Duration(seconds: 4), (timer) async {
      ticks++;
      if (ticks > 60 || gameDirectory != gameDir) {
        timer.cancel();
        _firstBootTimer = null;
        return;
      }

      var content = '';
      try {
        if (await logFile.exists()) {
          content = await logFile.readAsString();
        }
      } catch (_) {
        // Arquivo pode estar sendo escrito pelo BepInEx no instante da leitura.
      }

      if (content.contains('Chainloader startup complete')) {
        infoBanner =
            'Tradução carregada com sucesso! Abrindo a janela do Arknights...';
        notifyListeners();
        timer.cancel();
        _firstBootTimer = null;
        return;
      }

      String? nextBanner;
      if (content.contains('Generating interop assemblies')) {
        nextBanner =
            '1ª abertura (3/3): gerando cache IL2CPP em segundo plano (leva ~1–2 min sem janela; aguarde)...';
      } else if (content.contains('Running Cpp2IL')) {
        nextBanner =
            '1ª abertura (2/3): analisando metadados do jogo (Cpp2IL)...';
      } else if (content.contains('Extracting unity base libraries')) {
        nextBanner =
            '1ª abertura (1/3): extraindo bibliotecas Unity em segundo plano...';
      }

      if (nextBanner != null && nextBanner != infoBanner) {
        infoBanner = nextBanner;
        notifyListeners();
      }

      if (ticks >= 5 && !(await discovery.isGameRunning())) {
        infoBanner =
            'O processo do Arknights foi encerrado antes de concluir a 1ª preparação. Tente abrir novamente ou exporte o diagnóstico.';
        notifyListeners();
        timer.cancel();
        _firstBootTimer = null;
      }
    });
  }

  Future<void> launchGame() async {
    final dir = gameDirectory;
    if (dir == null) return;
    _firstBootTimer?.cancel();
    _firstBootTimer = null;
    errorMessage = null;

    final running = await discovery.isGameRunning();
    final interopReady = _hasInteropCache(dir);
    if (running) {
      infoBanner = interopReady
          ? 'Arknights já está em execução.'
          : 'Arknights já está em segundo plano preparando a 1ª inicialização da tradução (cache IL2CPP). Aguarde cerca de 2 a 3 minutos até a janela abrir — não feche o processo.';
      notifyListeners();
      return;
    }

    try {
      await gameLaunch.launchGame(dir);
      await diagnostics.recordEvent(
        'game_launched',
        details: {'coldFirstBoot': !interopReady},
      );
      if (!interopReady) {
        infoBanner =
            'Primeira abertura com a tradução: gerando cache IL2CPP em segundo plano (~2 a 3 min sem janela; usa bastante RAM). Aguarde — isso só acontece na 1ª vez; nas próximas abrirá rápido!';
        notifyListeners();
        _startFirstBootMonitor(dir);
      }
    } catch (error) {
      errorMessage = 'Não foi possível iniciar o jogo: $error';
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _firstBootTimer?.cancel();
    _firstBootTimer = null;
    super.dispose();
  }

  Future<void> installLauncherUpdate() async {
    final update = availableLauncherUpdate;
    if (update == null || isBusy) return;

    errorMessage = null;
    status = LauncherStatus.downloading;
    currentFile = 'Atualização do launcher v${update.version}';
    progress = 0;
    notifyListeners();

    try {
      final installerFile = await appUpdates.downloadUpdate(
        update,
        downloads: downloads,
        onProgress: (received, total) {
          progress = total > 0 ? received / total : 0;
          notifyListeners();
        },
      );
      await diagnostics.recordEvent(
        'launcher_update_launched',
        details: {'targetVersion': update.version},
      );
      await gameLaunch.launchInstaller(installerFile.path);
      exit(0);
    } catch (error, stackTrace) {
      await log.error(
        'Falha ao baixar/aplicar atualização do launcher.',
        error: error,
        stackTrace: stackTrace,
      );
      errorMessage = 'Falha ao atualizar o launcher: $error';
      status = LauncherStatus.error;
      notifyListeners();
    }
  }

  Future<File> exportDiagnostic(File destination) {
    return diagnostics.exportBundle(
      destination: destination,
      appVersion: appVersion,
      gameDirectory: gameDirectory,
      manifestSource: loadedManifest?.sourceLabel,
      manifest: manifest,
      verification: verification,
    );
  }
}
