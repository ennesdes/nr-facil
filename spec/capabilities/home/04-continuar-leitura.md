# Home — continuar leitura

> **SSOT:** card único no topo das abas Normas e Favoritos.

## Regras

| Condição | Então |
|----------|--------|
| Existe última posição salva | Card "Continuar leitura" no topo |
| Última leitura da NR há ≥ 24 h (e sem `hasUpdate`) | Destaque visual com cor primária (borda + fundo sutil) |
| NR com `hasUpdate` | Destaque de atualização (warning) — prevalece sobre retenção |
| Toque no card | Abre leitor na NR com restauração de scroll |
| Sem histórico | Seção oculta |

Storage: `StorageKeys.readingHistory`, `lastOpenedNr`, `lastOpenedNrScroll`.
