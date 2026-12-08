# Notificações locais pós-sync

## Escopo

Aviso **no sistema** (Android) quando `syncMetadata` termina com sucesso e `updates_available_count > 0` (`hasUpdate`). Complementa o sino e o card “Normas para revisar” — não substitui. Sem FCM/backend.

## Regras

| Condição | Então |
|----------|--------|
| `sync_metadata` falhou ou contagem = 0 | Sem notificação e sem pedir permissão |
| Permissão já concedida | Exibir notificação local com título **Normas para revisar** e corpo com contagem (1 vs N) |
| Permissão ausente e prompt nunca feito | Registrar `notification_prompt` `shown` → pedir POST_NOTIFICATIONS → `granted` ou `denied` → gravar `notificationPermissionPromptCompleted` |
| Permissão negada após prompt | Não repetir prompt; sem notificação até o usuário habilitar nas configurações do Android |
| Toque na notificação | Abrir tela **Atualizações** (mesmo fluxo do sino: `open_updates` + `screen_view` `updates`) |

## Implementação

- Serviço: `LocalNotificationService` (`app/lib/core/services/local_notification_service.dart`)
- Plugin: `flutter_local_notifications`; canal `_updatesChannelId` `nr_content_updates`
- Disparo: fim de `ContentService.syncMetadata` (boot, pull na aba Normas, “Verificar atualizações”)
- Analytics: `notification_prompt` com `action` ∈ `shown`, `granted`, `denied` — `spec/standards/core/analytics.md`

## Privacidade

Notificação gerada no dispositivo; não envia título/corpo nem lista de NRs a servidores. Firebase Analytics registra apenas o funil de permissão.

## Fora de escopo

- Push remoto (FCM), lembrete semanal de checklist, widget Android