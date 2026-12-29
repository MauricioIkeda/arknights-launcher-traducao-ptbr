# Sincronização segura do manifesto de tradução

O launcher não consulta a API pública do GitHub nos computadores dos jogadores.
A ponte entre o estúdio privado, o repositório público de releases e o launcher
é o workflow `update-translation-manifest.yml`.

```text
arknights-ptbr (estúdio privado valida código, testes e textos)
→ publica uma release imutável em arknights-ptbr-releases
→ envia repository_dispatch (evento: translation-released) com a tag exata
→ workflow valida payload, release, manifesto e os 3 pacotes
→ workflow atualiza somente assets/manifest/translation_manifest.json na main
→ launcher baixa o manifesto estático via raw.githubusercontent.com
```

## Contrato do dispatch

O evento aceito é `translation-released`. O `client_payload` contém:

```json
{
  "repository": "MauricioIkeda/arknights-ptbr-releases",
  "tag": "ak-auto-YYYYMMDD-HHMMSS-0123456789ab",
  "manifestAsset": "translation_manifest.json",
  "manifestSha256": "<SHA-256 dos bytes do manifesto>",
  "publishedAt": "2026-12-29T00:00:00Z",
  "gameVersion": "043.0.0",
  "sourceHash": "<SHA-256 do pacote de tradução ou snapshot editorial>"
}
```

O repositório e o nome do asset são constantes. A tag possui formato fechado
`ak-auto-YYYYMMDD-HHMMSS-<12 hex>`, a data é UTC e os hashes possuem 64
caracteres hexadecimais minúsculos. O sufixo da tag coincide com os 12
primeiros caracteres de `sourceHash`, e o timestamp embutido coincide com
`publishedAt`.

## Modo dispatch e modo recuperação

- **dispatch:** busca exclusivamente `releases/tags/<tag>`, rejeita draft e
  prerelease, confere os 5 assets esperados (`arknights-ptbr-<tag>.zip`,
  `BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.793+dbc82f0.zip`, `2021.3.39.zip`,
  `build-manifest.json` e `translation_manifest.json`), valida o SHA-256 bruto
  do manifesto antes de interpretá-lo e cruza URLs, tamanhos e hashes dos 3
  pacotes instaláveis com a API da release.
- **recuperação (cron horário e manual):** lista até 300 releases, ignora
  drafts, prereleases e tags fora do padrão, e seleciona a candidata válida
  mais recente por `publishedAt`.

## Imutabilidade e monotonicidade

- candidato mais novo: atualiza atomicamente;
- mesma versão e mesmo conteúdo: sucesso idempotente, sem commit;
- mesma versão com conteúdo diferente: falha de imutabilidade;
- candidato mais antigo: downgrade bloqueado;
- datas iguais com versões diferentes: falha por ambiguidade.
