import 'dart:io';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core/app_paths.dart';
import 'core/bootstrap_diagnostics.dart';
import 'core/launcher_log.dart';
import 'core/trusted_http_client.dart';
import 'launcher_controller.dart';
import 'models/loaded_translation_manifest.dart';
import 'models/pre_installation_check.dart';
import 'models/translation_installation.dart';
import 'services/app_update_service.dart';
import 'services/diagnostic_service.dart';
import 'services/download_service.dart';
import 'services/file_integrity_service.dart';
import 'services/game_discovery_service.dart';
import 'services/game_launch_service.dart';
import 'services/installation_service.dart';
import 'services/manifest_repository.dart';
import 'services/pre_installation_service.dart';
import 'services/receipt_repository.dart';
import 'services/safe_path_service.dart';
import 'services/settings_service.dart';
import 'services/translation_verification_service.dart';

const _cyan = Color(0xFF38BDF8);
const _amber = Color(0xFFF5C542);
const _coral = Color(0xFFFF5C77);
const _green = Color(0xFF4ADE80);
const _ink = Color(0xFF071019);
const _surface = Color(0xFF0E1A26);
const _muted = Color(0xFFA6B8C9);

const _supportUrl =
    'https://github.com/MauricioIkeda/arknights-launcher-traducao-ptbr/issues/new/choose';
const _releasesUrl =
    'https://github.com/MauricioIkeda/arknights-ptbr-releases/releases/latest';
const _authorGitHubUrl = 'https://github.com/MauricioIkeda';

void main(List<String> arguments) {
  BootstrapDiagnostics.recordSync(
    'process_started',
    details: {
      'arguments': arguments,
      'operatingSystem': Platform.operatingSystem,
      'operatingSystemVersion': Platform.operatingSystemVersion,
    },
  );
  try {
    WidgetsFlutterBinding.ensureInitialized();
  } catch (error, stackTrace) {
    BootstrapDiagnostics.recordSync(
      'bootstrap_failed',
      details: {
        'stage': 'flutter_binding_initialize',
        'error': error.toString(),
        'stackTrace': stackTrace.toString().split('\n').take(40).join('\n'),
      },
    );
    rethrow;
  }

  final previousFlutterError = FlutterError.onError;
  FlutterError.onError = (details) {
    BootstrapDiagnostics.recordSync(
      'flutter_uncaught_error',
      details: {
        'exception': details.exceptionAsString(),
        'library': details.library,
        'stackTrace': details.stack?.toString().split('\n').take(40).join('\n'),
      },
    );
    if (previousFlutterError != null) {
      previousFlutterError(details);
    } else {
      FlutterError.presentError(details);
    }
  };

  final dispatcher = PlatformDispatcher.instance;
  final previousPlatformError = dispatcher.onError;
  dispatcher.onError = (error, stackTrace) {
    BootstrapDiagnostics.recordSync(
      'platform_uncaught_error',
      details: {
        'error': error.toString(),
        'stackTrace': stackTrace.toString().split('\n').take(40).join('\n'),
      },
    );
    return previousPlatformError?.call(error, stackTrace) ?? false;
  };

  runApp(const LauncherBootstrap());
  BootstrapDiagnostics.recordSync('ui_attached');
}

Future<LauncherController> _initializeLauncher() async {
  await BootstrapDiagnostics.record(
    'bootstrap_stage',
    details: {'stage': 'trusted_http_initialize'},
  );
  await TrustedHttpClientFactory.initialize().timeout(
    const Duration(seconds: 15),
  );
  await BootstrapDiagnostics.record(
    'bootstrap_stage',
    details: {'stage': 'app_paths_create'},
  );
  final paths = await AppPaths.create().timeout(const Duration(seconds: 15));
  final log = LauncherLog(paths.logFile);
  const integrity = FileIntegrityService();
  const safePaths = SafePathService();
  final receipts = ReceiptRepository(paths, log);
  final discovery = GameDiscoveryService();
  final installer = InstallationService(
    paths: paths,
    log: log,
    integrity: integrity,
    safePaths: safePaths,
    receipts: receipts,
  );
  final verifier = TranslationVerificationService(
    integrity: integrity,
    receipts: receipts,
    safePaths: safePaths,
    log: log,
  );
  final controller = LauncherController(
    paths: paths,
    log: log,
    appUpdates: AppUpdateService(paths, log),
    manifests: ManifestRepository(paths, log),
    downloads: DownloadService(paths, log),
    discovery: discovery,
    gameLaunch: GameLaunchService(),
    installer: installer,
    preInstallation: PreInstallationService(
      discovery: discovery,
      receipts: receipts,
    ),
    settings: SettingsService(log: log),
    verifier: verifier,
    diagnostics: DiagnosticService(
      paths: paths,
      log: log,
      discovery: discovery,
      receipts: receipts,
    ),
  );
  await BootstrapDiagnostics.record(
    'bootstrap_completed',
    details: {'controllerCreated': true},
  );
  return controller;
}

class LauncherBootstrap extends StatefulWidget {
  const LauncherBootstrap({super.key, this.initializer});

  final Future<LauncherController> Function()? initializer;

  @override
  State<LauncherBootstrap> createState() => _LauncherBootstrapState();
}

class _LauncherBootstrapState extends State<LauncherBootstrap> {
  late Future<LauncherController> _initialization;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _initialization = (widget.initializer ?? _initializeLauncher)();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<LauncherController>(
      future: _initialization,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return ArknightsLauncherApp(controller: snapshot.data!);
        }
        return MaterialApp(
          title: 'Arknights Launcher Tradução PT-BR',
          debugShowCheckedModeBanner: false,
          theme: _launcherTheme(),
          home: _StartupPage(
            error: snapshot.hasError ? snapshot.error : null,
            onRetry: () => setState(_start),
          ),
        );
      },
    );
  }
}

class _StartupPage extends StatelessWidget {
  const _StartupPage({required this.error, required this.onRetry});

  final Object? error;
  final VoidCallback onRetry;

  Future<void> _saveBootstrapDiagnostic(BuildContext context) async {
    try {
      final path = await FilePicker.saveFile(
        dialogTitle: 'Salvar diagnóstico de inicialização',
        fileName: 'arknights-bootstrap-diagnostico.json',
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (path == null) return;
      await BootstrapDiagnostics.exportStandalone(File(path));
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Diagnóstico salvo em $path')));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Erro ao salvar diagnóstico: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final failed = error != null;
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [_ink, Color(0xFF102030)],
          ),
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    failed ? Icons.warning_amber_rounded : Icons.shield_rounded,
                    size: 56,
                    color: failed ? _amber : _cyan,
                  ),
                  const SizedBox(height: 20),
                  Text(
                    failed
                        ? 'Não foi possível iniciar o launcher'
                        : 'Iniciando o launcher…',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    failed
                        ? 'A preparação inicial falhou. Você pode tentar novamente ou salvar o diagnóstico para abrir um relato.'
                        : 'Preparando certificados de segurança e dados locais.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: _muted, height: 1.5),
                  ),
                  if (failed) ...[
                    const SizedBox(height: 12),
                    SelectableText(
                      error.toString(),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFFFA7B5),
                        fontFamily: 'Consolas',
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      alignment: WrapAlignment.center,
                      children: [
                        FilledButton.icon(
                          onPressed: onRetry,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Tentar novamente'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _saveBootstrapDiagnostic(context),
                          icon: const Icon(Icons.save_alt_rounded),
                          label: const Text('Salvar diagnóstico'),
                        ),
                      ],
                    ),
                  ] else ...[
                    const SizedBox(height: 24),
                    const CircularProgressIndicator(strokeWidth: 3),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ArknightsLauncherApp extends StatelessWidget {
  const ArknightsLauncherApp({super.key, required this.controller});

  final LauncherController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Arknights Launcher Tradução PT-BR',
      debugShowCheckedModeBanner: false,
      theme: _launcherTheme(),
      home: LauncherPage(controller: controller),
    );
  }
}

ThemeData _launcherTheme() {
  return ThemeData(
    brightness: Brightness.dark,
    fontFamily: 'Segoe UI',
    colorScheme: const ColorScheme.dark(
      primary: _cyan,
      secondary: _amber,
      surface: _surface,
      error: _coral,
    ),
    scaffoldBackgroundColor: _ink,
    splashFactory: InkSparkle.splashFactory,
    tooltipTheme: const TooltipThemeData(
      decoration: BoxDecoration(
        color: Color(0xEE0E1A26),
        borderRadius: BorderRadius.all(Radius.circular(8)),
      ),
      textStyle: TextStyle(color: Colors.white, fontSize: 12),
    ),
  );
}

class LauncherPage extends StatefulWidget {
  const LauncherPage({super.key, required this.controller});

  final LauncherController controller;

  @override
  State<LauncherPage> createState() => _LauncherPageState();
}

class _LauncherPageState extends State<LauncherPage> {
  @override
  void initState() {
    super.initState();
    widget.controller.initialize();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        return Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              const _HeroBackground(),
              SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final compact = constraints.maxWidth < 960;
                    return Padding(
                      padding: EdgeInsets.fromLTRB(
                        compact ? 20 : 32,
                        18,
                        compact ? 20 : 32,
                        14,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _TopBar(controller: ctrl),
                          const SizedBox(height: 16),
                          Expanded(
                            child: compact
                                ? Align(
                                    alignment: Alignment.bottomCenter,
                                    child: SingleChildScrollView(
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 640,
                                        ),
                                        child: _MainPanel(controller: ctrl),
                                      ),
                                    ),
                                  )
                                : Row(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      const Expanded(
                                        child: Align(
                                          alignment: Alignment.bottomLeft,
                                          child: _HeroCopy(),
                                        ),
                                      ),
                                      const SizedBox(width: 32),
                                      SizedBox(
                                        width: 500,
                                        child: SingleChildScrollView(
                                          child: _MainPanel(controller: ctrl),
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                          const SizedBox(height: 10),
                          _Footer(controller: ctrl),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _HeroBackground extends StatelessWidget {
  const _HeroBackground();

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          'assets/images/launcher_hero.png',
          fit: BoxFit.cover,
          alignment: Alignment.centerLeft,
          filterQuality: FilterQuality.high,
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              stops: [0, 0.35, 0.65, 1],
              colors: [
                Color(0x38071019),
                Color(0x18071019),
                Color(0x5A071019),
                Color(0xC8071019),
              ],
            ),
          ),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0, 0.55, 1],
              colors: [
                Color(0x70071019),
                Colors.transparent,
                Color(0xDC071019),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.controller});

  final LauncherController controller;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 50,
          height: 50,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _cyan.withValues(alpha: 0.55)),
            boxShadow: const [
              BoxShadow(color: Color(0x66000000), blurRadius: 12),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: Image.asset(
              'assets/images/app_icon.png',
              fit: BoxFit.cover,
              filterQuality: FilterQuality.high,
            ),
          ),
        ),
        const SizedBox(width: 12),
        const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'ARKNIGHTS LAUNCHER',
              style: TextStyle(
                fontSize: 19,
                height: 1.0,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.9,
              ),
            ),
            SizedBox(height: 5),
            Text(
              'TRADUÇÃO PT-BR  •  PROJETO COMUNITÁRIO',
              style: TextStyle(
                color: _amber,
                fontSize: 8.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.25,
              ),
            ),
          ],
        ),
        const Spacer(),
        _LiveStatusPill(controller: controller),
        const SizedBox(width: 10),
        _TopAction(
          label: 'SUPORTE',
          icon: Icons.support_agent_rounded,
          onPressed: controller.isBusy
              ? null
              : () => _openUrl(context, _supportUrl),
        ),
        const SizedBox(width: 8),
        _TopAction(
          label: 'CONFIGURAÇÕES',
          icon: Icons.tune_rounded,
          onPressed: controller.isBusy
              ? null
              : () => showDialog<void>(
                  context: context,
                  builder: (_) => _SettingsDialog(controller: controller),
                ),
        ),
      ],
    );
  }
}

class _LiveStatusPill extends StatelessWidget {
  const _LiveStatusPill({required this.controller});

  final LauncherController controller;

  @override
  Widget build(BuildContext context) {
    final online = controller.manifestSource == ManifestSource.remote;
    final label = controller.manifest == null
        ? 'CONECTANDO'
        : online
        ? 'SERVIÇO ONLINE'
        : 'MODO OFFLINE';
    final color = online ? _green : _amber;
    return _GlassSurface(
      radius: 99,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              boxShadow: [
                BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 8),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFFD8E4F0),
              fontSize: 9,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroCopy extends StatelessWidget {
  const _HeroCopy();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 30, height: 3, color: _amber),
              const SizedBox(width: 10),
              const Text(
                'TRADUÇÃO COMUNITÁRIA  //  PT-BR',
                style: TextStyle(
                  color: Color(0xFFFFEBA1),
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'ARKNIGHTS EM\nPORTUGUÊS.',
            style: TextStyle(
              fontSize: 40,
              height: 0.96,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.8,
              shadows: [
                Shadow(
                  color: Color(0xCC020712),
                  blurRadius: 18,
                  offset: Offset(0, 3),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Instalação segura com verificação SHA-256,\n'
            'rollback automático e atualizações contínuas.',
            style: TextStyle(
              color: Color(0xFFE7EFF7),
              fontSize: 13,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _MainPanel extends StatelessWidget {
  const _MainPanel({required this.controller});

  final LauncherController controller;

  Future<void> _pickGameDir(BuildContext context) async {
    final selected = await FilePicker.getDirectoryPath(
      dialogTitle: 'Selecione a pasta de instalação do Arknights_EN',
    );
    if (selected != null) {
      await controller.selectGameDirectory(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final manifest = controller.manifest;
    final hasUpdate = controller.hasMandatoryLauncherUpdate;
    final canInstallPackages =
        manifest != null && manifest.hasInstallablePackages;
    final status = controller.verification.status;

    String primaryLabel;
    IconData primaryIcon;
    VoidCallback? primaryAction;

    if (hasUpdate) {
      primaryLabel =
          'ATUALIZAR LAUNCHER  •  v${controller.availableLauncherUpdate!.version}';
      primaryIcon = Icons.system_update_alt_rounded;
      primaryAction = controller.isBusy
          ? null
          : controller.installLauncherUpdate;
    } else if (!controller.hasValidGameDir) {
      primaryLabel = 'SELECIONAR PASTA DO JOGO';
      primaryIcon = Icons.folder_open_rounded;
      primaryAction = controller.isBusy ? null : () => _pickGameDir(context);
    } else if (!canInstallPackages) {
      primaryLabel = 'AGUARDANDO RELEASE OFICIAL';
      primaryIcon = Icons.hourglass_top_rounded;
      primaryAction = null;
    } else if (controller.translationNeedsRepair) {
      primaryLabel = 'REPARAR TRADUÇÃO';
      primaryIcon = Icons.build_circle_outlined;
      primaryAction = controller.isBusy
          ? null
          : () => controller.installOrUpdate(isRepair: true);
    } else if (controller.translationUpdateAvailable) {
      primaryLabel = 'ATUALIZAR TRADUÇÃO';
      primaryIcon = Icons.update_rounded;
      primaryAction = controller.isBusy
          ? null
          : () => controller.installOrUpdate();
    } else if (controller.translationIsCurrent) {
      if (controller.status == LauncherStatus.preparingFirstLaunch) {
        primaryLabel = 'PREPARANDO 1ª ABERTURA...';
        primaryIcon = Icons.hourglass_top_rounded;
        primaryAction = null;
      } else if (controller.isFirstLaunchPending) {
        primaryLabel = 'PREPARAR E JOGAR (1ª VEZ)';
        primaryIcon = Icons.play_arrow_rounded;
        primaryAction = controller.isBusy ? null : controller.launchGame;
      } else {
        primaryLabel = 'JOGAR AGORA  •  ARKNIGHTS';
        primaryIcon = Icons.play_arrow_rounded;
        primaryAction = controller.isBusy ? null : controller.launchGame;
      }
    } else {
      primaryLabel = 'INSTALAR TRADUÇÃO';
      primaryIcon = Icons.download_rounded;
      primaryAction = controller.isBusy
          ? null
          : () => controller.installOrUpdate();
    }

    return _GlassSurface(
      radius: 20,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PAINEL DA TRADUÇÃO',
                      style: TextStyle(
                        color: _cyan,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.4,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'Estado da instalação',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              if (controller.loadedManifest != null)
                _BadgeTag(
                  label: controller.loadedManifest!.sourceLabel.toUpperCase(),
                  color: controller.manifestSource == ManifestSource.remote
                      ? _green
                      : _amber,
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (hasUpdate) ...[
            _BannerBox(
              color: _amber,
              icon: Icons.system_update_rounded,
              title:
                  'Atualização obrigatória do launcher: v${controller.availableLauncherUpdate!.version}',
              body: controller.availableLauncherUpdate!.releaseNotes,
            ),
            const SizedBox(height: 12),
          ],
          _InfoTile(
            icon: Icons.folder_outlined,
            label: 'PASTA DO JOGO',
            value: controller.gameDirectory ?? 'Nenhuma pasta selecionada',
            trailing: TextButton(
              onPressed: controller.isBusy ? null : () => _pickGameDir(context),
              child: const Text('ALTERAR'),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _MetricCard(
                  label: 'INSTALADA',
                  value:
                      controller.verification.receiptVersion ?? 'Não instalada',
                  accent: controller.translationIsCurrent ? _green : _muted,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MetricCard(
                  label: 'DISPONÍVEL',
                  value: canInstallPackages
                      ? manifest.translationVersion
                      : 'Em publicação',
                  accent: canInstallPackages ? _cyan : _amber,
                ),
              ),
            ],
          ),
          if (canInstallPackages && manifest.releaseNotes.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0x55122333),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              ),
              child: Text(
                manifest.releaseNotes,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFFD2DFEC),
                  fontSize: 10.5,
                  height: 1.35,
                ),
              ),
            ),
          ],
          if (controller.preInstallReport != null) ...[
            const SizedBox(height: 10),
            _PreInstallSummary(report: controller.preInstallReport!),
          ],
          const SizedBox(height: 12),
          _ProgressArea(controller: controller),
          if (controller.status == LauncherStatus.preparingFirstLaunch) ...[
            const SizedBox(height: 10),
            const _BannerBox(
              color: _amber,
              icon: Icons.hourglass_top_rounded,
              title: 'Preparando 1ª abertura — não feche o jogo',
              body:
                  'O Arknights está gerando o cache IL2CPP em segundo plano sem janela (leva ~2 a 3 min e pode usar bastante RAM). Isso acontece apenas nesta 1ª vez; a janela abrirá sozinha quando chegar a 100%.',
            ),
          ] else if (controller.errorMessage != null) ...[
            const SizedBox(height: 10),
            _BannerBox(
              color: _coral,
              icon: Icons.error_outline_rounded,
              title: 'Atenção',
              body: controller.errorMessage!,
            ),
          ] else if (controller.isFirstLaunchPending) ...[
            const SizedBox(height: 10),
            const _BannerBox(
              color: _amber,
              icon: Icons.info_outline_rounded,
              title: 'Aviso de 1ª abertura (preparação única)',
              body:
                  'Na 1ª vez em que abrir o jogo com a tradução, ele ficará sem janela por cerca de 2 a 3 minutos gerando o cache IL2CPP (evite abrir outro jogo pesado junto). Acompanhe a barra de progresso ao vivo aqui — a partir da 2ª vez abrirá rápido!',
            ),
          ] else if (controller.infoBanner != null) ...[
            const SizedBox(height: 10),
            _BannerBox(
              color: _green,
              icon: Icons.verified_rounded,
              title: 'Concluído',
              body: controller.infoBanner!,
            ),
          ] else if (status ==
                  TranslationInstallationStatus.incompatibleGameBuild ||
              status == TranslationInstallationStatus.incomplete ||
              status == TranslationInstallationStatus.modified) ...[
            const SizedBox(height: 10),
            _BannerBox(
              color: _amber,
              icon: Icons.warning_amber_rounded,
              title: 'Ação recomendada',
              body: controller.verification.message,
            ),
          ],
          const SizedBox(height: 14),
          FilledButton(
            onPressed: primaryAction,
            style: FilledButton.styleFrom(
              backgroundColor: _amber,
              foregroundColor: const Color(0xFF0A1118),
              disabledBackgroundColor: const Color(0xFF283645),
              disabledForegroundColor: const Color(0xFF8395A7),
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  primaryLabel,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.9,
                  ),
                ),
                const SizedBox(width: 8),
                Icon(primaryIcon, size: 19),
              ],
            ),
          ),
          if (controller.isInstalled && !hasUpdate) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: controller.isBusy
                  ? null
                  : controller.uninstallTranslation,
              icon: const Icon(Icons.restore_rounded, size: 16),
              label: const Text(
                'REMOVER TRADUÇÃO E RESTAURAR ORIGINAL',
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                ),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFFFC1CB),
                side: const BorderSide(color: Color(0x77FF5C77)),
                minimumSize: const Size.fromHeight(40),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.icon,
    required this.label,
    required this.value,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 8, 8, 8),
      decoration: BoxDecoration(
        color: const Color(0x66122333),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Row(
        children: [
          Icon(icon, color: _cyan, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 8,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0x66122333),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: _muted,
              fontSize: 8,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: accent,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _PreInstallSummary extends StatelessWidget {
  const _PreInstallSummary({required this.report});

  final PreInstallationReport report;

  @override
  Widget build(BuildContext context) {
    final color = !report.canProceed
        ? _coral
        : report.warningCount > 0
        ? _amber
        : _green;
    return ExpansionTile(
      dense: true,
      tilePadding: const EdgeInsets.symmetric(horizontal: 11),
      childrenPadding: const EdgeInsets.fromLTRB(11, 0, 11, 9),
      collapsedShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: color.withValues(alpha: 0.35)),
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: color.withValues(alpha: 0.35)),
      ),
      backgroundColor: color.withValues(alpha: 0.06),
      collapsedBackgroundColor: color.withValues(alpha: 0.06),
      leading: Icon(
        !report.canProceed
            ? Icons.block_rounded
            : report.warningCount > 0
            ? Icons.warning_amber_rounded
            : Icons.verified_user_outlined,
        color: color,
        size: 17,
      ),
      title: Text(
        report.canProceed
            ? 'PRÉ-INSTALAÇÃO APROVADA'
            : 'PRÉ-INSTALAÇÃO BLOQUEADA',
        style: TextStyle(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.6,
        ),
      ),
      subtitle: Text(
        '${report.passedCount} OK'
        '${report.warningCount > 0 ? ' • ${report.warningCount} aviso(s)' : ''}'
        '${report.failedCount > 0 ? ' • ${report.failedCount} erro(s)' : ''}',
        style: const TextStyle(color: _muted, fontSize: 8.5),
      ),
      children: [
        for (final check in report.checks)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  switch (check.status) {
                    PreInstallationCheckStatus.passed =>
                      Icons.check_circle_outline_rounded,
                    PreInstallationCheckStatus.warning =>
                      Icons.warning_amber_rounded,
                    PreInstallationCheckStatus.failed => Icons.cancel_outlined,
                  },
                  size: 13,
                  color: switch (check.status) {
                    PreInstallationCheckStatus.passed => _green,
                    PreInstallationCheckStatus.warning => _amber,
                    PreInstallationCheckStatus.failed => _coral,
                  },
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    '${check.label}: ${check.detail}',
                    style: const TextStyle(
                      color: Color(0xFFD5E1EC),
                      fontSize: 9.5,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ProgressArea extends StatelessWidget {
  const _ProgressArea({required this.controller});

  final LauncherController controller;

  @override
  Widget build(BuildContext context) {
    final pct = (controller.progress.clamp(0.0, 1.0) * 100).toStringAsFixed(0);
    final label = switch (controller.status) {
      LauncherStatus.starting => 'Inicializando...',
      LauncherStatus.loadingManifest => 'Consultando manifesto oficial...',
      LauncherStatus.verifying =>
        controller.currentFile.isEmpty
            ? 'Verificando arquivos...'
            : 'Verificando ${controller.currentFile}',
      LauncherStatus.preparing => 'Executando verificações de segurança...',
      LauncherStatus.downloading => 'Baixando ${controller.currentFile}',
      LauncherStatus.installing =>
        controller.currentFile.isEmpty
            ? 'Instalando tradução...'
            : controller.currentFile,
      LauncherStatus.updating =>
        controller.currentFile.isEmpty
            ? 'Atualizando tradução...'
            : controller.currentFile,
      LauncherStatus.repairing => 'Reparando arquivos...',
      LauncherStatus.completed => 'Tradução verificada e pronta',
      LauncherStatus.removing => 'Restaurando arquivos originais...',
      LauncherStatus.preparingFirstLaunch =>
        controller.firstLaunchStage.isEmpty
            ? 'Preparando 1ª abertura...'
            : controller.firstLaunchStage,
      LauncherStatus.error => 'Operação interrompida',
      LauncherStatus.ready =>
        controller.translationIsCurrent
            ? 'Arquivos verificados por SHA-256'
            : 'Pronto para operar',
    };
    final elapsedMins = (controller.firstLaunchElapsedSeconds ~/ 60)
        .toString()
        .padLeft(2, '0');
    final elapsedSecs = (controller.firstLaunchElapsedSeconds % 60)
        .toString()
        .padLeft(2, '0');
    final right = switch (controller.status) {
      LauncherStatus.verifying =>
        '${controller.verifiedFiles}/${controller.verificationTotalFiles}',
      LauncherStatus.preparingFirstLaunch =>
        '$pct% · $elapsedMins:$elapsedSecs',
      LauncherStatus.completed => '100%',
      LauncherStatus.error => 'ERRO',
      LauncherStatus.ready => controller.translationIsCurrent ? 'OK' : 'PRONTO',
      _ => '$pct%',
    };
    final accent = switch (controller.status) {
      LauncherStatus.error => _coral,
      LauncherStatus.completed => _green,
      LauncherStatus.preparingFirstLaunch => _amber,
      _ => _cyan,
    };

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFFD5E1EC),
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              right,
              style: TextStyle(
                color: accent,
                fontSize: 9.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value:
                (controller.status == LauncherStatus.starting ||
                    controller.status == LauncherStatus.loadingManifest ||
                    controller.status == LauncherStatus.preparing)
                ? null
                : controller.progress.clamp(0.0, 1.0),
            minHeight: 4,
            backgroundColor: const Color(0x66304457),
            valueColor: AlwaysStoppedAnimation(accent),
          ),
        ),
      ],
    );
  }
}

class _BannerBox extends StatelessWidget {
  const _BannerBox({
    required this.color,
    required this.icon,
    required this.title,
    required this.body,
  });

  final Color color;
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: color,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (body.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  SelectableText(
                    body,
                    style: const TextStyle(
                      color: Color(0xFFE5EDF5),
                      fontSize: 9.5,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.controller});

  final LauncherController controller;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(Icons.warning_amber_rounded, color: _amber, size: 13),
        const SizedBox(width: 6),
        const Expanded(
          child: Text(
            'ARKNIGHTS LAUNCHER TRADUÇÃO PT-BR  •  COMUNITÁRIO E NÃO OFICIAL',
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Color(0xFFD5E1EC),
              fontSize: 8.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
            ),
          ),
        ),
        TextButton.icon(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => const _CreditsDialog(),
          ),
          icon: const Icon(Icons.favorite_outline_rounded, size: 13),
          label: const Text('CRÉDITOS'),
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFFFFE58A),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle: const TextStyle(
              fontSize: 8.5,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.9,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          'LAUNCHER v${controller.appVersion}',
          style: const TextStyle(
            color: Color(0xFFB7C6D3),
            fontSize: 8.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
          ),
        ),
      ],
    );
  }
}

class _SettingsDialog extends StatelessWidget {
  const _SettingsDialog({required this.controller});

  final LauncherController controller;

  Future<void> _exportDiagnostic(BuildContext context) async {
    try {
      final path = await FilePicker.saveFile(
        dialogTitle: 'Salvar diagnóstico completo',
        fileName: 'arknights-diagnostico.json',
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (path == null) return;
      await controller.exportDiagnostic(File(path));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Diagnóstico salvo em $path'),
          action: SnackBarAction(
            label: 'ABRIR SUPORTE',
            onPressed: () => _openUrl(context, _supportUrl),
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Falha ao exportar diagnóstico: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: _GlassSurface(
          radius: 20,
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Configurações e Diagnóstico',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                    tooltip: 'Fechar',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _DialogActionTile(
                icon: Icons.refresh_rounded,
                title: 'Verificar atualizações agora',
                subtitle:
                    'Consulta os manifestos oficiais da tradução e do launcher.',
                onTap: () {
                  Navigator.of(context).pop();
                  controller.refreshAll();
                },
              ),
              const SizedBox(height: 8),
              _DialogActionTile(
                icon: Icons.build_circle_outlined,
                title: 'Reparar instalação',
                subtitle: 'Rebaixa e valida todos os arquivos com SHA-256.',
                onTap: controller.hasValidGameDir
                    ? () {
                        Navigator.of(context).pop();
                        controller.installOrUpdate(isRepair: true);
                      }
                    : null,
              ),
              const SizedBox(height: 8),
              _DialogActionTile(
                icon: Icons.bug_report_outlined,
                title: 'Gerar diagnóstico completo',
                subtitle:
                    'Cria um único arquivo arknights-diagnostico.json sem tokens ou nome de usuário.',
                onTap: () => _exportDiagnostic(context),
              ),
              const SizedBox(height: 8),
              _DialogActionTile(
                icon: Icons.support_agent_rounded,
                title: 'Reportar problema no GitHub',
                subtitle:
                    'Abre a central de relatos (bugs, instalação e tradução).',
                onTap: () => _openUrl(context, _supportUrl),
              ),
              const SizedBox(height: 8),
              _DialogActionTile(
                icon: Icons.inventory_2_outlined,
                title: 'Ver releases da tradução',
                subtitle: 'Abre o repositório público arknights-ptbr-releases.',
                onTap: () => _openUrl(context, _releasesUrl),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DialogActionTile extends StatelessWidget {
  const _DialogActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Ink(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0x66122333),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Row(
            children: [
              Icon(icon, color: onTap != null ? _cyan : _muted, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: onTap != null ? Colors.white : _muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(color: _muted, fontSize: 9.5),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: _muted, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

class _CreditsDialog extends StatelessWidget {
  const _CreditsDialog();

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 470),
        child: _GlassSurface(
          radius: 20,
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: _amber.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                      border: Border.all(color: _amber.withValues(alpha: 0.42)),
                    ),
                    child: const Icon(
                      Icons.favorite_rounded,
                      color: _amber,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'FEITO PELA COMUNIDADE',
                          style: TextStyle(
                            color: _amber,
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.2,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Créditos do projeto',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                    tooltip: 'Fechar',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _CreditCard(
                role: 'TRADUÇÃO PT-BR, ESTÚDIO E LAUNCHER',
                name: 'MauricioIkeda',
                description:
                    'Pipeline editorial, plugin IL2CPP runtime, sprites PT-BR e launcher para Windows.',
                accent: _cyan,
                onTap: () => _openUrl(context, _authorGitHubUrl),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0x55122333),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: const Text(
                  'Componentes de terceiros (mantêm suas próprias licenças):\n'
                  '• BepInEx (Unity IL2CPP loader)\n'
                  '• Barlow Condensed (SIL OFL-1.1)\n'
                  '• cURL CA Extract (certificados Mozilla)\n'
                  '• Flutter Desktop (interface Windows)',
                  style: TextStyle(color: _muted, fontSize: 10, height: 1.5),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Projeto comunitário, gratuito e sem vínculo oficial com Hypergryph ou Yostar.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF91A4B5), fontSize: 8.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CreditCard extends StatelessWidget {
  const _CreditCard({
    required this.role,
    required this.name,
    required this.description,
    required this.accent,
    required this.onTap,
  });

  final String role;
  final String name;
  final String description;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Ink(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: accent.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.rocket_launch_rounded,
                  color: accent,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      role,
                      style: TextStyle(
                        color: accent,
                        fontSize: 8,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.9,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      name,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: const TextStyle(color: _muted, fontSize: 9.5),
                    ),
                  ],
                ),
              ),
              Icon(Icons.open_in_new_rounded, color: accent, size: 16),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlassSurface extends StatelessWidget {
  const _GlassSurface({
    required this.child,
    required this.padding,
    this.radius = 16,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: const Color(0xE00A1622),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: _cyan.withValues(alpha: 0.28)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x8801060D),
                blurRadius: 32,
                offset: Offset(0, 14),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}

class _BadgeTag extends StatelessWidget {
  const _BadgeTag({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 8,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

class _TopAction extends StatelessWidget {
  const _TopAction({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 16),
      label: Text(
        label,
        style: const TextStyle(
          fontSize: 8.5,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.8,
        ),
      ),
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: const Color(0xAA0A1622),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.26)),
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
      ),
    );
  }
}

Future<void> _openUrl(BuildContext context, String url) async {
  final opened = await launchUrl(
    Uri.parse(url),
    mode: LaunchMode.externalApplication,
  );
  if (!opened && context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Não foi possível abrir: $url')));
  }
}
