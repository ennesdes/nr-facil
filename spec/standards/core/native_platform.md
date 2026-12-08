# Integração nativa — Android (MVP)

> Validar `AndroidManifest.xml`, `build.gradle` e plugins ao adicionar dependência nativa.

## Quando consultar

- Novo plugin com canal nativo
- Erro Gradle / `MissingPluginException`
- Permissões (armazenamento, POST_NOTIFICATIONS)
- AdMob, Firebase, `url_launcher`

## Permissões

- Declarar no Manifest só o necessário
- Pedir em runtime no momento de uso
- Tratar negada / negada permanentemente

## Plugins relevantes ao NR Fácil

| Plugin | Notas |
|--------|--------|
| `google_mobile_ads` | App ID no Manifest; test devices em debug |
| `firebase_core` / Crashlytics / Performance / Analytics | `google-services.json`; falha de init não bloqueia app; coleta desligada em debug; eventos em [`analytics.md`](analytics.md) |
| `url_launcher` | PDF MTE e links externos |
| `path_provider` | Cache de NRs offline |
| `flutter_local_notifications` | Canal `nr_content_updates`; `POST_NOTIFICATIONS` no Manifest; permissão em runtime ao 1º sync com pendências; **core library desugaring** em `app/android/app/build.gradle.kts` (`isCoreLibraryDesugaringEnabled` + `desugar_jdk_libs`) |
| `permission_handler` / galeria | Salvar imagem da NR se aplicável |

## iOS

Fora do MVP Android — não assumir paridade até haver target iOS.

## Deep links

Não há OAuth/login — sem custom scheme de auth. Links externos via `url_launcher`.
