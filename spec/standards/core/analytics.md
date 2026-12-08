# Analytics (Firebase Analytics)

Telas e eventos-chave de produto. O código fica em `app/lib/core/services/analytics_service.dart` (`AnalyticsService`, registrado no `AppBinding`).

## Regras

- **Nunca** logar texto normativo, conteúdo de NR, dados do perfil da empresa nem PII. Só IDs de NR (`nr-06`), origem e termo de busca.
- Termo de busca: com `trim`, truncado em 100 chars (limite do GA4) e omitido se vazio.
- A coleta fica **desligada em debug** (`setAnalyticsCollectionEnabled(!kDebugMode)`), o que inclui `flutter test`. Ela liga em profile/release.
- Os métodos são fail-safe: viram no-op sem Firebase inicializado (testes, `main_e2e.dart`, falha de init) e nunca lançam.
- Os call sites usam `AnalyticsService.maybe` (`null` quando não registrado).
- Nomes em snake_case com ≤ 40 chars, e todos como constantes em `AnalyticsService`. Um evento novo precisa entrar neste catálogo no mesmo PR.
- A navegação é anônima (`Get.to`) e as abas da Home não são rotas, então `screen_view` é manual (sem `FirebaseAnalyticsObserver`).

## Telas (`screen_view`)

| screen_name | Onde é logado |
|-------------|---------------|
| `home_normas` / `home_favoritos` / `home_busca` / `home_checklist` | `HomeController._setTab`: aba inicial e `selectTab` |
| `reader` | `ReaderNavigation.open` |
| `updates` | sino da `HomePage` |
| `settings` | ícone de ajustes da `HomePage` |
| `company_profile` | `HomeController._navigateToCompanyProfile`, `ChecklistPage.editProfile` |
| `revoked_nr` | `NormasTab` / `FavoritosTab` ao abrir NR revogada |
| `onboarding_welcome` / `onboarding_segment` / `onboarding_downloads` | passos do `OnboardingPage` |

## Eventos

| Evento | Parâmetros | Onde é logado |
|--------|-----------|------|
| `open_nr` | `nr_id`, `source` (`normas`, `favoritos`, `busca`, `atualizacoes`, `checklist`, `revogada`, `continuar_leitura`) | `ReaderNavigation.open` (`source` obrigatório) |
| `search` | `search_term`, `result_count` | `SearchScreenController._performSearch` (após debounce) |
| `favorite_add` / `favorite_remove` | `nr_id` | `ContentService.toggleFavorite` |
| `open_official_pdf` | `nr_id` | `NrReaderHeader` / `ReaderFooter` (só se `launchUrl` abriu) |
| `open_updates` | — | sino da `HomePage` |
| `acknowledge_update` | `nr_id`, `reason` (`sheetView`, `itemTap`, `bannerDismiss`, `summaryButton`) | `ContentService.acknowledgeNrUpdate` |
| `sync_metadata_started` | — | início de `ContentService.syncMetadata` |
| `sync_metadata_result` | `success` (bool), `updates_available_count` (int) | fim de `ContentService.syncMetadata` |
| `nr_download_success` | `nr_id` | download concluído (`_downloadNr` ou leitura com sucesso) |
| `nr_download_fail` | `nr_id`, `error_code` | falha ou NR indisponível/revogada no download |
| `verify_updates_tap` | — | `UpdatesController.checkForUpdates` |
| `updates_card_shown` | `pending_count` (int) | card “Normas para revisar” exibido na home |
| `updates_card_tapped` | `pending_count` (int) | toque no card (abre sheet) |
| `updates_card_dismissed` | `pending_count` (int) | `ContentService.dismissPendingUpdatesCard` |
| `company_profile_saved` | `segmento_id`, `porte` (slug), `risk_factor_count` (int) | sucesso em `CompanyProfileController.saveProfile` — sem nome/CNPJ |
| `checklist_item_toggle` | `nr_id`, `item_number`, `checked` (bool) | `ChecklistController.toggleItemChecked` |
| `checklist_info_open` | — | ícone “Sobre esta lista” na aba Checklist |
| `reader_in_doc_search` | `nr_id`, `result_count` (int) | `NRReaderController.searchInDocument` (sem texto da busca) |
| `settings_changed` | `setting` (`theme`, `reader_font_size`), `value` (enum) | `ThemeController.setThemeMode`; tamanho de fonte no leitor |
| `ad_impression` | `ad_format` (`banner`, `interstitial`) | banner carregado (`PersistentBannerAd`); interstitial exibido (`AdsService`) |
| `onboarding_complete` | `segmento_id` (opcional, vazio se pulou), `downloads_requested` (int) | fim do onboarding (`OnboardingController`) |
| `onboarding_skip_segment` | — | passo segmento pulado |
| `search_empty_download_cta` | `nr_id` | toque no CTA da busca sem NRs baixadas |
| `favorite_tooltip_shown` | `nr_id` | coachmark exibido na aba Normas |
| `favorite_tooltip_dismiss` | `nr_id` | toque em **Entendi** |
| `notification_prompt` | `action` (`shown`, `granted`, `denied`) | fluxo de permissão em `LocalNotificationService` após sync com pendências |

Valores de `porte`: `ate_10`, `11_50`, `51_100`, `101_500`, `above_500`, `unknown`.

Valores de `value` para `reader_font_size`: `size_14`, `size_16`, `size_18`, `size_20`, `unknown`.

### User properties (GA4)

Atualizadas quando contagens ou perfil mudam (`AnalyticsService.refreshUserProperties`).

| Propriedade | Valores | Origem |
|-------------|---------|--------|
| `downloaded_nr_bucket` | `0`, `1`, `2_5`, `6_10`, `11_plus` | NRs não revogadas com pacote offline completo |
| `favorite_count_bucket` | `0`, `1`, `2_5`, `6_10`, `11_plus` | quantidade de favoritos |
| `has_company_profile` | `true` / `false` | perfil NR-28 salvo localmente |
| `ads_removed` | `true` / `false` | IAP `remove_ads_lifetime` ( `false` até Fase 6) |

O SDK coleta automaticamente `first_open`, `session_start`, `user_engagement`, `app_update` e `in_app_purchase` (quando houver IAP).

## Verificação manual

```bash
adb shell setprop debug.firebase.analytics.app br.com.solvebetter.nrfacil
cd app && fvm flutter run --profile
```

Conferir em Firebase Console → Analytics → **DebugView**.
