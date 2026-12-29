<h1 align="center">Arknights Launcher Tradução PT-BR</h1>

<p align="center">
  Launcher comunitário para instalar, atualizar, verificar e remover a tradução
  brasileira não oficial de <strong>Arknights (PC / Yostar EN)</strong> no Windows.
</p>

<p align="center">
  <a href="https://github.com/MauricioIkeda/arknights-launcher-traducao-ptbr/releases/latest">
    <strong>Baixar o instalador mais recente (Setup.exe)</strong>
  </a>
</p>

> [!WARNING]
> Este é um projeto comunitário e não oficial, sem vínculo com a Hypergryph ou Yostar.
> Nenhum arquivo oficial do jogo é distribuído ou alterado: a injeção ocorre em runtime via BepInEx 6 (IL2CPP) e o `global-metadata.dat` é normalizado em uma cópia separada local. Utilize por sua conta e risco.

## O que o launcher faz

- **Instalador Windows nativo (Inno Setup 6):** instala atalhos no Menu Iniciar, Área de Trabalho opcional e desinstalador padrão do Windows (`Arknights-Launcher-Traducao-PTBR-Setup.exe`).
- **Auto-update real do próprio launcher:** consulta `assets/manifest/launcher_manifest.json` por HTTPS, valida tamanho e SHA-256 (3 tentativas) e executa o instalador silenciosamente (`/VERYSILENT /CLOSEAPPLICATIONS /RESTARTAPPLICATIONS`), reabrindo atualizado.
- **Auto-update da tradução:** consulta `assets/manifest/translation_manifest.json` por HTTPS (com fallback embutido), baixa o pacote da tradução, BepInEx e unity-libs verificando tamanho e SHA-256.
- **Detecção automática da pasta do jogo:** procura `Arknights_EN` em `C:\`..`Z:\` e permite seleção manual.
- **Reversível e seguro:** grava o recibo `arknights-ptbr.install.json` com hashes dos 6 arquivos oficiais de referência; **Remover tradução** restaura a pasta limpa.
- **Diagnóstico anonimizado:** exporta um único relatório JSON com estado do recibo, `font-audit.json` e trecho final do `LogOutput.log`.

## Instalação

1. Baixe `Arknights-Launcher-Traducao-PTBR-Setup.exe` em [Releases](https://github.com/MauricioIkeda/arknights-launcher-traducao-ptbr/releases/latest).
2. Execute o instalador e abra **Arknights Launcher Tradução PT-BR**.
3. Confirme ou selecione a pasta do jogo `Arknights_EN`.
4. Clique em **Instalar tradução** e depois em **Jogar Arknights**.
   - Dentro do jogo: **`F9`** alterna PT-BR ↔ EN em tempo real; **`F10`** recarrega pacote, fontes e sprites.

> [!NOTE]
> O instalador ainda não possui assinatura Authenticode. O Windows pode exibir o SmartScreen na primeira execução.
