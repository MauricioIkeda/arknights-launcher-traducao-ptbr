<p align="center">
  <img src="assets/images/app_icon.png" alt="Ícone do Arknights Launcher Tradução PT-BR" width="112">
</p>

<h1 align="center">Arknights Launcher Tradução PT-BR</h1>

<p align="center">
  Launcher comunitário para instalar, atualizar, reparar e remover a tradução
  brasileira de <strong>Arknights</strong> (cliente PC) no Windows.
</p>

<p align="center">
  <a href="https://github.com/MauricioIkeda/arknights-launcher-traducao-ptbr/releases/latest">
    <strong>Baixar a versão mais recente</strong>
  </a>
</p>

<p align="center">
  <a href="https://flutter.dev/"><img alt="Flutter para Windows" src="https://img.shields.io/badge/Flutter-Windows-02569B?logo=flutter"></a>
  <a href="https://github.com/MauricioIkeda/arknights-launcher-traducao-ptbr/actions/workflows/update-translation-manifest.yml"><img alt="Atualizar manifesto" src="https://github.com/MauricioIkeda/arknights-launcher-traducao-ptbr/actions/workflows/update-translation-manifest.yml/badge.svg"></a>
  <a href="#segurança"><img alt="Downloads verificados com SHA-256" src="https://img.shields.io/badge/downloads-SHA--256-22c55e"></a>
</p>

> [!WARNING]
> Este é um projeto comunitário e não oficial. Não possui vínculo com
> Hypergryph, Studio Montagne ou Yostar. O uso de modificações pode estar
> sujeito aos termos do jogo. Utilize por sua conta e risco.

## O que o launcher faz

- instala, atualiza, repara e remove a tradução PT-BR pela mesma interface;
- detecta automaticamente a pasta de instalação de `Arknights_EN`;
- normaliza o `global-metadata.dat` v29 (92B → 88B) em cópia separada sem
  nunca alterar o arquivo original do jogo;
- consulta manifestos estáticos via `raw.githubusercontent.com`, sem depender da
  API pública do GitHub;
- valida HTTPS (com bundle `cacert.pem` embutido), tamanho e SHA-256 de todos
  os downloads;
- executa 6 verificações de pré-instalação (pasta, processo, escrita, espaço em
  disco, compatibilidade IL2CPP e arquivos externos);
- usa instalação transacional atômica com rollback automático e recibo isolado
  por instalação;
- mantém logs rotativos locais com redação automática de usuário, tokens e IDs;
- gera diagnóstico autocontido (`arknights-diagnostico.json`) para relatos;
- inclui botão fixo **SUPORTE** com 4 formulários estruturados no GitHub;
- verifica atualizações automáticas do próprio launcher com instalador Inno
  Setup 6 e desinstalador nativo.

## Arquitetura em 3 Repositórios

```text
arknights-ptbr (privado)         ── estúdio, runtime C#, sprites e auditoria
         │
         ▼
arknights-ptbr-releases (público) ── releases imutáveis da tradução + loaders
         │  (repository_dispatch + cron horário)
         ▼
arknights-launcher-traducao-ptbr  ── launcher Windows + manifestos estáticos
```

## Instalação

1. Acesse [Releases](https://github.com/MauricioIkeda/arknights-launcher-traducao-ptbr/releases/latest).
2. Baixe `Arknights-Launcher-Traducao-PTBR-Setup.exe`.
3. Execute o instalador.
4. Abra **Arknights Launcher Tradução PT-BR**.
5. Confirme ou selecione a pasta `Arknights_EN`.
6. Clique em **Instalar tradução**.

## Segurança

- downloads restritos a HTTPS e hosts oficiais do GitHub;
- rejeição de caminhos absolutos e path traversal (`..`);
- verificação de tamanho e SHA-256 antes e depois da extração;
- arquivos originais do jogo permanecem intactos;
- remoção segura baseada no recibo SHA-256 (arquivos alterados externamente
  são preservados em vez de apagados).

## Suporte e Relatos

Use o botão **SUPORTE** na barra superior do launcher ou consulte o
[guia de suporte](SUPPORT.md). Vulnerabilidades devem ser enviadas de forma
privada pela aba **Security**, conforme a [política de segurança](SECURITY.md).

## Créditos

- Tradução PT-BR, estúdio e launcher: [MauricioIkeda](https://github.com/MauricioIkeda)
- Loader técnico: BepInEx (Unity IL2CPP)
- Tipografia: Barlow Condensed (SIL OFL-1.1)
- Certificados: [cURL CA Extract](https://curl.se/docs/caextract.html)
- Interface: Flutter

## Licença

Distribuído sob [licença proprietária v1.0](LICENSE) para uso pessoal e não
comercial das versões oficiais sem modificações. Componentes de terceiros
mantêm suas próprias licenças.
