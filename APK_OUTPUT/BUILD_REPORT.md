# Android Build & Test Report

## 1. Project Overview
- **Framework:** Flutter `3.50.1` / Dart `3.14.0` (`apps/client_flutter`) paired with FastAPI backend (`services/api`)
- **Entry Point:** `apps/client_flutter/lib/main.dart`
- **Build System:** Gradle (`9.5.0` wrapper) + Android Gradle Plugin (`9.3.1`) + Kotlin (`2.4.20`)
- **Backup Created:** Git branch `backup-pre-android-apk` at commit `bfad297`

## 2. Environment Configured on macOS
- **Java / JDK:** OpenJDK `17.0.21.1` (`/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home`)
- **Android SDK Root:** `/opt/homebrew/share/android-commandlinetools` (`android-commandlinetools 15859902`)
- **Installed SDK Components:** `platform-tools`, `platforms;android-36`, `platforms;android-35`, `build-tools;36.0.0`, `ndk;28.2.13676358`, `cmake;3.22.1`, `emulator` (`37.3.10`), `system-images;android-35;default;arm64-v8a`
- **Android Studio GUI:** Not installed on this MacBook; Gradle CLI build system and headless Android Emulator (`avdmanager`, `emulator`, `adb`) were used instead.

## 3. Changes Made
1. **Fixed `compileSdk` mismatch for Android API 36:** Upgraded `file_picker` from `8.3.7` to `^13.4.1` in `apps/client_flutter/pubspec.yaml` (which drops legacy `flutter_plugin_android_lifecycle`) and updated `apps/client_flutter/lib/features/send/send_screen.dart` to use `FilePicker.pickFiles()` and `PlatformFile.lengthSync()`/`length()`.
2. **Configured Android App Name:** Updated `android:label="FileShare"` in `apps/client_flutter/android/app/src/main/AndroidManifest.xml`.
3. **Debug Localhost/LAN HTTP Testing:** Added `<application android:usesCleartextTraffic="true" />` in `apps/client_flutter/android/app/src/debug/AndroidManifest.xml` and `apps/client_flutter/android/app/src/main/res/xml/network_security_config.xml` (`cleartextTrafficPermitted="true"`) referenced from `AndroidManifest.xml` so self-hosted LAN Docker testing (`http://<LAN-IP>:8000`) works in both debug and release builds.
4. **LAN Reliability & Dual-Stack Fixes:** Updated `LocalLanServer` to bind dual-stack IPv4+IPv6 (`anyIPv6`, `v6Only: false` with `anyIPv4` fallback), added mDNS TXT LAN IPv4 advertisement (`ips`) + ordered fallback candidate addresses (`LocalDiscoveryService`, `LocalLanClient`), set platform-aware default device names, and enabled discovery + receiver auto-start on launch (`main.dart`).
5. **Gradle Memory Tuning:** Updated `apps/client_flutter/android/gradle.properties` to `-Xmx4G -XX:MaxMetaspaceSize=1G` for reliable builds on MacBook Air and CI runners.

## 4. Android Configuration
- **Application ID / Package:** `com.fileshare.app.client_flutter`
- **App Display Name:** `FileShare`
- **Version:** `1.0.0` (`versionCode = 1`)
- **Compile SDK:** `36`
- **Min SDK:** `24`
- **Target SDK:** `36`
- **Permissions (`AndroidManifest.xml`):**
  - `android.permission.INTERNET`
  - `android.permission.ACCESS_NETWORK_STATE`
  - `android.permission.ACCESS_WIFI_STATE`
  - `android.permission.CHANGE_WIFI_MULTICAST_STATE`
  - `android.permission.NEARBY_WIFI_DEVICES` (`neverForLocation`)

## 5. Build Status & Artifacts
- **Debug APK (`APK_OUTPUT/app-debug.apk`):** **Built cleanly** via `flutter build apk --debug`
  - **Size:** `196 MB` (`196M` on disk)
  - **SHA-256:** `0d56cf63c5c8409b3b2e70df4b34211f41e7a0de1122fbd61a10e20aaf4bf6ac`
- **Release APK (`app-release.apk`):** **Not produced locally on this Mac**
  - Local `flutter build apk --release` stalled in macOS `syspolicyd` / `XProtectService` during `gen_snapshot` AOT binary execution (`0:00.00` CPU before `_dyld_start`).
  - Furthermore, `apps/client_flutter/android/app/build.gradle.kts` currently sets `release` to use `signingConfigs.getByName("debug")`; a production Play Store release requires user-provided release keystore credentials (not invented here).
  - The `file_picker` `^13.4.1` fix also resolves the Android API 36 build error for the GitHub Actions Linux release runner (`Build Android APK & AppBundle` in `.github/workflows/release.yml`).

## 6. Testing Results
- **Flutter Static Analysis & Unit/Widget Tests:**
  - `flutter analyze`: `No issues found!`
  - `flutter test`: `21/21` tests passed
- **Live Android Emulator Verification (`fileshare_api35`, Pixel 6 `1080x2400`, Android 15 `arm64-v8a`):**
  - Installed `APK_OUTPUT/app-debug.apk` via `adb install -r` (`Success`)
  - Launched `com.fileshare.app.client_flutter/.MainActivity` (`Status: ok`, `LaunchState: COLD`, `TotalTime: 3180 ms`)
  - Verified running process (`pidof com.fileshare.app.client_flutter` -> `1981`) and Impeller OpenGLES initialization
  - Exercised navigation & visually inspected screenshots of **Home**, **Send**, **Receive**, **Nearby**, and **Settings** screens cleanly with zero `AndroidRuntime` crashes or Flutter exceptions in `adb logcat`.

## 7. Remaining Limitations / Next Steps
- **Android Studio GUI:** Not installed on this Mac (not required for CLI/CI builds).
- **Production Signing:** Before publishing `app-release.apk` or `.aab` to Google Play, generate/configure your own release keystore (`key.properties`) rather than using the default debug signing key.
- **Physical Phone Testing for Wi-Fi LAN Mode:** mDNS (`_fileshare._tcp`) peer-to-peer Wi-Fi transfer should be tested between two real devices on the same Wi-Fi network (emulator network is NAT-isolated from physical LAN).
