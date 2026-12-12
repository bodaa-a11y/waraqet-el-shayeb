# Audio acceptance

## Observations

- All seven configured stations returned HTTP 200, an `audio/mpeg` content type and a body containing streamed bytes from the test network. HTTPS was required for the request and any redirect. This is an endpoint check. Nogoum FM and Nile FM reject requests without a user agent and returned MP3 bytes with a Stagefright-style Android user agent. The other five yielded MPEG Layer III header candidates in an in-memory sample. Android decoding and playback still require a device check. [Nogoum FM live player](https://www.nogoumfm.net/live-radio-stream) [Nile FM live player](https://www.nilefm.com/watch-live)
- The prior ARM64 APK is 103,161,795 bytes (98.38 MiB). The prior universal APK is 257,465,485 bytes (245.54 MiB). Native libraries account for 92.31 MiB of its compressed entries, and bundled assets account for 2.97 MiB. ZIP inspection also measured 26.82 MiB for the compressed Agora core library, 6.60 MiB for the lip-sync extension and 5.39 MiB for clear vision. The resolved Flutter plugin declares Iris 4.6.4-build.4, Agora full-sdk 4.6.4 and full-screen-sharing 4.6.4. Agora documents an Android voice-only SDK. Its compatibility with the current Flutter/Iris bridge needs build and device verification before substitution. [Agora Android SDK packages](https://docs.agora.io/en/api-reference/sdks?platform=android&product=voice)
- Android picker selections now use private durable imports. The Android bridge can read selected content URIs using the document provider grant. Removing an imported track removes the app's copy. The original stays in its document provider. Android 11 and older backups, Android 12+ cloud backup, and Android device transfer exclude the import directory. [Android backup exclusions](https://developer.android.com/identity/data/autobackup)
- Local resume uses the loaded player instead of starting the track again. Radio restarts at the live edge. AudioSession owns focus. Voice ducking applies to source and volume changes and is reset on voice loss.
- Voice join waits for the SDK callback. The client renews an expiring token in place and uses reconnect if renewal fails. Reconnect starts muted, and letting go of push-to-talk cancels a pending request to unmute.
- The production Supabase workspace, release channel and account data were left untouched.

## Source changes and automated verification

- Updated the radio and local playlist path in `lib/core/music/qada_music_engine.dart` and `lib/core/music/qada_music_controller.dart`.
- Updated client-side voice state and token handling in `lib/core/voice/voice_engine.dart` and `lib/core/voice/voice_controller.dart`.
- Added scoped Android import in `MainActivity.kt` and backup exclusions in `AndroidManifest.xml` and the two `shayeb_*_rules.xml` resources.
- Expanded `test/qada_music_and_online_perf_test.dart` and `test/voice_controller_test.dart`.
- `flutter analyze --no-pub` completed with no issues. `flutter test --no-pub --concurrency=1 --reporter expanded` finished with all 54 tests passing. The voice tests use a fake SDK adapter.
- [The updated platform plan](PLATFORM_IMPLEMENTATION_PLAN.md) covers Basra, game selection, reconnect and supported APK optimization.

## Local Android build

- Ran `flutter build apk --release --target-platform android-arm64 --split-per-abi --no-pub`. The new APK is `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`, version 1.5.0+2006 targeting the configured Android SDK 36 toolchain.
- Measured size is 103,162,575 bytes (98.38 MiB). SHA-256 is `ebc090cb5dec6b0ed215cba720e196cfb54594942e8fd0bbecdff3212fb1ba25`.
- The prior ARM64 APK was saved under `build/audio-acceptance-baseline`. No SDK stripping was performed. The package was built before the final lint-only voice cleanup. It was not installed because ADB reported no connected devices.

## Real-device checklist

1. Install the acceptance APK on two Android phones with networks available. Record Android versions, connection type and the build number. Verify update or fresh-install behavior before testing sound.
2. In a game room, listen to the intended program for each available station. Switch stations quickly, pause, resume at the live edge, and check loss and recovery of the connection without closing the game.
3. Add MP3, AAC, M4A and WAV through Android's document picker. Pause midway, resume at the same position, restart the app, and replay the imported copies. Remove a track and confirm its original remains available in the device's file picker.
4. Start radio or music, play card effects, join Agora on both phones, and confirm silence from each microphone until its owner opts in. Verify audio in both directions, remote mute, push-to-talk, ducking and volume restoration.
5. Interrupt a call by switching between Wi-Fi and mobile data. Verify room and token recovery, mute state, audio focus after return to the app, and normal online play during interruption.
6. Repeat with background music enabled and disabled, a locked screen, headphones connected and unplugged, and a denied microphone permission. Capture any audible issue and the relevant platform error without including private audio or tokens.
