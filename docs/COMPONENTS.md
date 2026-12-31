# Where everything comes from

What in Loop is somebody else's work, what was changed in it, and how it is used. Checked file by file against the originals on 31 December 2026, for version 0.44.

**Rule:** nothing is taken over without a line here, in the same version. Licenses are in [NOTICE](../NOTICE), the people behind the work in [ATTRIBUTION.md](../ATTRIBUTION.md).

| Word | Meaning |
|---|---|
| **Same** | The original file, byte for byte |
| **Changed** | The original file with the changes named here |
| **Rewritten** | Our own code after somebody's formula, rule or numbers |
| **Facts** | Only knowledge, such as which byte means what. No code |

## At a glance

| From | License | State we use | What for |
|---|---|---|---|
| [NOOP Forge](https://github.com/DX23876/noop_forge), a fork of [NOOP](https://github.com/ryanbr/noop) | PolyForm Noncommercial 1.0.0 | commit `a43a820`, five protocol files changed later | The band's language, the calculations, the clock |
| [Aura](https://github.com/gdorgian/aura), a fork of NOOP | PolyForm Noncommercial 1.0.0 | commit `a39423b` for sleep stages and steps | Sleep stages, falling asleep and getting up, counting steps |
| [BioLog](https://github.com/kbank918/BioLog), a fork of NOOP | PolyForm Noncommercial 1.0.0 | constants only | Strain of the day, regularity |
| [whoop-formulas](https://github.com/majcheradam/whoop-formulas) | MIT | formulas and constants | Recovery, sleep score, sleep need |
| [OpenHoop](https://github.com/DarioDML/OpenHoop), its folder `packages` | Apache 2.0 | commit `17b04af`, rules only | Right times after an empty battery, asking again for damaged history, the time zone of past days |
| [OpenStrap](https://github.com/OpenStrap/edge) | MIT up to v0.10.0, AGPL since | v0.10.0, by way of Forge | Reading the ECG |
| [my-whoop](https://github.com/johnmiddleton12/my-whoop) | none given on GitHub | only by way of NOOP, which took over its protocol package | WHOOP 4.0 |
| [goose](https://github.com/b-nnett/goose) | none given on GitHub | facts, by way of NOOP | WHOOP 5.0 and MG |
| [Open-Meteo](https://open-meteo.com) | CC BY 4.0 | live service | Weather, once a city is picked |

Loop uses no package from outside. Everything else it needs comes with iOS and macOS.

## The band's language: `Packages/WhoopProtocol`

From Forge's package of the same name. 57 of 62 files are the same.

| File | State | What is different |
|---|---|---|
| `HapticPayloads.swift` | Changed in 0.44 | Feel and length of the alarm |
| `DataRange.swift` | Changed in 0.11 | The oldest record is read from the right place of a full reply |
| `HistoricalRecordClock.swift`, `HistoricalStreams.swift` | Changed in 0.11 | Records of a band whose clock is weeks behind are kept, and so are the optical windows of a 4.0 |
| `PostHooks.swift` | Newer file from Forge, taken in 0.11 | The v25 record of the 4.0 is read as an optical window, not as movement |

Six test files and their data differ for the same reasons.

## The calculations: `Packages/Analytics`

From Forge's `StrandAnalytics`. 40 files are the same. Left out: strength, food, coach, journal, trends and everything that needs its database.

| File | State | What is different |
|---|---|---|
| `SleepStager.swift` | Changed | A night with a long silence isn't joined over it (after NOOP #3007), and the band's own sleep signal is passed on |
| `SleepStagerMethod.swift` | Changed in 0.44 | A new way to find the stages, `aura` |
| `SleepStagerAura.swift` | Aura, changed in name only, 0.44 | Finds the sleep stages Loop shows |
| `NightEvents.swift` | Aura, shortened, 0.30 | Lying down, falling asleep, waking and getting up |
| `WalkSteps.swift` | Rewritten after Aura's `WalkCounter`, 0.44 | Counts only real walks on a 5.0 or MG |
| `StepsEstimate.swift` | NOOP's `StepsEstimateEngine`, shortened | Steps of a 4.0 |
| `ResultTypes.swift` | Taken out of Forge's `WhoopStore` | The database is gone |
| `DayKeyCalendar.swift`, `HypnogramCoverage.swift` | Same, from Forge's `WhoopStore` | |
| `OuraRespScale.swift` | Changed, from Forge's `WhoopStore` | Fits without the database |
| `HealthspanWindow.swift` | Changed | Only the part with the dates |
| `StrideLength.swift` | Changed | Uses our own count of days |
| `AnalyticsEngine`, `BasalFormula`, `Baselines`, `ChargeBaselines`, `ScoreConfidence`, `WorkoutDetector` | Changed | Only the line that loads Forge's database |
| `BandSleep.swift`, `DayMath.swift` | Our own | Corrects the time awake with the band's own signal, and counts days. When sleep begins (0.45) follows the rule of NOOP #3009: ten minutes in a row the band calls sleep |

The tests come from Forge too. Nearly all of them differ only in the name of the package.

## Scores and pages: `Packages/Engine`

Our own code. These parts follow somebody else's:

| What Loop shows | File | State | From |
|---|---|---|---|
| Recovery, sleep score, sleep need | `Formulas.swift` | Rewritten, with their constants | whoop-formulas |
| Strain of the day, regularity | `Formulas.swift` | Rewritten, with its constants | BioLog |
| Strain of a workout | `StrainScorer.swift` in Analytics | Same | Forge |
| Resting heart rate | `RestingPulse.swift` | Our own, 0.44. The idea and the comparison are from NOOP #2284 | NOOP |
| HRV, breathing, skin temperature, workouts | Analytics | See above | Forge |
| Stress | `Stress.swift` | Rewritten, same curve and limits | Forge's `DaytimeStress` |
| Body age | `Fitness.swift` | Uses Forge's `VitalityEngine` | Forge |
| Strain of lifting | `Lifting.swift` | Our own, with numbers from Forge | Forge |
| The night after a workout | `NightAfter.swift` | Rewritten, same idea and limits | Forge's `SessionEcho` |
| Column names of a WHOOP export | `Import/Columns.swift` | Copied table | Forge's `CSVParsing` |
| Import of other apps | `Import/NoopBackup.swift`, `Import/OtherApps.swift` | Our own, written after the published formats | NOOP, Forge, Aura, Zhoop, Atria, Edge |

## Bluetooth and storage

| File | State | From |
|---|---|---|
| `Packages/Link/Sources/Link/Clock` (3 files) | Same | Forge's `StrandCore` |
| `Packages/Vault/Sources/Vault/RRTransportReconciler.swift` | Same | Forge's `WhoopStore` |
| `Packages/Link/Sources/Link/History.swift` and `end` in `Session.swift` | Rewritten after `clockRestart.ts` and `damagedHistory.ts`, 0.45 | OpenHoop |
| `Packages/Engine/Sources/Engine/Zones.swift` | Rewritten after the idea of `tzTimeline.ts`, 0.45 | OpenHoop |
| Two recorded frames in the tests of `Link` | Copied data | Forge's test captures |
| The rest of `Link` and `Vault` | Our own. Order of the steps after Forge | |

`App`, `Mac`, `Widgets`, `Shared` and `Packages/Handoff` are our own.

## Pictures and logos

| Picture | All rights belong to | Used for |
|---|---|---|
| Bands and battery pack, `App/Band/Bands.xcassets` | WHOOP, Inc. | To show which band is meant. Not ours, and not covered by our license |
| WHOOP logo, `app-whoop` | WHOOP, Inc. | To name WHOOP on the import page. Not ours, and not covered by our license |
| Icons of other apps on the import page | Their projects, see NOTICE | To name the app |
| Profile pictures on the credits page | The people themselves, from GitHub | To credit them |
| Logos of the coach services | Their companies | To name the service |
| App icons of Loop | Loop | The app itself |

## Never used

- **AGPL projects** (Edge from 10 October 2026 on, Templo, Takt, SAND): ideas at most, no code.
- **Projects without a license** (goose, whoop-rs, iblur01/loop): facts at most, no code.
