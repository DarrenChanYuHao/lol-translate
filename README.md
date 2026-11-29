<div align="center">
  <img src="docs/app-icon.png" alt="LOL Translate app icon" width="112" height="112" />
  <h1>LOL Translate</h1>
  <p>On-device macOS translator for Southeast Asian and Korean League of Legends in-game chat.</p>

  <p>
    <a href="https://github.com/DarrenChanYuHao/lol-translate/releases/latest">
      <img src="https://img.shields.io/github/v/release/DarrenChanYuHao/lol-translate?style=flat-square&label=release&color=2ea44f" alt="Latest release" />
    </a>
    <img src="https://img.shields.io/badge/macOS-15%2B-0071e3?style=flat-square" alt="macOS 15 or later" />
    <img src="https://img.shields.io/badge/Apple%20Silicon-MLX%20Ready-111111?style=flat-square" alt="Apple Silicon MLX ready" />
    <img src="https://img.shields.io/badge/Swift-6-f05138?style=flat-square" alt="Swift 6" />
    <a href="LICENSE">
      <img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT License" />
    </a>
  </p>

  <p>
    <a href="#install">Install</a>
    ·
    <a href="#features">Features</a>
    ·
    <a href="#supported-languages">Languages</a>
    ·
    <a href="#benchmarks">Benchmarks</a>
    ·
    <a href="#architecture">Architecture</a>
    ·
    <a href="#build-from-source">Build from source</a>
  </p>
</div>

<br />

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/companion-window.png" />
    <source media="(prefers-color-scheme: light)" srcset="docs/companion-window-light.png" />
    <img src="docs/companion-window.png" alt="LOL Translate Companion Window" width="41%" />
  </picture>
  &nbsp;&nbsp;
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/settings.png" />
    <source media="(prefers-color-scheme: light)" srcset="docs/settings-light.png" />
    <img src="docs/settings.png" alt="LOL Translate Settings window" width="55%" />
  </picture>
</p>

<details>
  <summary>View Floating Overlay HUD and Display customization screenshots</summary>
  <br />
  <p align="center">
    <img src="docs/display-settings.png" alt="Display settings and live overlay color preview" width="55%" />
    &nbsp;&nbsp;
    <img src="docs/floating-overlay.png" alt="Floating Overlay HUD" width="41%" />
  </p>
</details>

> [!NOTE]
> LOL Translate reads only rendered pixels through macOS `ScreenCaptureKit` and Apple Vision OCR. It does not attach to game memory, inject libraries, modify game files, or send chat text to external servers.

## Features

- **Automatic match attachment.** Attaches directly to `com.riotgames.LeagueofLegends.GameClient` while ignoring the Riot launcher and `LeagueClientUx` lobby. Stays attached across Alt-Tab and Space switches, recovers stalled capture streams after loading screens, and stores a separate chat region per display resolution.
- **Two display modes.** Use **Companion Window** on a second monitor for fullscreen play with an 80-message scrollable feed, click-to-copy rows, and always-on-top pinning. Use **Floating Overlay** on a single monitor for a click-through HUD with custom background color, text color, and 0 to 95 percent opacity.
- **Fast on-device language detection.** Uses deterministic Unicode checks for Hangul, Thai, Han, and accented Vietnamese, paired with a 320 KB quantized character n-gram classifier that separates English, Tagalog, Indonesian, Malay, and unaccented Vietnamese in 2.56 microseconds per line.
- **Game-aware local translation.** Routes each language to Apple Intelligence, Apple Translation packs, or Apple MLX models `HY-MT1.5 1.8B`, `Qwen2.5 3B`, and `TranslateGemma 4B`. Applies League terminology hints, Tagalog contraction normalization, and recent chat context so game callouts translate accurately instead of literally.
- **Noise and duplicate filtering.** Strips Riot system announcements, role quests, pings, and standalone champion names before translation. Combines two-frame stabilization, horizontal OCR overlap removal, and append-only chat slot tracking so fading lines and reopened chat boxes do not trigger duplicate rows.

## Supported languages

Every backend translates into English on your Mac. Turn on **Use Apple MLX for all languages** in **Settings**, **Languages** to route all eight languages through Apple MLX.

| Badge | Language | Primary backend | Fallback |
| :---: | :--- | :--- | :--- |
| `ZH` | Chinese (Simplified) | Apple Intelligence via `FoundationModels` | Apple Translation pack, then Apple MLX |
| `ZH-TW` | Chinese (Traditional) | Apple Intelligence via `FoundationModels` | Apple Translation pack, then Apple MLX |
| `VI` | Vietnamese | Apple Intelligence via `FoundationModels` | Apple Translation pack, then Apple MLX |
| `KR` | Korean | Apple Intelligence via `FoundationModels` | Apple Translation pack, then Apple MLX |
| `TH` | Thai | Apple Translation pack | None |
| `ID` | Indonesian | Apple Translation pack | None |
| `TL` | Tagalog and Filipino | `SEASlangGlossary`, then Apple MLX | None |
| `MS` | Malay | Apple MLX | Apple Indonesian pack |

## Install

### Requirements

- macOS 15 or later. macOS 26 or later enables direct `TranslationSession` calls and Apple Intelligence via `FoundationModels`. macOS 26.4 or later enables low-latency Apple Translation mode.
- Apple Silicon Mac for local Apple MLX translation.
- Python 3.11 or 3.12 if you install optional Apple MLX models for Tagalog, Malay, or all languages.

### Download the app

1. Download `LOL-Translate-0.1.0-macOS-arm64.dmg` from the [latest GitHub Release](https://github.com/DarrenChanYuHao/lol-translate/releases/latest).
2. Open the disk image and drag **LOL Translate** into **Applications**.
3. Open **LOL Translate** from **Applications**.

### Optional Apple MLX setup

Apple Translation does not include Tagalog or Malay language packs. To enable offline Tagalog, Malay, or MLX-for-all translation, clone the repository and run the setup script. It installs `mlx-lm` into `~/Library/Application Support/InGameTranslate/mlx-venv` and downloads the default 1.0 GB 4-bit model `mlx-community/HY-MT1.5-1.8B-4bit`.

```bash
./scripts/setup_mlx.sh
```

Switch between `HY-MT1.5 1.8B`, `Qwen2.5 3B`, and `TranslateGemma 4B` in **Settings**, **Languages**.

### First-time setup

1. Open **Settings** from the gear button in **Companion Window** or from **Settings & SEA Language Packs...** in the menu bar.
2. In **Languages**, download the Apple Translation packs for `VI`, `TH`, `ID`, `ZH`, `ZH-TW`, and `KR`.
3. In **Capture**, grant Screen Recording permission in **System Settings**, **Privacy & Security**, **Screen & System Audio Recording**.
4. Click **Calibrate Chat Box...** and drag a box around the League of Legends chat area.
5. In **Display**, select **Companion Window** for dual monitors, or set League to Borderless Windowed and select **Floating Overlay** for a single monitor.
6. In **Test Bench**, run the sample lines to verify each active backend.

## Benchmarks

### Latin language classifier

`LatinLanguageClassifier` replaces the earlier wordlist and `NLLanguageRecognizer` path with a 320.1 KB quantized Int8 logistic classifier over hashed character 2 to 5 grams, word unigrams, and word bigrams. Measured with `swift run -c release LIDBenchmark` on a 10-core Apple Silicon Mac across 7 interleaved A/B runs on 5,150 short Latin lines per run:

| Dataset | Detector | 5-class accuracy | Macro F1 | SEA vs English routing | English false positives | SEA dropped |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: |
| Held-out LoL chat, 150 lines | Legacy wordlists + `NaturalLanguage` | 82.67% | 0.7973 | 96.00% | 0.00% | 5.45% |
| Held-out LoL chat, 150 lines | `LatinLanguageClassifier` Int8 | 94.67% | 0.9422 | 100.00% | 0.00% | 0.00% |
| Held-out Tatoeba 2 to 5 words, 5,000 lines | Legacy wordlists + `NaturalLanguage` | 55.10% | 0.5795 | 73.14% | 0.10% | 33.55% |
| Held-out Tatoeba 2 to 5 words, 5,000 lines | `LatinLanguageClassifier` Int8 | 91.38% | 0.9139 | 99.70% | 0.30% | 0.30% |
| Held-out Tatoeba full sentences, 7,101 lines | Legacy wordlists + `NaturalLanguage` | 66.09% | 0.6612 | 86.57% | 0.00% | 17.03% |
| Held-out Tatoeba full sentences, 7,101 lines | `LatinLanguageClassifier` Int8 | 95.16% | 0.9458 | 99.94% | 0.00% | 0.07% |

- **Per-line latency.** Median dropped from 228.15 microseconds to 2.56 microseconds per line, an 89.1x speedup at 390,426 lines per second with a 0.035 ms cold model load.
- **Local MLX translation latency.** Warm median is 214 ms per line on `mlx-community/HY-MT1.5-1.8B-4bit`, measured with `./scripts/benchmark_mlx_prompts.py`.

## Architecture

```mermaid
flowchart LR
    A["ScreenCaptureKit"] --> B["FrameDiffer and Vision OCR"]
    B --> C["ChatLineParser and LineStabilizer"]
    C --> D["LineDeduplicator"]
    D --> E["SEALanguageDetector"]
    E --> F["TranslationRouter"]
    F --> G["Apple AI, Apple Packs, or MLX"]
    G --> H["TranslationValidator and Cache"]
    H --> I["Companion Window or Floating Overlay"]
```

1. **Capture.** `CaptureSessionController` and `ScreenCaptureManager` attach to `GameClient` via `LeagueWindowMatcher`, monitor stream frame health, and reattach if macOS stalls the stream during a loading-screen transition.
2. **OCR and stabilization.** `FrameOCRProcessor` runs `FrameDiffer`, optional `ImagePreprocessor` contrast scaling, `ChatOCRService` Vision OCR with horizontal overlap removal, `ChatLineParser`, and two-frame `LineStabilizer` confirmation off the main thread.
3. **Deduplication.** `LineDeduplicator` tracks normalized message history and append-only chat slots keyed by the preceding row, blocking both scrolled duplicates and multi-character OCR fade glitches.
4. **Language detection.** `SEALanguageDetector` identifies Korean, Thai, Chinese, and accented Vietnamese from Unicode scalars, skips universal gaming shorthand and champion names, and classifies remaining Latin text with `LatinLanguageClassifier`.
5. **Translation and display.** `TranslationRouter` picks one local backend per language, `LoLTerminologyGlossary` injects MOBA terminology hints, `TranslationValidator` rejects bad outputs, and `TranslationPipelineCoordinator` publishes validated rows to **Companion Window** or **Floating Overlay**.

## Build from source

Building from source requires Xcode and Swift 6 on macOS 15 or later.

```bash
git clone https://github.com/DarrenChanYuHao/lol-translate.git
cd lol-translate
swift test
./scripts/build_app.sh
open "build/LOL Translate.app"
```

`scripts/build_app.sh` signs `build/LOL Translate.app` with your local `Apple Development` certificate when one is present so macOS preserves Screen Recording permission across rebuilds. Otherwise it applies an ad-hoc signature.

### Useful development commands

```bash
# Run all 34 unit tests across 8 suites
swift test

# Benchmark the Latin language classifier in Release mode
swift run -c release LIDBenchmark

# Retrain and export Sources/InGameTranslateCore/Resources/latin_lid_model.bin
python3 scripts/train_latin_lid.py

# Benchmark local Apple MLX prompt quality and latency
./scripts/benchmark_mlx_prompts.py

# Build a release app bundle and package .dmg and .zip archives in build/dist/
./scripts/build_app.sh release
./scripts/package_dmg.sh
```

<details>
  <summary>Project structure (generated from <code>find Sources Resources Tools scripts Tests -maxdepth 4 | sort</code>)</summary>

```text
Sources/
├── InGameTranslateCore/          # Pure Swift library
│   ├── Capture/                  # FrameDiffer, LeagueWindowMatcher
│   ├── Models/                   # ChatMessage, NormalizedRect, ResolutionROIStore, SEALanguage
│   ├── Parser/                   # ChatLineParser, LineDeduplicator, LineStabilizer
│   ├── Resources/                # latin_lid_model.bin (320 KB Int8 Latin LID weights)
│   └── Translation/              # LatinLanguageClassifier, LoLTerminologyGlossary, ScriptClassifier, SEALanguageDetector, SEASlangGlossary, TranslationCache, TranslationRouter
└── InGameTranslate/              # macOS AppKit and SwiftUI app target
    ├── App/                      # InGameTranslateApp, TranslationPipelineCoordinator
    ├── Capture/                  # CaptureSessionController, DisplayManager, ScreenCaptureManager
    ├── OCR/                      # ChatOCRService, FrameOCRProcessor, ImagePreprocessor
    ├── Settings/                 # AppSettings
    ├── Translation/              # AppleTranslationService, FoundationModelsTranslator, MLXTranslator, TranslationEngine
    └── UI/                       # ChatFeedComponents, ChatOverlayView, CompanionWindowController, DesignSystem, OverlayPanelController, ROICalibrationWindow, Settings/, SettingsView, SettingsWindowController, UISnapshotRunner
Resources/
├── AppIcon.icns
├── InGameTranslate.entitlements
├── Info.plist
└── mlx_worker.py                 # Persistent Apple MLX JSON-lines worker
Tools/
└── LIDBenchmark/                 # Release A/B accuracy and latency benchmark executable
scripts/
├── benchmark_mlx_prompts.py      # Benchmarks local MLX prompt quality and latency
├── build_app.sh                  # Builds and signs build/LOL Translate.app
├── eval_lol_chat.tsv             # Held-out 150-line LoL chat evaluation set
├── package_dmg.sh                # Packages release .dmg and .zip in build/dist/
├── setup_mlx.sh                  # Installs mlx-lm venv and default 4-bit MLX model
└── train_latin_lid.py            # Trains and exports latin_lid_model.bin
Tests/
└── InGameTranslateCoreTests/     # 34 Swift Testing unit tests in 8 suites
```

</details>

## Troubleshooting

- **Floating Overlay does not appear over League on one monitor.** Set League of Legends video mode to **Borderless** rather than Exclusive Fullscreen.
- **Screen Recording permission resets after rebuilding.** Ensure an `Apple Development` signing identity is installed in Keychain Access before running `./scripts/build_app.sh`.
- **Tagalog or Malay shows a setup notice.** Run `./scripts/setup_mlx.sh` to install the local Apple MLX environment and default 4-bit model, then click **Refresh** in **Settings**, **Languages**.

## License

LOL Translate is released under the [MIT License](LICENSE).
