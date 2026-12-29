<p align="center"><img src="docs/images/icon.png" width="96" alt=""></p>
<h1 align="center">Low Voice</h1>
<p align="center">Dictate by whispering. A small Mac app for people who share a room.</p>
<p align="center"><b>English</b> · <a href="README.ko.md">한국어</a></p>

Press a shortcut, whisper, press it again. Your words are pasted where you were typing.

<p align="center"><img src="docs/images/pill.en.png" width="440" alt="The small bar while recording, transcribing, pasting, and when something goes wrong"></p>

- **Keeps quiet speech.** Many dictation tools use a voice detector that can throw whispers away. This one does not use one. It only skips recordings that are close to silence.
- **Tells you when the mic is too far.** The bar says “Closer” or “Good” while you talk. For whispering, distance matters more than anything else.
- **Runs on your Mac.** No account, no server, no tracking.

## Requirements

- A Mac with Apple silicon. It is built for macOS 14 or later, but so far it has only been run on two Macs: an M4 with 16 GB on macOS 26.5, and an M1 Pro MacBook on macOS 26.5.2.
- About 3.5 GB of free disk space to download the speech model (2.4 GB).
- About 2.4 GB of memory while the model is loaded. It unloads after 5 idle minutes.
- You can switch to a light model in Settings (0.5 GB download, about 0.6 GB of memory), but it gets far more wrong when you whisper. See the table below.
- A mic you can hold about 1 cm from the corner of your mouth. A wired earphone mic works.

## Install

These steps worked on the Mac the app was made on. On a second Mac (M1 Pro), the app was copied over by hand and dictation worked, but the macOS warning in steps 2 and 3 and the model download button have not been tried there. macOS shows the app as “LowVoice” in its warning, permission requests, and System Settings lists.

1. Download the `.dmg` from [Releases](https://github.com/calm-developer/lowvoice/releases), open it, and drag Low Voice to Applications.
2. Open Low Voice. macOS will refuse, because this app is not notarized by Apple.
3. Open **System Settings → Privacy & Security**, scroll down, click **Open Anyway**, and enter your Mac password. The button is there for about an hour after step 2. See [Apple’s guide](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac).
4. Follow the setup window: download the model, then allow the microphone and pasting. In the Accessibility list, turn on “LowVoice”.

Only do this if you trust this project. If you would rather not, [build it yourself](#build-from-source).

## Use

| | |
|---|---|
| Start and finish | `⌥D` (Option and D, you can change it) |
| Cancel | `Esc` |
| Record only while holding | Settings → How to record → Hold. Letting go of either key finishes. Under 0.3 seconds is ignored |
| Recent texts, words, settings | the waveform icon in the menu bar |

Your text also stays on the clipboard, so if it did not land, press `⌘V`. This replaces whatever you had copied before.

In Settings you can fix words that are often misheard, keep or drop “um” and “uh”, switch between Korean and English, choose a light or dark look, pick a microphone, open the app at login, and press Return after pasting (off by default, because it sends before you can read it).

## Why it asks for permissions

- **Microphone:** to hear you while you are recording.
- **Accessibility:** to press `⌘V` for you in the app you are using. It does not read your screen or your keystrokes. Without it, Low Voice copies the text and you paste it yourself.

## Privacy

Audio stays in memory and is dropped after it is turned into text. It is never written to disk or sent anywhere. The last 10 texts are kept in memory until you quit. The app goes online for two things only:

- **Downloading the speech model** from Hugging Face, once per model. The file is checked against a fixed SHA-256 before it is used.
- **Checking for a new version.** It reads the latest version number from GitHub at most once a day, and never on the first day. It sends only the app’s name, and GitHub can see your IP address, as any website can. Nothing is downloaded or installed by itself. You can turn this off in Settings.

GitHub counts how many times the installer is downloaded. The app does not send usage data. “Send feedback” in Settings only opens GitHub in your browser, and the app adds and sends nothing.

## How accurate is it?

Measured in Korean, by **one person reading four sentences**. This is a first impression, not a benchmark.

| Whispering, wired earphone mic | Best (recommended) | Light |
|---|---|---|
| about 1 cm from the mouth | 2.9% (2 of 69) | 29.0% (20) |
| about 3 cm | 11.6% (one of the four needed the second try, with 5 of 15 wrong) | 60.9% (42) |

On speech it could not make out, the light model once wrote the same word over and over.

The audio settings were chosen using these same recordings, so expect worse in real life. English has only been checked with one sentence of computer speech. Whispering in English has **not been measured**.

## Known issues

- After an update you may have to allow Accessibility (and the microphone) again, because the app is not signed with an Apple developer certificate.
- The app can tell that it pressed `⌘V`, not that the text arrived.
- Very quiet speech sometimes gives an empty result. The app then trims the silence and tries once more, but text from that second try is more likely to contain wrong words.
- The “Closer / Good” line was set with one person’s voice and one mic. It is a hint, not a measurement.
- If another app uses the same shortcut, macOS usually does not tell this app. If the wrong app reacts, choose another shortcut in Settings.
- Recording stops by itself after 5 minutes.

## Not checked yet

These are built, but nobody has confirmed them in real use. Please report anything odd.

- Installing from a browser download on another Mac, or any macOS version other than 26.5
- The download button in the app (the download code itself was tested with the full file)
- Pressing Return after pasting
- Speaking and pasting while holding the shortcut, recording with a microphone chosen in the app, and physically unplugging one while recording
- Opening at login, and the new version notice (reading and comparing the version number was checked)
- Switching models from the app window (the switching rules, and the code that loads the two models in turn, were checked)

## Planned

No dates. In rough order: a signed build, Windows.

Not planned: rewriting your text with AI, meeting notes, accounts.

## Build from source

You need the Xcode Command Line Tools and `cmake` (`brew install cmake`).

```bash
git clone https://github.com/calm-developer/lowvoice.git
cd lowvoice
./build.sh
open build/release/LowVoice.app
```

On the Mac that built it, the app opened without the warning above. Code comments are in Korean.

## Built with

[transcribe.cpp](https://github.com/handy-computer/transcribe.cpp) and [ggml](https://github.com/ggml-org/ggml) (MIT), and [Cohere Transcribe 2](https://huggingface.co/CohereLabs/cohere-transcribe-2.0) (Apache 2.0). Full notices are in [THIRD_PARTY.txt](public/THIRD_PARTY.txt). [Handy](https://github.com/cjpais/Handy) is a bigger, more general app from the people behind transcribe.cpp. If you do not need to whisper, try it first.

This project is not affiliated with OpenAI’s Whisper, Cohere, or Apple.

## License

[MIT](LICENSE)
