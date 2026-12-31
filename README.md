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
| 3 | Model download manager | Downloads once, then runs offline; Teacher Colton can hear and speak |
| 4 | Streaming chat | Smooth live conversation |
| 5 | Tutor brain | Replies in Chinese and corrects mistakes |
| 6 | Script, pinyin & tones | Tone-colored pinyin, pitch-curve coaching, repeat-after-me, sandhi drills, and per-tone error tracking |
| 7 | Voice | Talk to it and hear it reply |
| 8 | Lessons | Guided topic lessons |
| 9 | Memory and review | Saved words come back on schedule |
| 10 | Polish and ship | Ready for TestFlight |

## Status

Sprint 3 is in the tree: the selected Qwen model downloads once into Application Support, stays on the phone, and Teacher Colton can hear a push-to-talk question and speak the answer. The default model is `mlx-community/Qwen2.5-1.5B-Instruct-4bit`. Settings can switch to 0.5B or 3B without rebuilding. The simulator still builds and can download a model, but MLX inference needs a real device GPU.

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
7. In Xcode, select the iPhone or iPad as the run destination and press Run. Do not use a simulator for model answers.
8. A free provisioning profile lasts **7 days**. When the app stops launching, open the project in Xcode and Run again to refresh it.
9. On first launch, keep the device online. The default 1.5B model is about 880 MB. After the download finishes, later launches reuse the files on the phone.

**Sprint 3 on iPhone 17**

1. Open `Laoshi.xcodeproj` and wait for Swift packages to resolve.
2. Keep the existing Personal Team and bundle ID signing setup.
3. Plug in the iPhone 17, unlock it, and trust this Mac if asked.
4. Enable Developer Mode if needed: Settings → Privacy & Security → Developer Mode.
5. Trust the developer certificate: Settings → General → VPN & Device Management.
6. Choose the physical iPhone 17 in the Xcode destination menu, then Run.
7. On first open, watch the download progress bar: percent, MB done / total, and time left. Leave the phone online until it finishes.
8. Force-quit and reopen Laoshi. It should load the cached model and skip the download.
9. Hold the mic, ask a question in 中文 or English, check the recognized text, then tap **Ask Teacher Colton**.
10. Teacher Colton should answer on the home screen, speak the reply, and animate his mouth while talking. Use **Replay** and the speed slider as needed.
11. Open Settings, confirm the model size, offload the model, and check that free space returns. Download again from the home screen.
12. Switch to 0.5B or 3B in Settings. The app should download the new model without a rebuild. By default only the selected model stays on the phone.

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
