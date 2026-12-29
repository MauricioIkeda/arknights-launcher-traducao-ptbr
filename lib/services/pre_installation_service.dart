import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/pre_installation_check.dart';
import 'game_discovery_service.dart';
import 'metadata_v29_normalizer.dart';
import 'receipt_repository.dart';

class PreInstallationService {
  const PreInstallationService({
    required this.discovery,
    required this.receipts,
    this.minFreeBytes = 300 * 1024 * 1024,
  });

  final GameDiscoveryService discovery;
  final ReceiptRepository receipts;
  final int minFreeBytes;

  Future<PreInstallationReport> run(
    String gameDir, {
    bool skipProcessCheck = false,
  }) async {
    final checks = <PreInstallationCheck>[];

    // 1. Valid game structure
    final validDir = discovery.isValidGameDir(gameDir);
    checks.add(
      PreInstallationCheck(
        id: 'game_directory',
        label: 'Pasta do jogo',
        detail: validDir
            ? 'Arknights.exe e global-metadata.dat encontrados.'
            : 'Não foi possível localizar Arknights.exe ou global-metadata.dat.',
        status: validDir
            ? PreInstallationCheckStatus.passed
            : PreInstallationCheckStatus.failed,
      ),
    );
    if (!validDir) {
      return PreInstallationReport(checks: checks);
    }

    // 2. Game running check
    final running = skipProcessCheck ? false : await discovery.isGameRunning();
    checks.add(
      PreInstallationCheck(
        id: 'game_process',
        label: 'Processo do jogo',
        detail: running
            ? 'Arknights.exe está aberto. Feche o jogo antes de continuar.'
            : 'O jogo está fechado.',
        status: running
            ? PreInstallationCheckStatus.failed
            : PreInstallationCheckStatus.passed,
      ),
    );

    // 3. Write permission probe
    var writable = false;
    try {
      final probe = File(p.join(gameDir, '.ak_ptbr_write_probe.tmp'));
      await probe.writeAsString('ok', flush: true);
      await probe.delete();
      writable = true;
    } catch (_) {
      writable = false;
    }
    checks.add(
      PreInstallationCheck(
        id: 'write_permission',
        label: 'Permissão de escrita',
        detail: writable
            ? 'Gravação confirmada na pasta do jogo.'
            : 'Sem permissão de escrita. Execute o launcher como administrador se o jogo estiver em Program Files.',
        status: writable
            ? PreInstallationCheckStatus.passed
            : PreInstallationCheckStatus.failed,
      ),
    );

    // 4. Disk free space
    final freeBytes = await discovery.getFreeDiskBytes(gameDir);
    if (freeBytes == null) {
      checks.add(
        const PreInstallationCheck(
          id: 'disk_space',
          label: 'Espaço em disco',
          detail: 'Não foi possível consultar o espaço livre neste ambiente.',
          status: PreInstallationCheckStatus.warning,
        ),
      );
    } else {
      final freeMb = freeBytes ~/ (1024 * 1024);
      final ok = freeBytes >= minFreeBytes;
      checks.add(
        PreInstallationCheck(
          id: 'disk_space',
          label: 'Espaço em disco',
          detail: ok
              ? '$freeMb MB livres disponíveis.'
              : 'Apenas $freeMb MB livres (mínimo recomendado: ${minFreeBytes ~/ (1024 * 1024)} MB).',
          status: ok
              ? PreInstallationCheckStatus.passed
              : PreInstallationCheckStatus.failed,
        ),
      );
    }

    // 5. IL2CPP metadata header inspection
    final meta = await MetadataV29Normalizer.inspectFile(
      discovery.metadataFileFor(gameDir),
    );
    if (!meta.isSupported) {
      checks.add(
        PreInstallationCheck(
          id: 'metadata_v29',
          label: 'Compatibilidade IL2CPP',
          detail: meta.error ?? 'Estrutura de metadata incompatível.',
          status: PreInstallationCheckStatus.failed,
        ),
      );
    } else {
      checks.add(
        PreInstallationCheck(
          id: 'metadata_v29',
          label: 'Compatibilidade IL2CPP',
          detail: meta.needsNormalization
              ? 'v29 detectado (${meta.typeCount} tipos, 92B → normalização não destrutiva ativada).'
              : 'v29 detectado (${meta.typeCount} tipos, layout padrão 88B).',
          status: PreInstallationCheckStatus.passed,
        ),
      );
    }

    // 6. Unmanaged conflicting loader files check
    final receipt = await receipts.load(gameDir);
    final hasWinhttp = await File(p.join(gameDir, 'winhttp.dll')).exists();
    final hasBepInEx = await Directory(p.join(gameDir, 'BepInEx')).exists();
    if (receipt == null && (hasWinhttp || hasBepInEx)) {
      checks.add(
        const PreInstallationCheck(
          id: 'unmanaged_files',
          label: 'Arquivos externos',
          detail:
              'Foram detectados winhttp.dll ou BepInEx sem recibo deste launcher. Eles serão preservados em backup antes de instalar.',
          status: PreInstallationCheckStatus.warning,
        ),
      );
    } else {
      checks.add(
        const PreInstallationCheck(
          id: 'unmanaged_files',
          label: 'Arquivos externos',
          detail: 'Nenhum conflito de mod externo detectado.',
          status: PreInstallationCheckStatus.passed,
        ),
      );
    }

    return PreInstallationReport(checks: checks);
  }
}
