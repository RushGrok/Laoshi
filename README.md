<div align="center">

# 老师 Laoshi

### Your Chinese teacher, living on your iPhone.

**A tiny LLM that runs fully on-device and tutors Mandarin from beginner to advanced, and adapts to the learner. No server. No signal needed. Nothing leaves your phone.**

`SwiftUI` · `MLX Swift` · `Qwen 2.5` · `SwiftData` · `iOS 18+`

</div>

---

## What it does

- **Talk, don't drill.** Free conversation in Chinese with gentle, in-line corrections.
- **Explains the why.** Grammar and word-choice notes when you get something almost right.
- **Every word, fully dressed.** Characters, pinyin with tones, and an English gloss.
- **Your script, your call.** Flip between Traditional and Simplified, and show or hide pinyin.
- **Hear it and say it.** Mainland and Taiwan voices for playback, and speech recognition for speaking practice.
- **Remembers what you miss.** Saved vocab and mistakes come back on a spaced-repetition schedule.
- **Real topics.** Work, travel, news, idioms (成语), and HSK 4 to 6.

## How it works

```mermaid
flowchart LR
    U[You] --> UI[SwiftUI chat]
    UI --> T[Tutor brain]
    T --> L[Qwen 2.5 on MLX, on the phone's GPU]
    L --> P[Pinyin and script]
    P --> UI
    UI <--> V[Voice in and out]
    T <--> D[(SwiftData memory)]
```

## Roadmap

| # | Sprint | Done when |
|:-:|---|---|
| 1 | Project skeleton | Blank app launches on the phone |
| 2 | Model runtime test | The model answers 你好 on device |
| 3 | Model download manager | Downloads once, then runs offline |
| 4 | Streaming chat | Smooth live conversation |
| 5 | Tutor brain | Replies in Chinese and corrects mistakes |
| 6 | Script, pinyin & tones | Tone-colored pinyin, pitch-curve coaching, repeat-after-me, sandhi drills, and per-tone error tracking |
| 7 | Voice | Talk to it and hear it reply |
| 8 | Lessons | Guided topic lessons |
| 9 | Memory and review | Saved words come back on schedule |
| 10 | Polish and ship | Ready for TestFlight |

## Status

Sprint 2 is in the tree: MLX Swift is wired in, and a runtime test screen can download `mlx-community/Qwen2.5-0.5B-Instruct-4bit` and have Teacher Colton answer one prompt on a real iPhone or iPad. The simulator still builds and shows a “run this on a real device” message, because MLX needs the Metal GPU.

![Laoshi home screen with Teacher Colton](docs/screenshots/home.png)

**Requirements**

- A Mac with Xcode that supports iOS 18+ (Apple Silicon recommended)
- iPhone or iPad running iOS 18 / iPadOS 18 or later (test devices: iPhone 17 and 2021 iPad mini, 6th generation)
- Later, the Qwen2.5 0.5B and 1.5B models run on both iPhone and iPad mini
- A free Apple ID is enough to sign and run on your own device

**Build and run**

1. Clone this repo and open `Laoshi.xcodeproj` in Xcode.
2. Sign in with a free Apple ID: Xcode → Settings → Accounts, add the Apple ID. Put that Personal Team ID in `Config/Laoshi.xcconfig` (`DEVELOPMENT_TEAM`), or pick **Personal Team** in Signing & Capabilities.
3. If Xcode says the bundle ID is taken, change it in `Config/Laoshi.xcconfig` (`PRODUCT_BUNDLE_IDENTIFIER`, currently `com.example.laoshi`). That file is also where the display name, signing style, and iOS 18.0 deployment target live. Pick something unique such as `com.yourname.laoshi`, then clean and rebuild.
4. Connect the iPhone or iPad and trust the computer if prompted.
5. On the device, enable Developer Mode: Settings → Privacy & Security → Developer Mode, then restart when asked.
6. Trust the developer certificate: Settings → General → VPN & Device Management.
7. In Xcode, select the iPhone or iPad as the run destination and press Run. Do not use a simulator for the model test.
8. A free provisioning profile lasts **7 days**. When the app stops launching, open the project in Xcode and Run again to refresh it.
9. On first launch of **Runtime test**, keep the device online. The app downloads about 280 MB of Qwen weights from Hugging Face into its cache. After that, later sprints can run offline.

**Sprint 2 runtime test**

1. Open `Laoshi.xcodeproj` and wait for Swift packages to resolve.
2. Plug in the 2021 iPad mini or iPhone, unlock it, and trust this Mac if asked.
3. Enable Developer Mode if needed: Settings → Privacy & Security → Developer Mode.
4. Trust the developer certificate: Settings → General → VPN & Device Management.
5. Choose the physical device in the Xcode destination menu, then Run.
6. On the home screen, tap **Runtime test**, then **Ask Teacher Colton**.
7. Watch download progress, then the generated Chinese / pinyin / English reply and the load time, time to first token, token count, and tokens/sec.

**Roadmap**

1. Project skeleton
2. Model runtime test
3. Model download manager
4. Streaming chat
5. Tutor brain
6. Script, pinyin & tones: tone-colored pinyin, on-device pitch tracking from the mic with the learner's pitch curve drawn against the target tone, repeat-after-me tone coaching, tone-pair/sandhi drills, and per-tone error tracking
7. Voice
8. Lessons
9. Memory and review, with known-word tracking and a teaching plan
10. Polish / TestFlight
11. Animated Teacher Colton avatar
12. Voice model
13. Pronunciation, tone, and diction scoring, and knowing when it is not being talked to
14. Camera engagement, including gaze so the tutor knows when it is not being talked to

---

<div align="center">

Built by Colton Sullivan · [@Colton_Rush](https://x.com/Colton_Rush)

</div>
