class FirstBootProgressSnapshot {
  const FirstBootProgressSnapshot({
    required this.progress,
    required this.stageLabel,
    required this.completed,
  });

  final double progress;
  final String stageLabel;
  final bool completed;
}

/// Calcula progresso real (0.0..1.0) e descrição amigável da 1ª abertura IL2CPP
/// com base em BepInEx/LogOutput.log e na contagem de DLLs extraídas/geradas.
class FirstBootProgressParser {
  static const int expectedUnityLibsDlls = 66;
  static const int expectedInteropDlls = 124;

  static FirstBootProgressSnapshot evaluate({
    required String logContent,
    required int unityLibsDllCount,
    required int interopDllCount,
  }) {
    if (logContent.contains('Chainloader startup complete')) {
      return const FirstBootProgressSnapshot(
        progress: 1.0,
        stageLabel: 'Tradução carregada! Abrindo a janela do Arknights...',
        completed: true,
      );
    }
    if (logContent.contains('Pacote PT-BR carregado')) {
      return const FirstBootProgressSnapshot(
        progress: 0.97,
        stageLabel: 'Etapa 4/4: Aplicando hooks e fontes PT-BR...',
        completed: false,
      );
    }
    if (logContent.contains('Loading [Arknights PT-BR Runtime')) {
      return const FirstBootProgressSnapshot(
        progress: 0.94,
        stageLabel: 'Etapa 4/4: Carregando tradução PT-BR...',
        completed: false,
      );
    }
    if (logContent.contains('Chainloader initialized')) {
      return const FirstBootProgressSnapshot(
        progress: 0.91,
        stageLabel: 'Etapa 4/4: Inicializando plugin PT-BR...',
        completed: false,
      );
    }
    if (logContent.contains('Writing assemblies') || interopDllCount > 0) {
      final frac = (interopDllCount / expectedInteropDlls).clamp(0.0, 1.0);
      return FirstBootProgressSnapshot(
        progress: 0.62 + (0.28 * frac),
        stageLabel: interopDllCount > 0
            ? 'Etapa 3/4: Gravando cache IL2CPP ($interopDllCount/$expectedInteropDlls arquivos)...'
            : 'Etapa 3/4: Gravando assemblies IL2CPP em disco...',
        completed: false,
      );
    }
    if (logContent.contains('Writing xref cache')) {
      return const FirstBootProgressSnapshot(
        progress: 0.59,
        stageLabel: 'Etapa 3/4: Gravando índice de referências IL2CPP...',
        completed: false,
      );
    }
    if (logContent.contains('Unstripping methods') ||
        logContent.contains('Unstripping types')) {
      return const FirstBootProgressSnapshot(
        progress: 0.55,
        stageLabel: 'Etapa 3/4: Restaurando métodos da Unity...',
        completed: false,
      );
    }
    if (logContent.contains('Filling methods')) {
      return const FirstBootProgressSnapshot(
        progress: 0.50,
        stageLabel: 'Etapa 3/4: Montando métodos do jogo (Il2CppInterop)...',
        completed: false,
      );
    }
    if (logContent.contains('Creating field accessors')) {
      return const FirstBootProgressSnapshot(
        progress: 0.43,
        stageLabel:
            'Etapa 3/4: Gerando acessadores de campos (Il2CppInterop)...',
        completed: false,
      );
    }
    if (logContent.contains('Generating interop assemblies')) {
      return const FirstBootProgressSnapshot(
        progress: 0.36,
        stageLabel: 'Etapa 3/4: Gerando cache IL2CPP (Il2CppInterop)...',
        completed: false,
      );
    }
    if (logContent.contains('Cpp2IL finished')) {
      return const FirstBootProgressSnapshot(
        progress: 0.34,
        stageLabel: 'Etapa 2/4: Metadados analisados; iniciando geração...',
        completed: false,
      );
    }
    if (logContent.contains('Application model created')) {
      return const FirstBootProgressSnapshot(
        progress: 0.26,
        stageLabel: 'Etapa 2/4: Finalizando modelo de tipos (Cpp2IL)...',
        completed: false,
      );
    }
    if (logContent.contains('Mapping pointers') ||
        logContent.contains('Processed ')) {
      return const FirstBootProgressSnapshot(
        progress: 0.18,
        stageLabel: 'Etapa 2/4: Mapeando métodos do jogo (Cpp2IL)...',
        completed: false,
      );
    }
    if (logContent.contains('Running Cpp2IL')) {
      return const FirstBootProgressSnapshot(
        progress: 0.12,
        stageLabel: 'Etapa 2/4: Analisando metadados IL2CPP (Cpp2IL)...',
        completed: false,
      );
    }
    if (logContent.contains('Extracting unity base libraries') ||
        unityLibsDllCount > 0) {
      final frac = (unityLibsDllCount / expectedUnityLibsDlls).clamp(0.0, 1.0);
      return FirstBootProgressSnapshot(
        progress: 0.05 + (0.06 * frac),
        stageLabel:
            'Etapa 1/4: Extraindo bibliotecas Unity ($unityLibsDllCount/$expectedUnityLibsDlls)...',
        completed: false,
      );
    }
    return const FirstBootProgressSnapshot(
      progress: 0.04,
      stageLabel: 'Etapa 1/4: Iniciando Arknights em segundo plano...',
      completed: false,
    );
  }
}
