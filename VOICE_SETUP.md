# Voice chat (Agora) setup

1. Create a project at console.agora.io with App Certificate enabled. Copy App ID and App Certificate.
2. `supabase secrets set AGORA_APP_ID=... AGORA_APP_CERTIFICATE=...`
   (optional caps: AGORA_MONTHLY_MINUTES_CAP, AGORA_MONTHLY_TOKEN_CAP)
3. `supabase db push` (migration 20260101000014_voice_chat.sql), then `supabase functions deploy voice`.
4. Never put the certificate in the app. The app only gets a 1-hour token per room from the `voice` function after membership is checked.
5. Wiring (see lib/core/voice): on room join call `ref.read(voiceProvider.notifier).setMembers(ids); join(roomId)`; on leave call `leave()`. Put `VoiceMicButton` in the table chrome and wrap each avatar in `SpeakingRing(userId: ...)`.
