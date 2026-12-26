# Flexbot Android

Kotlin/Jetpack Compose companion app for Amazon Flex account onboarding and cloud-worker pairing.

## Current vertical slice

- User-driven Amazon sign-in WebView
- Encrypted Amazon session storage
- Eligible Amazon Flex warehouse loading
- Pay, duration, and time-window filters
- Cloud worker pairing, status, pause, resume, and disconnect
- Copyable pairing token for the Web dashboard
- Revyl APK preview build with unit tests

## Build

```bash
./gradlew testDebugUnitTest assembleDebug
```

The APK is written to:

```text
app/build/outputs/apk/debug/app-debug.apk
```

## Revyl

```bash
revyl config validate
revyl build --build-profile preview --platform android --remote
```

## Important integration status

Amazon does not publish this device-registration flow as a supported public API. The initial endpoint copied from the existing iOS implementation currently returns an Amazon 404 in the Android cloud-device environment. The Android UI, encrypted handoff, warehouse request, worker pairing, and APK build are complete; live account onboarding requires a valid current device-auth endpoint or an official supported Amazon login integration.
