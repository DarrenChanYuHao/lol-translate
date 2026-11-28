# LOL Translate

A native macOS app that translates **Southeast Asian (SEA) & Korean** League of Legends in-game chat into English **100% locally on-device** — zero cloud API keys, zero subscriptions, and zero game memory injection.

Built with **Swift 6**, **ScreenCaptureKit**, **Apple Vision OCR**, **Apple on-device `Translation`**, **Apple Intelligence (`FoundationModels`)**, and **Argos Translate** (offline CTranslate2).

---

## Screenshots

<p align="center">
  <img src="docs/companion-window.png" alt="LOL Translate Companion Window" width="46%" />
  &nbsp;&nbsp;
  <img src="docs/settings.png" alt="LOL Translate SEA Languages Settings" width="49%" />
</p>

- **Left — Second-Monitor Companion Window**: Designed for playing League of Legends in **Fullscreen** on your main display while keeping a scrollable, pinned live translation feed on your 2nd monitor.
- **Right — Local Translation Backends**: Manage Apple on-device language packs, Apple Intelligence fallback, offline Argos Translate (`tl` / `ms`), and optional local Ollama right from Settings.

---

## Key Features

- **100% Local & Offline**: Every stage — screen capture, OCR, language detection, and translation — runs locally on your Mac. No cloud APIs or character limits.
- **Riot Anti-Cheat (mVG) Friendly**: Strictly passive capture via macOS `ScreenCaptureKit` + `Vision` OCR. Never injects into the game process, never reads memory, and never automates keystrokes.
- **Automatic Match Lifecycle Detection**: Click **Start** while in the League Client lobby — LOL Translate ignores `LeagueClientUx` / `RiotClient`, automatically attaches when `com.riotgames.LeagueofLegends.GameClient` launches, adapts if the resolution changes, and re-arms when the match ends.
- **Multi-Monitor & Fullscreen Support**:
  - **Companion Window (2nd Monitor / Fullscreen)**: Dedicated scrollable window (up to 80 messages), click-to-copy translations, Always-on-Top pin, and one-click snap to your secondary display.
  - **Floating Overlay (Same Screen)**: Translucent click-through `NSPanel` HUD for single-monitor Borderless Windowed play.
  - **Per-Resolution Saved Chat Regions**: Calibrate once per monitor/resolution (e.g. `2560x1440`, `1920x1080`) and switch displays seamlessly.
- **Noise-Resistant OCR Pipeline**:
  - Frame-diff gating skips OCR completely when chat pixels are unchanged.
  - **2-frame stability confirmation** (`LineStabilizer`) eliminates hallucinations as League's chat fades out.
  - Fuzzy body + substring deduplication (`LineDeduplicator`) ensures scrolled lines are never re-translated.
  - Filters League pings, system announcements, and universal LoL shorthand (`gg`, `ff15`, `omw`, `no flash`, etc.) while still catching half-English code-switched messages (`testing 一下`, `mid gank 좀`, `bantu dragon pls`).
- **Unified Native macOS Theme**: Matches macOS Light/Dark mode automatically (or pick Light/Dark manually in **Display & Overlay**).

---

## Supported Languages → English

| Badge | Language | Primary Local Backend | Fallback |
| :---: | :--- | :--- | :--- |
| `ZH` | Chinese (Simplified) | Apple Intelligence (`FoundationModels`) | Apple `Translation` Pack |
| `ZH-TW` | Chinese (Traditional) | Apple Intelligence (`FoundationModels`) | Apple `Translation` Pack |
| `VI` | Vietnamese | Apple Intelligence (`FoundationModels`) | Apple `Translation` Pack |
| `KR` | Korean | Apple Intelligence (`FoundationModels`) | Apple `Translation` Pack |
| `TH` | Thai | Apple `Translation` Pack | — |
| `ID` | Indonesian | Apple `Translation` Pack | — |
| `TL` | Tagalog / Filipino | LoL Slang Glossary + **Argos Translate** (CPU NMT) | Optional Local Ollama |
| `MS` | Malay | **Argos Translate** (CPU NMT) | Apple Indonesian Pack / Ollama |

---

## How It Works

```text
ScreenCaptureKit (GameClient window cropped to calibrated ROI)
  │
  ▼  FrameDiffer (skip unchanged frames)
Apple Vision OCR (VNRecognizeTextRequest, row-merged, edge-clip filtered)
  │
  ▼  ChatLineParser (strip timestamps, [Team]/[All], filter pings & system text)
  ▼  LineStabilizer (2-frame confirmation to reject fading chat ghosts)
  ▼  LineDeduplicator (fuzzy body + substring/token dedup)
  ▼  SEALanguageDetector (Unicode script + SEA/LoL lexicon + NaturalLanguage)
  ▼  TranslationCache (LRU) → Local Translators (Apple AI / Apple Pack / Argos / Ollama)
  │
  ▼
Companion Window (2nd Monitor) or Click-Through Floating Overlay
```

---

## Quick Start

### Requirements
- **macOS 15+** (**macOS 26+** recommended for direct `TranslationSession`, low-latency mode, and Apple Intelligence `FoundationModels`)
- **Xcode / Swift 6**
- *(Optional, for offline Tagalog & Malay)* Python 3.11 or 3.12 (e.g. `brew install python@3.12`)

### 1. Build & Launch

```bash
git clone https://github.com/DarrenChanYuHao/lol-translate.git
cd lol-translate

# Run unit tests
swift test

# Build & code-sign "build/LOL Translate.app"
./scripts/build_app.sh

# Launch the app
open "build/LOL Translate.app"
```

> **Tip**: `build_app.sh` automatically signs the app with your local `Apple Development` certificate (if present) so macOS Screen Recording permissions persist across rebuilds.

### 2. Optional: Install Offline Tagalog & Malay Models (Argos Translate)

Apple's on-device `Translation` framework does not ship Tagalog or Malay packs yet. To translate them 100% offline on CPU (no LLM or GPU overhead):

```bash
./scripts/setup_argos.sh
```

This creates an isolated Python virtualenv in `~/Library/Application Support/InGameTranslate/argos-venv` and downloads the `tl → en` and `ms → en` CTranslate2 models (~100 MB each).

### 3. First-Time In-App Setup
1. Click the **`⚙️`** gear button in the Companion Window (or the captions icon in the macOS menu bar → **Settings & SEA Language Packs…**).
2. **SEA Languages**: Download the Apple on-device packs for the languages you encounter (`VI`, `TH`, `ID`, `ZH`, `ZH-TW`, `KR`).
3. **Capture**:
   - Grant **Screen Recording** permission in **System Settings → Privacy & Security → Screen & System Audio Recording**.
   - Click **Calibrate Chat Box…** and drag a box tightly over your League of Legends chat area.
4. **Display & Overlay**:
   - Playing **Fullscreen on dual monitors**? Choose **Companion Window (2nd Monitor / Fullscreen)**.
   - Playing **single monitor**? Set League to **Borderless Windowed** and choose **Floating Overlay (Same Screen)**.
5. **Test Bench**: Try the built-in SEA & Korean LoL chat samples to verify every backend immediately.

---

## Project Structure

```text
Sources/
├── InGameTranslateCore/          # Pure Swift, unit-tested core library
│   ├── Capture/                  # FrameDiffer, LeagueWindowMatcher
│   ├── Models/                   # SEALanguage, ChatMessage, NormalizedRect, ResolutionROIStore
│   ├── Parser/                   # ChatLineParser, LineStabilizer, LineDeduplicator
│   └── Translation/              # SEALanguageDetector, SEASlangGlossary, TranslationCache
└── InGameTranslate/              # macOS AppKit + SwiftUI app target
    ├── App/                      # InGameTranslateApp (AppKit lifecycle), TranslationPipelineCoordinator
    ├── Capture/                  # DisplayManager, ScreenCaptureManager
    ├── OCR/                      # ImagePreprocessor, ChatOCRService
    ├── Settings/                 # AppSettings
    ├── Translation/              # AppleTranslationService, FoundationModelsTranslator, ArgosTranslator, OllamaTranslator
    └── UI/                       # CompanionWindowController, OverlayPanelController, SettingsWindowController, ROICalibrationWindow
Resources/
├── Info.plist
├── InGameTranslate.entitlements
└── argos_worker.py               # Persistent CPU-only CTranslate2 + SentencePiece worker
scripts/
├── build_app.sh                  # Builds & signs build/LOL Translate.app
└── setup_argos.sh                # Installs offline Argos tl->en & ms->en models
Tests/
└── InGameTranslateCoreTests/     # 25 Swift Testing unit tests across 6 suites
```

---

## Development & Testing

```bash
# Run all unit tests
swift test

# Build an optimized release bundle
./scripts/build_app.sh release

# Package distributable .dmg installer and .zip archive into build/dist/
./scripts/package_dmg.sh
```

---

## License

MIT
