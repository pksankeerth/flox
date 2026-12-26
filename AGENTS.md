# FLOX Development & Multi-Platform Release Rules

1. **One-Task Isolation:**
   - Resolve bugs or implement enhancements strictly ONE AT A TIME.
   - Never modify unrelated modules or move to the next task until the current change is tested and confirmed.
   - Always read target files from disk before editing.
   - On Windows, run `cmd /c flutter analyze --no-pub --no-fatal-infos > analyze.log 2>&1` (with `BypassSandbox: true`) before pushing to verify zero errors/warnings, then delete `analyze.log`; skip `flutter test` locally on Windows (let GitHub Actions run tests and builds on push).

2. **Mandatory Version Bump Policy (Every Change):**
   - Every single bug fix, enhancement, or update MUST increment the app version (`MAJOR.MINOR.PATCH+BUILD`):
     - **Bug fix / Polish (`PATCH` 0–25):** Increment `PATCH` + `BUILD` (e.g., `1.6.1+108` -> `1.6.2+109` -> ... -> `1.6.25+132`). Once `PATCH` reaches `25`, roll over to the next `MINOR` (`1.7.0+133`, resetting `PATCH` to `0`) while continuing to increment `BUILD`.
     - **Enhancement / Feature:** Increment `MINOR` (reset `PATCH` to `0`) + `BUILD` (e.g., `1.6.1+108` -> `1.7.0+109`).
     - **Major update:** Increment `MAJOR` (reset `MINOR.PATCH` to `0.0`) + `BUILD` (e.g., `1.7.0+109` -> `2.0.0+110`).
   - Keep all 5 version references strictly synchronized on every bump so every platform reflects the new version:
     1. `pubspec.yaml` (`version:`)
     2. `lib/changelog_data.dart` (add a clear entry describing the fix/update)
     3. The `About` screen / version constants (`lib/flox_version_service.dart`)
     4. `version.json` (used by the cross-platform OTA updater on Android, Web, and Windows)
     5. `web/version.json` (synced into `build/web/version.json` for Web & CI builds)

3. **Multi-Platform Build & OTA Update Rollout (Android, Web, Windows):**
   - Whenever a bug fix or feature is completed, ensure the updated version is built and pushed to all active platforms (currently **Android / Fire TV** and **Web**, plus **Windows** when applicable):
     - **Web (`build/web`):** Rebuild the web bundle (`flutter build web`) and ensure `version.json` and web assets are updated/deployed so web users receive the new version immediately.
     - **Android / Fire TV (`192.168.88.4:5555`):** Build the updated Android APK (`flutter build apk`) and update `version.json` so the in-app startup OTA updater detects the new release. When running on the local Windows host, deploy non-destructively via `adb install -r` (never run continuous `logcat` commands that hang sessions).
     - **Windows:** Keep Windows build targets compatible so desktop builds reflect the same version.

4. **Safe-Release & Rollback Policy:**
   - Tag every user-verified release as `baseline-vX.Y.Z+N` (and keep a local backup APK in `D:\flox_backups\`) before starting new work.
   - Deliver new features in small incremental waves rather than large rewrites.
   - Leave verified modules (Firebase Cloud Sync, My Media `2:3` grid & Discovery filters, Settings modal focus trap, and startup update banner `Later` button) untouched unless explicitly targeted.
   - Wrap shell commands with `cmd /c` on Windows, run `cmd /c flutter analyze --no-pub --no-fatal-infos > analyze.log 2>&1` to verify zero errors/warnings (and delete `analyze.log`), skip `flutter test` locally, and push to `origin/main` so GitHub Actions runs tests and builds.
   - If a release fails verification, restore cleanly with `git revert --no-commit <last_good_tag>..HEAD` and bump the version forward so GitHub Releases stays monotonic.

5. **Official Brand Identity Rule:**
   - Official public app name is **OmiaTV** (domain: omiahub.com / https://tv.omiahub.com). Do NOT revert user-facing UI text, anti-scam notices, Android/Web titles, or GitHub Release names back to FLOX or FloxTV.

6. **No Third-Party App Names Rule:**
   - Do NOT reference third-party app names anywhere in user-facing UI, copy, changelog entries, or documentation.

## Immutable UI Standard: Top-First D-Pad Focus & `#00D4FF` Cursor (Never Remove or Override)
Whenever creating, editing, refactoring, or modifying ANY screen, tab, modal, dialog, dropdown, or form in OmiaTV:
1. **Top-First Landing (Mandatory):** Initial D-pad focus must ALWAYS land on the **top-most, left-most primary interactive control** (requested via `WidgetsBinding.instance.addPostFrameCallback((_) => firstFocusNode.requestFocus())`). NEVER leave `autofocus: true` on bottom submit/action buttons (`Add Playlist`, `Sign In & Pull`, `Save`, `Close`, etc.).
2. **High-Contrast Aurora Cyan Cursor (`#00D4FF`):**
   - **Buttons, Tabs, Sidebar/Rail Items, Topic Pills & Header Actions:** Solid Aurora Cyan (`#00D4FF`) inner pill with **double-ring halo** (`2.5px` `#050B14` dark navy gap + `2px` solid `#00D4FF` outer ring + soft `#00D4FF` glow), and **mandatory inverted dark navy/black content (`#06121E`, `FontWeight.w700`)** enforced via `DefaultTextStyle.merge` + `IconTheme.merge` with **no hardcoded `Colors.white` / light text inside focusable labels** when focused.
   - **Poster Cards & Large Media Tiles:** Keep artwork visible (no solid fill over posters) with a **`3.5px` solid `#00D4FF` border**, bright outer glow, and `1.04` scale lift.
   - **Unfocused State:** Subdued dark surface, muted thin border, and light text so only **one** bright glowing control draws the eye at a time.
3. **Deterministic Directional Traversal:** Wrap multi-section screens and modals in `FocusTraversalGroup(policy: OrderedTraversalPolicy())` with explicit `NumericFocusOrder` so **Up / Down / Left / Right** follow visual reading order cleanly, `Scrollable.ensureVisible(...)` keeps focused items in view, and **Back** closes dialogs/restores focus without trapping.
4. **No Regressions Allowed:** No screen update, feature addition, or bug fix may weaken, remove, or bypass these three rules.


