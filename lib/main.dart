import 'package:flutter/material.dart';

import 'launcher_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ArknightsPtbrLauncherApp());
}

class ArknightsPtbrLauncherApp extends StatelessWidget {
  const ArknightsPtbrLauncherApp({super.key});

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF0E1218);
    const card = Color(0xFF171D26);
    const accent = Color(0xFF00A7DA);

    return MaterialApp(
      title: 'Arknights PT-BR Launcher',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: bg,
        colorScheme: const ColorScheme.dark(
          primary: accent,
          secondary: Color(0xFF4CC6EB),
          surface: card,
        ),
        cardTheme: CardThemeData(
          color: card,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Color(0xFF283241)),
          ),
        ),
      ),
      home: const LauncherHomePage(),
    );
  }
}

class LauncherHomePage extends StatefulWidget {
  const LauncherHomePage({super.key});

  @override
  State<LauncherHomePage> createState() => _LauncherHomePageState();
}

class _LauncherHomePageState extends State<LauncherHomePage> {
  final LauncherController _controller = LauncherController();
  bool _showLogs = false;

  @override
  void initState() {
    super.initState();
    _controller.initialize();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _openSettingsDialog() async {
    final trCtrl = TextEditingController(text: _controller.translationManifestUrl);
    final lnCtrl = TextEditingController(text: _controller.launcherManifestUrl);

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF171D26),
        title: const Text('Configurações de Atualização'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Informe URLs HTTPS ou caminhos locais para os manifestos estáticos.',
                style: TextStyle(fontSize: 12, color: Colors.white70),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: trCtrl,
                decoration: const InputDecoration(
                  labelText: 'translation-manifest.json',
                  hintText: 'https://.../translation-manifest.json',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: lnCtrl,
                decoration: const InputDecoration(
                  labelText: 'launcher-manifest.json',
                  hintText: 'https://.../launcher-manifest.json',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );

    if (saved == true) {
      await _controller.saveManifestUrls(
        translationUrl: trCtrl.text,
        launcherUrl: lnCtrl.text,
      );
    }
    trCtrl.dispose();
    lnCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final c = _controller;
        return Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(c),
                  if (c.hasLauncherUpdate) ...[
                    const SizedBox(height: 12),
                    _buildLauncherUpdateBanner(c),
                  ],
                  const SizedBox(height: 14),
                  _buildGameFolderCard(c),
                  const SizedBox(height: 14),
                  _buildTranslationCard(c),
                  if (c.errorMessage != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF3A1F24),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF9C3D4A)),
                      ),
                      child: Text(
                        c.errorMessage!,
                        style: const TextStyle(fontSize: 12, color: Color(0xFFFFC7CE)),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  _buildSecondaryActions(c),
                  const SizedBox(height: 10),
                  Expanded(child: _buildLogPanel(c)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader(LauncherController c) {
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: const Color(0xFF00A7DA).withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF00A7DA).withValues(alpha: 0.5)),
          ),
          child: const Icon(Icons.translate_rounded, color: Color(0xFF00A7DA)),
        ),
        const SizedBox(width: 12),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'ARKNIGHTS PT-BR LAUNCHER',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                ),
              ),
              Text(
                'Tradução não oficial • Instalação reversível com SHA-256 • F9 alterna PT-BR/EN',
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xFF1F2836),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            'v${c.currentLauncherVersion}',
            style: const TextStyle(fontSize: 12, color: Colors.white70),
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: 'Verificar atualizações',
          onPressed: c.isBusy ? null : c.checkUpdates,
          icon: const Icon(Icons.refresh_rounded),
        ),
        IconButton(
          tooltip: 'Configurações de manifestos',
          onPressed: c.isBusy ? null : _openSettingsDialog,
          icon: const Icon(Icons.settings_rounded),
        ),
      ],
    );
  }

  Widget _buildLauncherUpdateBanner(LauncherController c) {
    final lm = c.latestLauncher!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF00A7DA).withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF00A7DA).withValues(alpha: 0.55)),
      ),
      child: Row(
        children: [
          const Icon(Icons.system_update_alt_rounded, color: Color(0xFF4CC6EB)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              c.isLauncherUpdateMandatory
                  ? 'Atualização obrigatória do Launcher disponível (v${lm.version}).'
                  : 'Nova versão do Launcher disponível (v${lm.version}).',
              style: const TextStyle(fontSize: 13),
            ),
          ),
          FilledButton(
            onPressed: c.isBusy ? null : c.updateSelf,
            child: const Text('Atualizar Launcher'),
          ),
        ],
      ),
    );
  }

  Widget _buildGameFolderCard(LauncherController c) {
    final valid = c.hasValidGameDir;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(
              valid ? Icons.check_circle_rounded : Icons.folder_off_rounded,
              color: valid ? const Color(0xFF39D98A) : const Color(0xFFF2B84B),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'PASTA DO JOGO (ARKNIGHTS_EN)',
                    style: TextStyle(fontSize: 11, color: Colors.white54, letterSpacing: 0.8),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    c.gameDir ?? 'Não localizada automaticamente',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              onPressed: c.isBusy ? null : c.pickGameDirectory,
              icon: const Icon(Icons.folder_open_rounded, size: 16),
              label: const Text('Alterar pasta'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTranslationCard(LauncherController c) {
    final installed = c.isInstalled;
    final verText = installed
        ? (c.installedVersion ?? 'Instalada (recibo legado)')
        : 'Não instalada';
    final latestText = c.latestTranslation != null
        ? '${c.latestTranslation!.version} (${c.latestTranslation!.gameVersion})'
        : 'Sem manifesto configurado';

    String primaryLabel;
    VoidCallback? primaryAction;
    IconData primaryIcon;

    if (!c.hasValidGameDir) {
      primaryLabel = 'Selecione a pasta do jogo';
      primaryAction = c.isBusy ? null : c.pickGameDirectory;
      primaryIcon = Icons.folder_open_rounded;
    } else if (c.latestTranslation != null &&
        c.latestTranslation!.downloadUrl != null &&
        c.hasTranslationUpdate) {
      primaryLabel = installed ? 'Atualizar tradução' : 'Instalar tradução';
      primaryAction = c.isBusy ? null : c.installFromManifest;
      primaryIcon = Icons.download_rounded;
    } else if (installed) {
      primaryLabel = 'Jogar Arknights';
      primaryAction = c.isBusy ? null : c.launchGame;
      primaryIcon = Icons.play_arrow_rounded;
    } else {
      primaryLabel = 'Instalar de .zip local';
      primaryAction = c.isBusy ? null : c.installFromLocalZip;
      primaryIcon = Icons.inventory_2_rounded;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TRADUÇÃO PT-BR • $verText',
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Disponível: $latestText',
                        style: const TextStyle(fontSize: 12, color: Colors.white60),
                      ),
                      if (c.latestTranslation != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          c.latestTranslation!.shortSummary,
                          style: const TextStyle(fontSize: 12, color: Color(0xFF4CC6EB)),
                        ),
                      ],
                    ],
                  ),
                ),
                FilledButton.icon(
                  onPressed: primaryAction,
                  icon: Icon(primaryIcon),
                  label: Text(primaryLabel),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: c.isBusy ? (c.progress > 0 ? c.progress : null) : (installed ? 1.0 : 0.0),
              minHeight: 6,
              borderRadius: BorderRadius.circular(4),
              backgroundColor: const Color(0xFF252F3E),
            ),
            const SizedBox(height: 6),
            Text(
              c.statusMessage,
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSecondaryActions(LauncherController c) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          onPressed: (c.isBusy || !c.hasValidGameDir) ? null : c.installFromLocalZip,
          icon: const Icon(Icons.archive_rounded, size: 16),
          label: const Text('Instalar de .zip local'),
        ),
        OutlinedButton.icon(
          onPressed: (c.isBusy || !c.hasValidGameDir) ? null : () => c.verifyIntegrity(),
          icon: const Icon(Icons.verified_user_rounded, size: 16),
          label: const Text('Verificar integridade'),
        ),
        OutlinedButton.icon(
          onPressed: (c.isBusy || !c.hasValidGameDir || !c.isInstalled) ? null : c.removeTranslation,
          icon: const Icon(Icons.restore_rounded, size: 16),
          label: const Text('Remover tradução'),
        ),
        OutlinedButton.icon(
          onPressed: c.isBusy ? null : c.exportDiagnostic,
          icon: const Icon(Icons.bug_report_outlined, size: 16),
          label: const Text('Exportar diagnóstico'),
        ),
        TextButton.icon(
          onPressed: () => setState(() => _showLogs = !_showLogs),
          icon: Icon(_showLogs ? Icons.expand_less : Icons.terminal_rounded, size: 16),
          label: Text(_showLogs ? 'Ocultar logs' : 'Logs (${c.logs.length})'),
        ),
      ],
    );
  }

  Widget _buildLogPanel(LauncherController c) {
    if (!_showLogs) {
      return Align(
        alignment: Alignment.bottomLeft,
        child: Text(
          'Cliente alvo: Yostar Arknights_EN • Fontes OFL em AssetBundle nativo • F9=PT-BR/EN • F10=Recarregar',
          style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.45)),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF0A0D12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF283241)),
      ),
      child: c.logs.isEmpty
          ? const Text('Sem eventos registrados.', style: TextStyle(fontSize: 12, color: Colors.white54))
          : ListView.builder(
              itemCount: c.logs.length,
              itemBuilder: (_, idx) => Text(
                c.logs[idx],
                style: const TextStyle(
                  fontFamily: 'Consolas',
                  fontSize: 11.5,
                  color: Color(0xFFB8C7D9),
                ),
              ),
            ),
    );
  }
}
