# Onboarding e ativação (primeira sessão)

> **SSOT:** fluxo pós-instalação até primeira NR offline e primeiro favorito.

## Regras

| Condição | Então |
|----------|--------|
| Primeira abertura com manifest carregado | Se `has_seen_onboarding` ≠ true, exibir onboarding em tela cheia antes de outras modais (exceto update obrigatório) |
| Onboarding concluído ou pulado na última etapa | Persistir `has_seen_onboarding = true` — não reexibir |
| Sugestão de NRs | Heurística: até 3 IDs do segmento escolhido (`compliance.json` → `nr_ids_base`); senão pacote padrão `nr-06`, `nr-01`, `nr-10` — apenas NRs vigentes no manifest |
| NR popular (busca / CTA) | `nr-06` se vigente; senão `nr-01`; senão primeira NR vigente do manifest |
| Alvo do coachmark de favorito | `nr-06` ou `nr-01` na lista Normas (primeiro que existir no manifest, não revogado) |
| Coachmark favorito | Uma vez: se ≥1 favorito OU `has_seen_favorite_tooltip` = true, não mostrar |
| Busca sem NRs baixadas | Estado inicial da aba: CTA **Baixar** NR popular (1 toque → mesmo fluxo de download das listas) |

## Telas do onboarding (2–3 passos)

1. **Valor offline** — consulta sem internet; botão **Próximo**
2. **Segmento (opcional)** — lista de segmentos do dataset de compliance; **Pular** ou **Próximo** com seleção
3. **Pacote sugerido** — até 3 NRs com checkboxes (todas marcadas); **Baixar e começar** inicia download em série; **Começar sem baixar** encerra

Copy canônico: `spec/standards/ui/copy_voice.md` (seção Onboarding).

## Persistência (GetStorage)

| Chave | Tipo | Significado |
|-------|------|-------------|
| `has_seen_onboarding` | bool | Fluxo de onboarding visto |
| `has_seen_favorite_tooltip` | bool | Coachmark do primeiro favorito dispensado ou favorito criado |

## Analytics

Ver `spec/standards/core/analytics.md` — telas `onboarding_*` e eventos `onboarding_*`, `favorite_tooltip_*`.