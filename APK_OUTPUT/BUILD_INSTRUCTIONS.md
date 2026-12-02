# FileShare Android APK — Install, Run & Build Instructions

## 1. Installing `app-debug.apk` on an Android Phone
1. Copy `APK_OUTPUT/app-debug.apk` to your Android phone (or install directly over USB with `adb install -r APK_OUTPUT/app-debug.apk`).
2. On your Android phone, open the `.apk` file and allow **Install unknown apps** when prompted.
3. Open **FileShare** from your app drawer.

## 2. Using the App (Cloud & Nearby LAN)
- **Nearby LAN Transfers (Same Wi-Fi, No Server Needed):**
  1. Open FileShare on two devices connected to the same Wi-Fi network.
  2. Go to the **Nearby** tab and tap **Start Scan** on both devices.
  3. Select the target device, pick files in **Send**, and approve the incoming prompt on the receiver.
- **Cloud Transfers (Across Different Networks):**
  1. Ensure the backend stack is running (`docker compose up -d` locally, or deployed to a public HTTPS VPS via `docs/deployment.md`).
  2. In the Android app, open **Settings -> Backend Server URL**, enter your reachable backend URL (e.g., `http://192.168.1.x:8000` on your Wi-Fi or `https://share.yourdomain.com` in production; over USB emulator/device with `adb reverse tcp:8000 tcp:8000`, `http://localhost:8000` also works), and tap **Save URL**.
  3. Queue files in **Send**, share the generated **Short Code**, **QR Code**, or **Link**, and open it on the receiver's **Receive** tab.

## 3. Rebuilding Locally on macOS
```bash
export JAVA_HOME=/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home
export ANDROID_HOME=/opt/homebrew/share/android-commandlinetools
export PATH="$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$PATH"

cd apps/client_flutter
flutter analyze
flutter test
flutter build apk --debug
cp build/app/outputs/flutter-apk/app-release.apk ../../APK_OUTPUT/ # after configuring release keystore
```

## 4. Configuring Production Signing for Google Play / Public Release
1. Generate a private upload keystore (keep passwords private and never commit `.jks` or `key.properties` to Git):
   ```bash
   keytool -genkey -v -keystore ~/upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
2. Follow Flutter's official signing guide to reference `key.properties` inside `apps/client_flutter/android/app/build.gradle.kts`, then build:
   ```bash
   flutter build apk --release --dart-define=API_BASE_URL=https://share.yourdomain.com
   flutter build appbundle --release --dart-define=API_BASE_URL=https://share.yourdomain.com
   ```
3. You can also let GitHub Actions build **Android (`.apk`/`.aab`), Windows, Linux, and macOS** packages automatically via `.github/workflows/release.yml`.
