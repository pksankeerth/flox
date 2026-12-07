# FLOX Development & Multi-Platform Release Rules

1. **One-Task Isolation:**
   - Resolve bugs or implement enhancements strictly ONE AT A TIME.
   - Never modify unrelated modules or move to the next task until the current change is tested and confirmed.
   - Always read target files from disk before editing and run `flutter analyze` before finishing.

2. **Mandatory Version Bump Policy (Every Change):**
   - Every single bug fix, enhancement, or update MUST increment the app version (`MAJOR.MINOR.PATCH+BUILD`):
     - **Bug fix:** Increment `PATCH` + `BUILD` (e.g., `1.1.2+13` -> `1.1.3+14`).
     - **Enhancement / Feature:** Increment `MINOR` (reset `PATCH` to `0`) + `BUILD` (e.g., `1.1.3+14` -> `1.2.0+15`).
     - **Major update:** Increment `MAJOR` (reset `MINOR.PATCH` to `0.0`) + `BUILD` (e.g., `1.2.0+15` -> `2.0.0+16`).
   - Keep all 4 version references strictly synchronized on every bump so every platform reflects the new version:
     1. `pubspec.yaml` (`version:`)
     2. `lib/changelog_data.dart` (add a clear entry describing the fix/update)
     3. The `About` screen / version constants
     4. `version.json` (used by the cross-platform OTA updater on Android, Web, and Windows)

3. **Multi-Platform Build & OTA Update Rollout (Android, Web, Windows):**
   - Whenever a bug fix or feature is completed, ensure the updated version is built and pushed to all active platforms (currently **Android / Fire TV** and **Web**, plus **Windows** when applicable):
     - **Web (`build/web`):** Rebuild the web bundle (`flutter build web`) and ensure `version.json` and web assets are updated/deployed so web users receive the new version immediately.
     - **Android / Fire TV (`192.168.88.4:5555`):** Build the updated Android APK (`flutter build apk`) and update `version.json` so the in-app startup OTA updater detects the new release. When running on the local Windows host, deploy non-destructively via `adb install -r` (never run continuous `logcat` commands that hang sessions).
     - **Windows:** Keep Windows build targets compatible so desktop builds reflect the same version.
