# LOL Translate

LOL Translate is a macOS app that translates Southeast Asian and Korean League of Legends in-game chat into English on your Mac. It reads the chat box with macOS `ScreenCaptureKit` and Apple Vision OCR, without cloud APIs or game memory injection.

<p align="center">
  <img src="docs/companion-window.png" alt="LOL Translate Companion Window" width="42%" />
  &nbsp;&nbsp;
  <img src="docs/settings.png" alt="LOL Translate Languages Settings" width="54%" />
</p>
<p align="center">
  <img src="docs/display-settings.png" alt="LOL Translate Display and Overlay Color Settings" width="54%" />
  &nbsp;&nbsp;
  <img src="docs/floating-overlay.png" alt="LOL Translate Floating Overlay HUD" width="42%" />
</p>

## How it works

1. `CaptureSessionController` and `ScreenCaptureManager` attach to `com.riotgames.LeagueofLegends.GameClient` and ignore `LeagueClientUx` and `RiotClient`. They reapply the saved chat region when the window resizes and wait again after a match ends.
2. `FrameOCRProcessor` runs `FrameDiffer`, optional `ImagePreprocessor` contrast scaling, `ChatOCRService` Vision OCR, `ChatLineParser`, and two-frame `LineStabilizer` confirmation off the main thread.
3. `LineDeduplicator` drops scrolled lines and OCR jitter duplicates.
4. `SEALanguageDetector` identifies the language from `ScriptClassifier`, slang word lists, and `NaturalLanguage`. It catches mixed English and Southeast Asian lines such as `testing 一下`, `mid gank 좀`, and `bantu dragon pls`.
5. `TranslationRouter` selects one local backend per language for both translation execution and Settings status badges. `LoLTerminologyGlossary` feeds native `HY-MT1.5` terminology intervention and recent chat context on Chinese, verified MOBA term normalization on non-Chinese MLX inputs, and inline glossaries on instruction models. `TranslationValidator` filters bad outputs before `TranslationCache` stores them.
6. Translations appear in **Companion Window** for dual-monitor fullscreen play, or in the click-through **Floating Overlay** for single-monitor borderless play.

**Companion Window** holds up to 80 messages, pins above other windows, snaps to a second display, and copies a translation on click. **Floating Overlay** supports custom background color, text color, and 0 to 95 percent opacity with a live preview in **Display**. `ResolutionROIStore` saves a separate chat region for each display resolution, such as `2560x1440` and `1920x1080`. The app follows macOS Light and Dark mode, with a manual override in **Display**.

## Supported languages

Every backend translates into English on your Mac. When you install Apple MLX and turn on **Use Apple MLX for all languages**, MLX handles all eight languages.

| Badge | Language | Primary backend | Fallback |
| :---: | :--- | :--- | :--- |
| `ZH` | Chinese (Simplified) | Apple Intelligence via `FoundationModels` | Apple Translation pack |
| `ZH-TW` | Chinese (Traditional) | Apple Intelligence via `FoundationModels` | Apple Translation pack |
| `VI` | Vietnamese | Apple Intelligence via `FoundationModels` | Apple Translation pack |
| `KR` | Korean | Apple Intelligence via `FoundationModels` | Apple Translation pack |
| `TH` | Thai | Apple Translation pack | None |
| `ID` | Indonesian | Apple Translation pack | None |
| `TL` | Tagalog and Filipino | `SEASlangGlossary`, then Apple MLX | None |
| `MS` | Malay | Apple MLX | Apple Indonesian pack |

## Quick start

### Requirements

- macOS 15 or later. macOS 26 or later adds direct `TranslationSession` calls and Apple Intelligence via `FoundationModels`. macOS 26.4 or later adds low-latency Apple Translation mode.
- Apple Silicon Mac for local Apple MLX translation.
- Xcode and Swift 6.
- Python 3.11 or 3.12 if you want offline Apple MLX models for Tagalog, Malay, or all languages.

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

### Install offline Apple MLX models

Apple Translation does not include Tagalog or Malay packs. Run the MLX setup script to install `mlx-lm` and pre-download the default 4-bit translation model (`mlx-community/HY-MT1.5-1.8B-4bit`, about 1.0 GB).

```bash
./scripts/setup_mlx.sh
```

The script creates a Python virtual environment at `~/Library/Application Support/InGameTranslate/mlx-venv`. You can switch between `HY-MT1.5 1.8B`, `Qwen2.5 3B`, and `TranslateGemma 4B` in **Settings**, **Languages**.

### First-time setup

1. Open **Settings** from the gear button in **Companion Window**, or from **Settings & SEA Language Packs…** in the menu bar.
2. In **Languages**, download the Apple Translation packs for `VI`, `TH`, `ID`, `ZH`, `ZH-TW`, and `KR`.
3. In **Capture**, grant Screen Recording access under **System Settings**, **Privacy & Security**, **Screen & System Audio Recording**.
4. Click **Calibrate Chat Box…** and drag a box over the League of Legends chat area.
5. In **Display**, choose **Companion Window** for two monitors. For one monitor, set League to Borderless Windowed and choose **Floating Overlay** to customize HUD background color, text color, and opacity.
6. In **Test Bench**, send the built-in samples to verify your active backends.

## Development and packaging

Run these commands from the repository root to test or package a release.

```bash
# Run all 32 unit tests across 8 suites
swift test

# Benchmark local Apple MLX prompts across all 8 languages
./scripts/benchmark_mlx_prompts.py

# Build a release app bundle
./scripts/build_app.sh release

# Package release .dmg and .zip archives in build/dist/
./scripts/package_dmg.sh
```

## Project structure

Generated from `find Sources Resources scripts Tests -maxdepth 4 | sort`.

```text
Sources/
├── InGameTranslateCore/          # Pure Swift library
│   ├── Capture/                  # FrameDiffer, LeagueWindowMatcher
│   ├── Models/                   # ChatMessage, NormalizedRect, ResolutionROIStore, SEALanguage
│   ├── Parser/                   # ChatLineParser, LineDeduplicator, LineStabilizer
│   └── Translation/              # LoLTerminologyGlossary, ScriptClassifier, SEALanguageDetector, SEASlangGlossary, TranslationCache, TranslationRouter
└── InGameTranslate/              # macOS AppKit and SwiftUI app target
    ├── App/                      # InGameTranslateApp, TranslationPipelineCoordinator
    ├── Capture/                  # CaptureSessionController, DisplayManager, ScreenCaptureManager
    ├── OCR/                      # ChatOCRService, FrameOCRProcessor, ImagePreprocessor
    ├── Settings/                 # AppSettings
    ├── Translation/              # AppleTranslationService, FoundationModelsTranslator, MLXTranslator, TranslationEngine
    └── UI/                       # ChatFeedComponents, ChatOverlayView, CompanionWindowController, DesignSystem, OverlayPanelController, ROICalibrationWindow, Settings/, SettingsView, SettingsWindowController
Resources/
├── AppIcon.icns
├── InGameTranslate.entitlements
├── Info.plist
└── mlx_worker.py                 # Persistent Apple MLX JSON-lines worker
scripts/
├── benchmark_mlx_prompts.py      # Benchmarks local MLX prompt quality and latency
├── build_app.sh                  # Builds and signs build/LOL Translate.app
├── package_dmg.sh                # Packages release .dmg and .zip in build/dist/
└── setup_mlx.sh                  # Installs mlx-lm venv and default 4-bit MLX model
Tests/
└── InGameTranslateCoreTests/     # 32 Swift Testing unit tests in 8 suites
```

## License

MIT
