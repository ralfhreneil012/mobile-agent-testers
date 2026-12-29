# Mobile Agent Testers — Multi-Project Scale & UI Testing Guide

Central Hub Workspace: `D:\Rap\mobile-agent-testers`  
GitHub Runner Repo: `https://github.com/ralfhreneil012/mobile-agent-testers`

> **Zero Changes Needed in Your App Repos:** One single hub (`D:\Rap\mobile-agent-testers`) tests **EzyPAS**, **EzyPOS**, **EzyBOH**, **KwikPOS Lite**, **KwikPOS Connect**, and any future mobile or web project. Every APK, build log, screenshot, and bug report is encrypted on GitHub Actions using your local RSA-4096 key (`C:\Users\User\.mobile-agent-testers\ralfhreneil012_mobile-agent-testers.pem`) so only your PC can decrypt them.

---

## 1. Daily Commands Cheat Sheet

Always run commands from `D:\Rap\mobile-agent-testers` (works in **PowerShell** and **Command Prompt**):

```powershell
cd D:\Rap\mobile-agent-testers

# 1. List all registered projects and scale presets
.\run-scale-test.cmd -List

# 2. Preview the exact GitHub workflow command without triggering a cloud run
.\run-scale-test.cmd -Project ezypas -DryRun

# 3. Trigger a fast 3-device Android scale audit (~12–18 min)
.\run-scale-test.cmd -Project ezypas

# 4. Watch live job progress in your terminal
gh run watch -R ralfhreneil012/mobile-agent-testers

# 5. Download, decrypt screenshots/reports, generate SUMMARY.md & open the visual map
.\collect-run.cmd -Dashboard

# 6. (If a build ever fails) Decrypt & inspect the last 60 lines of build-android.log
.\collect-run.cmd -BuildLog
```

---

## 2. Testing Your Registered Projects (`projects.json`)

| Project Key | GitHub Repo (`ref`) | Android `app_id` | Recommended Command |
| :--- | :--- | :--- | :--- |
| `ezypas` | `ralfhreneil012/ezypas` (`master`) | `com.example.ezypas` | `.\run-scale-test.cmd -Project ezypas -SyncDotEnvFromProject` |
| `ezypos` | `ralfhreneil012/ezypos` (`main`) | `com.ezypos.app` | `.\run-scale-test.cmd -Project ezypos -Preset scale-android -SyncDotEnvFromProject` |
| `ezyboh` | `ralfhreneil012/ezyboh` (`main`) | `com.example.ezyboh` | `.\run-scale-test.cmd -Project ezyboh -Preset scale-android -SyncDotEnvFromProject` |
| `kwikpos_lite` | `oct-ph/kwikpos_lite` (`master`) | `com.oneclicktech.kwikpos_lite` | Use `-ApkUrl` (or set an `oct-ph` read-only `SOURCE_REPO_TOKEN`) |
| `kwikpos_connect` | `oct-ph/kwikpos_connect` (`Desktop-Fix`) | `com.example.kwikpos_connect` | Use `-ApkUrl` (or set an `oct-ph` read-only `SOURCE_REPO_TOKEN`) |

> **Tip (`-SyncDotEnvFromProject`):** Whenever switching from one project to another (e.g. `ezypas` -> `ezyboh`), pass `-SyncDotEnvFromProject` once so `APP_DOTENV` in GitHub Secrets matches that app's Cloud `.env`.

---

## 3. Testing Any Other / Future Project

- **Any GitHub Repo:**
  ```powershell
  .\run-scale-test.cmd -Repo "ralfhreneil012/my-new-app" -Ref "main" -AppId "com.company.mynewapp"
  ```
- **Any Prebuilt APK URL (Cloudflare R2, GitHub Release, etc.):**
  ```powershell
  .\run-scale-test.cmd -ApkUrl "https://your-r2-domain/App-1.0.0.apk" -AppId "com.ezypos.app"
  ```
  *(Note: Cloud emulators are `x86_64`; `flutter build apk --debug --target-platform android-x64` builds an x64 debug APK with visible overflow stripes.)*
- **Any Mobile Website / Web Portal:**
  ```powershell
  .\run-scale-test.cmd -WebUrl "https://your-portal.example.com" -WebPersonas "tom,amelie,lena,arjun"
  ```
- **Register Permanently:** Add an entry under `"projects"` in `projects.json`.

---

## 4. Scale Presets & Viewport Personas

| Preset (`-Preset`) | Android Personas | iOS Personas | Purpose |
| :--- | :--- | :--- | :--- |
| `scale-quick` *(default)* | `pos_compact,pos_compact_large,grace` | `none` | `360x640` (1.0x), `360x640` (1.35x dark), Pixel 7 (`200%` max font). |
| `scale-android` | `pos_compact,pos_compact_large,anna,grace,lucia,tablet_scale` | `none` | Full 6-device Android viewport & text-scale matrix up to `pixel_tablet`. |
| `scale-cross-platform` | `pos_compact,pos_compact_large,grace,tablet_scale` | `sven,jonas,minjun` | Android + iOS (iPhone SE max accessibility text & iPads). |
| `explore-default` | `pos_compact,anna,malik,grace` | `none` | General new-user exploratory bug hunt (`AGENT_BRIEF.md`). |

Custom Android viewport formula in `personas.json`: `dp = (px * 160) / density` (e.g., `"screen_size": "720x1280", "density": 320` -> exact `360x640` dp). Commit and `git push` after editing `personas.json` or `briefs/`.

---

## 5. Sandbox Login Accounts (`TEST_ACCOUNT`)

Never pass a production super-admin account! Use a read-only or sandbox QA account:
```powershell
"Email: qa-viewer@example.com`nPassword: TestOnly123!`nNote: Read-only QA operator. Do not delete or revoke records." | gh secret set TEST_ACCOUNT -R ralfhreneil012/mobile-agent-testers
```

---

## 6. Switching AI Models

- **Gemini CLI:** `-Model gemini` (auto-selected when `GEMINI_API_KEY` is set) or `-Model "gemini:gemini-2.5-flash"`
- **Claude / Anthropic:** `-Model sonnet` or `-Model haiku`
- **OpenAI Codex:** `-Model codex`
- **OpenRouter / OpenCode:** `-Model "opencode:openrouter/google/gemini-2.5-flash"`

Re-run `.\setup-hub.cmd` anytime to add or rotate provider keys.
