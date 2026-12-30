<div align="center">

# 老师 Laoshi

### Your Chinese teacher, living on your iPhone.

**A tiny LLM that runs fully on-device and tutors intermediate-and-up Mandarin. No server. No signal needed. Nothing leaves your phone.**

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
| 8 | Lessons | Guided topic lessons |
| 9 | Memory and review | Saved words come back on schedule |
| 10 | Polish and ship | Ready for TestFlight |

## Status

Sprint 1 is in progress. Build and run steps land here with the Xcode project.

---

<div align="center">

Built by Colton Sullivan · [@Colton_Rush](https://x.com/Colton_Rush)

</div>
