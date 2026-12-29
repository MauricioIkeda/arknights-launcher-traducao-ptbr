# Suporte

O suporte do **Arknights Launcher Tradução PT-BR** é comunitário e acontece
pelas
[issues do GitHub](https://github.com/MauricioIkeda/arknights-launcher-traducao-ptbr/issues/new/choose).

O botão **SUPORTE** fica sempre visível na barra superior do launcher. Na
central, escolha entre bug do launcher, instalação, tradução ou sugestão.

Antes de abrir um relato técnico:

1. atualize o launcher para a versão mais recente;
2. feche o Arknights;
3. selecione a pasta principal do jogo (com `Arknights.exe` e `Arknights_Data`);
4. abra **Configurações > Gerar diagnóstico completo**;
5. anexe o único arquivo `arknights-diagnostico.json` após revisá-lo.

Para erros ou sugestões de tradução, não é necessário gerar diagnóstico: basta
informar o texto atual, o original em inglês (tecla `F9` no jogo alterna
EN/PT-BR), o contexto e uma captura de tela.

## O que o diagnóstico inclui

O arquivo `arknights-diagnostico.json` é autocontido e reúne versões, ambiente
Windows/Wine, cabeçalho/stride do `global-metadata.dat`, estado e recibo da
tradução, DLLs proxy detectadas e trechos redigidos dos logs do launcher e do
BepInEx. Nomes de usuário, tokens, chaves e IDs de conta são automaticamente
substituídos por marcadores `[REDACTED]`.

Nenhum dado é enviado automaticamente para a internet. Revise o arquivo antes
de anexá-lo.

Não publique vulnerabilidades de segurança em issues públicas. Use a aba
**Security** do repositório.
