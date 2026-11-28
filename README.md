# LOL Translate

LOL Translate is a macOS app that translates Southeast Asian and Korean League of Legends in-game chat into English on your Mac. It reads the chat box with macOS `ScreenCaptureKit` and Apple Vision OCR, without cloud APIs or game memory injection.

<p align="center">
  <img src="docs/companion-window.png" alt="LOL Translate Companion Window" width="46%" />
  &nbsp;&nbsp;
  <img src="docs/settings.png" alt="LOL Translate SEA Languages Settings" width="49%" />
</p>

## How it works

1. `ScreenCaptureManager` attaches to `com.riotgames.LeagueofLegends.GameClient` and ignores `LeagueClientUx` and `RiotClient`. It reapplies the saved chat region when the window resizes and waits again after a match ends.
2. `FrameDiffer` skips frames whose pixels have not changed.
3. `ChatOCRService` runs Apple Vision `VNRecognizeTextRequest`, merges fragments into lines, and drops text clipped at the top or bottom edges of the region.
4. `ChatLineParser` strips timestamps and channel tags, then filters system announcements, pings, and short callouts such as `gg`, `ff15`, and `omw`.
5. `LineStabilizer` confirms each line across two consecutive frames to reject fading chat text.
6. `LineDeduplicator` drops scrolled lines and OCR jitter duplicates.
7. `SEALanguageDetector` identifies the language from Unicode scripts, slang word lists, and `NaturalLanguage`. It catches mixed English and Southeast Asian lines such as `testing 一下`, `mid gank 좀`, and `bantu dragon pls`.
8. `TranslationCache` checks a 500-entry LRU cache before calling the local backend for that language.
9. Translations appear in **Companion Window** for dual-monitor fullscreen play, or in the click-through **Floating Overlay** for single-monitor borderless play.

**Companion Window** holds up to 80 messages, pins above other windows, snaps to a second display, and copies a translation on click. `ResolutionROIStore` saves a separate chat region for each display resolution, such as `2560x1440` and `1920x1080`. The app follows macOS Light and Dark mode, with a manual override in **Display & Overlay**.

## Supported languages

Every backend translates into English on your Mac. When you enable Ollama and turn on **Use Ollama for ALL SEA languages**, Ollama handles all eight languages.

| Badge | Language | Primary backend | Fallback |
| :---: | :--- | :--- | :--- |
| `ZH` | Chinese (Simplified) | Apple Intelligence via `FoundationModels` | Apple Translation pack |
| `ZH-TW` | Chinese (Traditional) | Apple Intelligence via `FoundationModels` | Apple Translation pack |
| `VI` | Vietnamese | Apple Intelligence via `FoundationModels` | Apple Translation pack |
| `KR` | Korean | Apple Intelligence via `FoundationModels` | Apple Translation pack |
| `TH` | Thai | Apple Translation pack | None |
| `ID` | Indonesian | Apple Translation pack | None |
| `TL` | Tagalog and Filipino | `SEASlangGlossary`, then Argos Translate | Local Ollama |
| `MS` | Malay | Argos Translate | Local Ollama, then Apple Indonesian pack |

## Quick start

### Requirements

- macOS 15 or later. macOS 26 or later adds direct `TranslationSession` calls and Apple Intelligence via `FoundationModels`. macOS 26.4 or later adds low-latency Apple Translation mode.
- Xcode and Swift 6.
- Python 3.11 or 3.12 if you want offline Argos Translate models for Tagalog and Malay.

### Build and launch

Clone the repository, run the tests, build the app bundle, and open it.

```bash
git clone https://github.com/DarrenChanYuHao/lol-translate.git
cd lol-translate
swift test
./scripts/build_app.sh
open "build/LOL Translate.app"
```

`scripts/build_app.sh` signs `build/LOL Translate.app` with your local `Apple Development` certificate when one exists, so macOS keeps Screen Recording permission across rebuilds. Without that certificate, the script applies an ad-hoc signature.

### Install offline Tagalog and Malay models

Apple Translation does not include Tagalog or Malay packs. Run the Argos setup script to translate both offline on CPU.

```bash
./scripts/setup_argos.sh
```

The script creates a Python virtual environment at `~/Library/Application Support/InGameTranslate/argos-venv` and downloads the Tagalog to English and Malay to English models, about 100 MB each.

### First-time setup

1. Open **Settings** from the gear button in **Companion Window**, or from **Settings & SEA Language Packs…** in the menu bar.
2. In **SEA Languages**, download the Apple Translation packs for `VI`, `TH`, `ID`, `ZH`, `ZH-TW`, and `KR`.
3. In **Capture**, grant Screen Recording access under **System Settings**, **Privacy & Security**, **Screen & System Audio Recording**.
4. Click **Calibrate Chat Box…** and drag a box over the League of Legends chat area.
5. In **Display & Overlay**, choose **Companion Window (2nd Monitor / Fullscreen)** for two monitors. For one monitor, set League to Borderless Windowed and choose **Floating Overlay (Same Screen)**.
6. In **Test Bench**, send the built-in samples to verify your active backends.

## Development and packaging

Run these commands from the repository root to test or package a release.

```bash
# Run all 25 unit tests across 6 suites
swift test

# Build a release app bundle
./scripts/build_app.sh release

# Package release .dmg and .zip archives in build/dist/
./scripts/package_dmg.sh
```

## Project structure

Generated from `find Sources Resources scripts Tests -maxdepth 3 | sort`.

```text
Sources/
├── InGameTranslateCore/          # Pure Swift library
│   ├── Capture/                  # FrameDiffer, LeagueWindowMatcher
│   ├── Models/                   # ChatMessage, NormalizedRect, ResolutionROIStore, SEALanguage
│   ├── Parser/                   # ChatLineParser, LineDeduplicator, LineStabilizer
│   └── Translation/              # SEALanguageDetector, SEASlangGlossary, TranslationCache
└── InGameTranslate/              # macOS AppKit and SwiftUI app target
    ├── App/                      # InGameTranslateApp, TranslationPipelineCoordinator
    ├── Capture/                  # DisplayManager, ScreenCaptureManager
    ├── OCR/                      # ChatOCRService, ImagePreprocessor
    ├── Settings/                 # AppSettings
    ├── Translation/              # AppleTranslationService, ArgosTranslator, FoundationModelsTranslator, OllamaTranslator
    └── UI/                       # ChatOverlayView, CompanionWindowController, OverlayPanelController, ROICalibrationWindow, SettingsView, SettingsWindowController
Resources/
├── AppIcon.icns
├── InGameTranslate.entitlements
├── Info.plist
└── argos_worker.py               # Persistent CTranslate2 and SentencePiece worker
scripts/
├── build_app.sh                  # Builds and signs build/LOL Translate.app
├── package_dmg.sh                # Packages release .dmg and .zip in build/dist/
└── setup_argos.sh                # Installs offline Argos tl and ms models
Tests/
└── InGameTranslateCoreTests/     # 25 Swift Testing unit tests in 6 suites
```

## License

MIT
