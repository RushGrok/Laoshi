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
| 6 | Script and pinyin | Any message flips script and shows pinyin |
| 7 | Voice | Talk to it and hear it reply |
| 8 | Tone training | Pitch tracking, contour vs target tone, tone-colored pinyin, repeat-after-me, sandhi drills, and per-tone error tracking |
| 9 | Lessons | Guided topic lessons |
| 10 | Memory and review | Known-word tracking and a teaching plan |
| 11 | Polish and ship | Ready for TestFlight |
| 12 | Animated Teacher Colton avatar | The tutor avatar moves while teaching |
| 13 | Dedicated voice model | A voice built for Teacher Colton |
| 14 | Pronunciation and diction | General pronunciation and diction scoring |
| 15 | Camera engagement | Knows when it is not being talked to |

## Status

The download manager, on-device MLX runtime, voice loop, and memory are in the tree. First launch shows a skippable spoken onboarding once, then downloads Qwen2.5 0.5B or 1.5B into Application Support/LaoshiModels. Later launches stay offline. On a real iPhone or iPad, `MLXLLMService` loads the verified directory from `DownloadedModelLocator` and Laoshi replies for real. The simulator and unit tests keep using the mock. The app is beginner-first, runs on iPhone and iPad, and is always listening while open. Only the Qwen2.5 0.5B and 1.5B models ship. Thermal state and Low Power Mode can drop to 0.5B and shorten replies. See `docs/TESTFLIGHT.md` before uploading.

![Laoshi home screen with Teacher Colton](docs/screenshots/home.png)

**Requirements**

- A Mac with Xcode that supports iOS 18+ (Apple Silicon recommended)
- iPhone or iPad running iOS 18 / iPadOS 18 or later (test devices: iPhone 17 and 2021 iPad mini, 6th generation)
- The Qwen2.5 0.5B and 1.5B 4-bit models run on both iPhone and iPad mini. The simulator cannot run MLX.
- A free Apple ID is enough to sign and run on your own device

**Build and run**

1. Clone this repo and open `Laoshi.xcodeproj` in Xcode.
2. Sign in with a free Apple ID: Xcode → Settings → Accounts, add the Apple ID.
3. Set signing locally. Do not commit a team ID or a personal bundle ID. Set those in the Laoshi target’s **Signing & Capabilities**, or write them into an untracked `Config/Local.xcconfig` (gitignored). `Config/Laoshi.xcconfig` optionally includes that file and otherwise keeps `DEVELOPMENT_TEAM` empty and `PRODUCT_BUNDLE_IDENTIFIER = com.example.laoshi`. If signing fails on "Increased Memory Limit", set `CODE_SIGN_ENTITLEMENTS` to `Laoshi/Laoshi-NoExtraMemory.entitlements` in `Local.xcconfig`. TestFlight needs a paid Apple Developer Program team; a free Personal Team can still run Debug builds on your own device. See `docs/TESTFLIGHT.md`.
4. Connect the iPhone or iPad and trust the computer if prompted.
5. On the device, enable Developer Mode: Settings → Privacy & Security → Developer Mode, then restart when asked.
6. Trust the developer certificate: Settings → General → VPN & Device Management.
7. In Xcode, select the iPhone or iPad as the run destination and press Run. The simulator cannot run MLX.
8. A free provisioning profile lasts **7 days**. When the app stops launching, open the project in Xcode and Run again to refresh it.

**On-device MLX test (iPhone 17 and 2021 iPad mini)**

1. Use the local signing setup above. Keep the device online for the first launch so the download manager can fetch the pinned model.
2. Select the physical device and press Run. Wait for packages to resolve on first open.
3. Stay on the download screen until the chosen model is ready. 1.5B is about 880 MB; 0.5B is about 290 MB. The 2021 iPad mini is steered toward 0.5B. Files land in `Application Support/LaoshiModels/<repo-name>/` only after verification.
4. In Laoshi, open Settings. Leave **Use on-device MLX model** on, turn on **Show generation metrics**, then force-quit and reopen so the runtime switch takes effect.
5. Type or say `你好`. Laoshi should stream a real tagged reply, not the mock canned line.
6. The metrics overlay sits at the top left and shows TTFT, tok/s, token count, and peak memory. The same numbers are logged with `os.Logger` under subsystem `com.example.laoshi`, category `llm`.
7. While a reply is streaming, tap **Stop** or speak over Laoshi. Generation should halt and the partial text should stay.
8. Background the app, then reopen it. The model unloads in the background and reloads when the app is active again. After a couple of idle minutes in the foreground the model also unloads, and the next turn reloads it.
9. To use mock replies on a Debug device build, turn **Use on-device MLX model** off in Settings and relaunch. Release builds hide that switch. The simulator always uses the mock.
10. In Instruments, filter `com.example.laoshi` / `runtime` for load, generate, prefix-cache reuse, thermal policy, and idle unload.

**Roadmap**

1. Project skeleton
2. Model runtime test
3. Model download manager
4. Streaming chat
5. Tutor brain
6. Script and pinyin
7. Voice
8. Tone training: on-device pitch tracking, contour vs target tone, tone-colored pinyin, repeat-after-me with per-syllable flags, 2-3 / 3-3 / 不 一 sandhi drills, and per-tone error tracking in SwiftData
9. Lessons
10. Memory and review, with known-word tracking and a teaching plan
11. Polish / TestFlight
12. Animated Teacher Colton avatar
13. Dedicated voice model
14. General pronunciation and diction scoring
15. Camera engagement / knows when it is not being talked to

---

<div align="center">

Built by Colton Sullivan · [@Colton_Rush](https://x.com/Colton_Rush)

</div>
