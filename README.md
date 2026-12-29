<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/icon-dark.png">
  <img src="docs/images/icon-light.png" width="128" alt="Loop app icon: a single line drawn as a loop">
</picture>

# Loop

**Your WHOOP band, without the subscription app.**

A native iPhone app that reads the band over Bluetooth,<br>
works out sleep, recovery and strain on your iPhone, and keeps it all there.

<img src="https://img.shields.io/badge/iOS-17%2B-7C6CF2?style=flat-square&logo=apple&logoColor=white" alt="iOS 17 or later">
<img src="https://img.shields.io/badge/macOS-14%2B-7C6CF2?style=flat-square&logo=apple&logoColor=white" alt="macOS 14 or later">
<img src="https://img.shields.io/badge/Swift-SwiftUI-7C6CF2?style=flat-square&logo=swift&logoColor=white" alt="Written in Swift with SwiftUI">
<img src="https://img.shields.io/badge/languages-11-7C6CF2?style=flat-square" alt="11 languages">

[Features](#features) · [Coach](#a-coach-if-you-want-one) · [Bands](#bands) · [Download](#download) · [Get started](#get-started) · [Privacy](#privacy)

<br>

<img src="docs/images/hero.png" width="860" alt="Loop on three iPhones: sleep in light mode, the home page half light and half dark, and training in dark mode">

<sub>The values in these pictures are made up.</sub>

</div>

<br>

A WHOOP band measures well, but its data lives on a server and behind a subscription. Loop talks to the band directly, does the calculations on the iPhone, and shows them on four calm pages. There is no account and no Loop server.

## Features

<table>
<tr>
<td width="50%" valign="top">

### Today
Three circles for sleep, recovery and strain, one sentence about your day, and only the cards you want below.

</td>
<td width="50%" valign="top">

### Sleep
Stages, sleep need, sleep debt and regularity, and when to be in bed tonight.

</td>
</tr>
<tr>
<td valign="top">

### Training
Live workouts with zones, intervals, sets, laps and a route. Lifting counts in your strain too. A strain goal and your training load tell you how much is enough.

</td>
<td valign="top">

### Body
Resting heart rate, HRV, breathing, skin temperature and stress next to what is usual for you. Weight, body age and cycle too.

</td>
</tr>
<tr>
<td valign="top">

### Journal
Log water, coffee, alcohol or a late meal in one tap, and see what your habits do to your recovery.

</td>
<td valign="top">

### Alarm
The band wakes you by vibrating, earlier if you have slept enough. Tap it twice to snooze.

</td>
</tr>
</table>

Reports come as PDF, and Apple Health works in both directions. Everything Loop can do is in the [full list](docs/FEATURES.md).

### On the Lock Screen and in the Dynamic Island

<table>
<tr>
<td valign="middle">

**Workout:** time, heart rate, pause and lap.

**Bed:** a countdown that starts an hour before.

**Alarm:** appears when it rings, with a Snooze button, and counts down until it rings again.

**Syncing:** how far the band has got when there is a lot to catch up on.

From iOS 26 on, bed and alarm appear by themselves, even when Loop is closed.

</td>
<td width="50%" align="center">
<img src="docs/images/cards.png" width="380" alt="Three cards from the Lock Screen: syncing at 20 percent, a countdown to bedtime, and the alarm with a Snooze button">
</td>
</tr>
</table>

### Dark mode

<p align="center"><img src="docs/images/dark.png" width="860" alt="Four pages in dark mode: home, sleep, body and the coach"></p>

### Ten icons, one loop

<p align="center"><img src="docs/images/icons.png" width="560" alt="Ten versions of the Loop icon, each drawn in another way"></p>

## A coach, if you want one

Ask about your own numbers in plain words. The coach is off until you choose who answers.

| | Who answers | Leaves your iPhone |
|---|---|---|
| **On this iPhone** | Apple's own model, iOS 26 with Apple Intelligence | Nothing |
| **Your account**, by signing in | ChatGPT, Grok, OpenRouter | The question and the values it needs |
| **Your key** | Claude, OpenAI, Gemini, Grok, Mistral | The question and the values it needs |
| **Your own server** | Anything that works like OpenAI's API | Goes to your server only |

> [!NOTE]
> The coach can get a number wrong. The pages of the app always show the real one.

## Bands

| Band | Status |
|---|---|
| **WHOOP 4.0** | Supported |
| **WHOOP 5.0 and MG** | Supported, but younger: the alarm is experimental, and the band has to be in pairing mode |
| **WHOOP MG** | Also records an ECG |

Some parts still need more tries on real hardware, such as snoozing with a double tap, the ECG and the alarm of the 5.0.

A band talks to one app at a time, so close the WHOOP app first. Loop never sends firmware to the band and doesn't unlock a locked one. Older data can be brought in from a WHOOP export, a NOOP backup or files of Forge, Aura, Zhoop, Atria and OpenStrap Edge.

## Download

Both files are on the [releases page](../../releases/latest).

- **iPhone:** the `.ipa` has no Apple signature. Sign and install it with a tool such as AltStore or Sideloadly and your own Apple Account. **Keep the app extensions** when the tool asks, or the widgets and the Lock Screen stay empty.
- **Mac:** the Mac app sits in the menu bar and keeps a backup of your iPhone's data. Apple hasn't checked it, so macOS stops it the first time. Allow it under System Settings, Privacy & Security.

## Get started

To build it yourself, you need a Mac with Xcode (built with 27.3) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
```

```bash
xcodegen generate && open Pulse.xcodeproj
```

**No band at hand?** Run the `Pulse` scheme in the iOS Simulator and turn on **Sample** in the settings. It comes with a made-up band and months of made-up data.

**On your iPhone:** choose your team under Signing & Capabilities for `Pulse` and `PulseWidgets`, change both bundle identifiers and the app group to your own, and run.

## Privacy

- **No Loop server, no analytics, no account.**
- **Looking for updates.** A few times a day at most, while it is open, Loop asks GitHub for the newest version number. Nothing about you is sent.
- Everything the band measures stays on your iPhone, and on your own Mac if you keep a backup there.
- Loop goes online for the weather once you pick a city, for the map under a route, and for the coach if you choose a service.
- Keys and sign-ins are kept in the Keychain.

Loop is not a medical device, and none of its values are a diagnosis.

## How it is built

About 14,800 lines of Swift with SwiftUI for the app itself, plus local packages. The project still carries its first name, Pulse.

| Folder | What is in it |
|---|---|
| `App` | The iPhone app |
| `Widgets`, `Shared` | Widgets, Control Center and Live Activities |
| `Mac`, `Packages/Handoff` | The Mac app and the encrypted link to it |
| `Packages/Link` | Bluetooth link to the band |
| `Packages/WhoopProtocol`, `Packages/Analytics` | The band's language and the scoring core, from NOOP Forge |
| `Packages/Engine` | Scores, sleep need, trends, reports and import |
| `Packages/Vault` | The database on the iPhone |
| `AppIcons`, `tools` | App icons and scripts |

<details>
<summary><b>Run the tests</b></summary>
<br>

```bash
cd Packages/Engine && swift test
```

The other packages work the same way.

</details>

**Languages:** English, German, French, Spanish, Portuguese (Brazil), Polish, Russian, Arabic, Chinese (Simplified), Japanese and Korean.

## Image credits

> [!IMPORTANT]
> **The pictures of the bands and the battery pack are not ours.** They belong to WHOOP, Inc., are not covered by the license, and are only meant for private builds. Details are in [NOTICE](NOTICE).

## Thanks

- [NOOP](https://github.com/ryanbr/noop) and [NOOP Forge](https://github.com/DX23876/noop_forge), whose protocol and scoring core Loop builds on (PolyForm Noncommercial 1.0.0)
- [whoop-formulas](https://github.com/majcheradam/whoop-formulas) by majcheradam (MIT)
- [OpenStrap](https://github.com/OpenStrap/edge), for reading the ECG (MIT)
- [BioLog](https://github.com/kbank918/BioLog) by kbank918 (PolyForm Noncommercial 1.0.0)
- [my-whoop](https://github.com/johnmiddleton12/my-whoop) and [goose](https://github.com/b-nnett/goose), for facts about the protocol
- [Open-Meteo](https://open-meteo.com) for the weather (CC BY 4.0)

Everybody else is named in [ATTRIBUTION.md](ATTRIBUTION.md).

## License

Loop contains parts of NOOP and NOOP Forge and is therefore passed on under the [PolyForm Noncommercial License 1.0.0](LICENSE): free to use and change, but not commercially.

---

<div align="center">
<sub>Loop is an independent project. It is not made, endorsed or supported by WHOOP, Inc.<br>The pictures of the bands, all names and all logos belong to their rightful owners. <a href="NOTICE">Image credits</a></sub>
</div>
