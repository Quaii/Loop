# Pulse: what was decided, what is there, what comes next

"Pulse" is a placeholder name. Pulse replaces the WHOOP app on the iPhone for the WHOOP 4.0, 5.0 and MG: no account, no cloud.
A small menu bar app keeps a copy of everything on the Mac.

## What each part is built on

| Part | Taken from | Why |
|---|---|---|
| Protocol | NOOP Forge | Contains everything noop knows, plus lock detection, the band's clock, separate beat channels and the MG's ECG. Still being worked on. |
| Sleep, heart rate values, workouts | NOOP Forge, core only | Plain functions with 1,237 checks that also run here. Strength training, database and other bands are left out. |
| Recovery, sleep score, sleep need, day strain | whoop-formulas | Much closer to WHOOP than Forge, see below. |
| Bluetooth | our own (`Packages/Link`) | Forge's link is one file of almost 9,000 lines that is tied to its app. It is the reference for the order of steps, not a source to copy. |
| Storage | our own | This is what broke noop in long use: many gigabytes after months, and one damaged spot could cost the whole database. |
| App | our own | In the design of Plocal, with about the range of goose (seen, not copied): sleep, recovery, strain, and no coach, stress, food or watch app. |

goose and whoop-rs carry no license, so nothing may be copied from them. noop, Forge and Kern allow noncommercial use only, and so does Pulse.

## How close to WHOOP

Checked in December 2026 for every project looked at. None of these numbers were measured in Pulse yet: they are what the projects measured on real WHOOP scores.

| Value | Best source | Average miss against WHOOP | What Forge would have given | Measured on |
|---|---|---|---|---|
| Recovery | whoop-formulas | 4.3 points of 100 | 13.2 (its code is unchanged from NOOP) | 388 nights, 1 person |
| Sleep score | whoop-formulas | 1.6 points of 100 | 9.1 | 404 nights, 1 person |
| Sleep need | whoop-formulas | 3 minutes | 131 minutes | 404 nights, 1 person |
| Day strain | whoop-formulas | 1.1 of 21 | not measured. Forge counts nothing below half of the heart rate range, which its authors call an open point | 227 days, 1 person |
| Workout strain | Forge's new curve | closer than the old formula for all 14 exports, each tested without its own data | same | 3,657 workouts, 14 exports |
| HRV | deep sleep only | 2.1 ms | 6.0 ms (whole night) | 15 nights, 1 person |
| Heart rate zones | WHOOP's own description | 3 % of the time in another zone | other definition | 195 workouts, 1 person |
| Sleep stages | Forge V3 | not measured against WHOOP | same | sleep laboratories only |
| Protocol | Forge | complete for what others know, plus lock detection and record clocks | same | |

Against it: one small test (8 nights, 3 of them complete) found the whole night closer for HRV. WHOOP itself says it weighs deep sleep.
WHOOP doesn't publish how it calculates sleep consistency. Ours has the same meaning but other numbers; it moves recovery by a few points at most.
Strength training: WHOOP adds muscle load, Pulse doesn't.

**Constants are personal.** When a WHOOP export is imported, Pulse fits them to that person's history, tests them on the newest quarter of it and only
keeps what got closer. That test also gives the honest number for how far Pulse is from WHOOP for this person.

## How data is kept

- **One file per band and day** instead of a database. A damaged file costs at most its own day, and only the damaged block of it.
- What arrives is written to the day's log and is safely on disk before the band is told to forget it.
- After two days a log is packed. After 180 days motion is kept once every 30 seconds. Heart rate and beats stay complete.
- Every block has a checksum. Damaged blocks are skipped, the original is put aside, and a backup can fill the hole.
- **Results are separate**, one small file per month with the version before it beside it. A new calculation can't empty the history.
- A backup copies only files that changed and is restored file by file, so one broken file never stops the rest.

Measured with a **simulated** band (one row per second, 617,000 rows a day). A real band may differ:

| | |
|---|---|
| Finished day | 612 KB, after 180 days 168 KB |
| First year | 141 MB, each further year 61 MB, five years 386 MB |
| Saving one stretch as it arrives | about 4 ms |
| Reading a whole finished day | 92 ms, only its heart rate 3 ms |

For comparison, one noop user reported about 93 MB a day (ryanbr/noop issue 1911).

## Rules

- Never send firmware or anything that erases a band. A band that is locked by newer firmware is recognised and explained, not worked around.
- The band only forgets data once it is safely stored here.
- Sample data has its own folder. The settings and the page of the band say that it is made up.
- A value that couldn't be measured is left out, never guessed.

## Stages

Done:

1. **Core.** Protocol, calculations, storage, scoring, Today and the last five weeks, sample data.
2. **Bluetooth.** Find and pair a 4.0, 5.0 or MG, live pulse and battery, copy the history, recognise a locked band, reconnect in the background. Tested against simulated bands only.
3. **Import.** The export of the WHOOP app, with a report of how close the formulas come to it.
4. **Every day.** Correcting a night, adding, removing and naming workouts, profile, background sync, morning message, alarm on the band.
5. **Mac.** Menu bar app that takes backups over the home network and restores them to an iPhone.
6. **Languages.** 11 for both apps.
7. **Introduction and pages.** At first six steps from the welcome to the first day, resumable, only Bluetooth is needed. Three rings on Home, with a page each for sleep, recovery and strain, and one per workout. Settings in tiles.
8. **Recognising the band, stress, health.** The app finds the band by itself, names the model (4.0, 5.0 or MG) and connects it. A stress page from 0 to 3, a health page with the values of the night against the person's own usual range, bedtime for tonight, missing sleep, time in heart rate zones. Left out on purpose: food, coach, journal, teams, training plans.
9. **One look, and lessons from noop.** Home and all pages follow the notes app: two columns of small pages, thin lines, small dots, plain rows. New sleep chart, awake on top and deep sleep at the bottom, that tells time and stage under the finger. See below for the lessons.
10. **A calmer, more personal Home.** The three circles stay on top, on a landscape out of focus in the color of the recovery. Top left it says good morning, with the name below. A sentence sums up the day. The cards are frosted glass, and the person chooses which ones to see and what lies behind them. Apple's own bar at the bottom leads to Today, Overview, Health and Settings. "Colorful values" in the settings brings back black and white, or the accent.
11. **Plain cards, clearer pages, NOOP import.** Cards are flat, like the picked day in the calendar, and their charts lie right on them. Home has more of them. Overview shows one value large over a week, a month or half a year, with the others below. Health begins with one line about the night. Every page has the chosen background, and the choice of an accent is gone. The sample has a pretend band, and without a band the pages are the normal ones without values. A backup of the NOOP app (`.noopbak`) can be read: its recordings are calculated anew, its results fill the days without recordings. Tested only with a backup made in NOOP's layout, not with a real one.
12. **A longer introduction.** Ten steps: welcome, what the three numbers mean, access, the band, history, about you, what matters to you (decides which cards Home starts with), background, every day (morning message, alarm, backup), what comes when. It can be resumed, and without a band it leads to the sample. The pill at the top right of Home connects a band or shows how it is doing.

**0.9: complete.** Widgets, Apple Health, backup as a file, naps, alerts, alarm per weekday, Siri and Shortcuts, live workout with zones and Live Activity, routes, strength log, intervals, training load and VO₂max, one-minute HRV, body age, ECG on the MG, cycle, journal and mood, weight, food, water and caffeine, blood tests, weekly report, comparing, goals, coach, double tap. None of the parts that need a real band or iPhone has been tried on one yet.

**0.10: complete.** Sky and weather of a picked city, bedtime reminder, profile with photo, birthday, body measurements, units, own zones and day cycle, estimated steps for the WHOOP 4.0, adjustable sync, what each band can do, six weeks to all in the overview, timeline by month.

**0.11 (26 December 2026).** The features picked from the comparison of the forks.
Home has a bar for the day, a sentence, a plan, energy, steps against the usual day, a timeline, and cards that can be put in order. The calendar moved to Training and Sleep. Scores show what they add up from. Sleep has a learned need (switch), where missing sleep comes from, the body clock, a flight plan, a switch for illness and night shifts, and a 16-day trial of one habit. The alarm can come earlier, stay off when already up, and ring on the iPhone. Training has a rest timer, a buzz on zone change and last time's numbers. The coach looks like Messages, draws charts, looks up older days (switch), keeps talks and shows what was sent. Also a battery forecast, a buzz on calls, more widgets and controls, and an optional password for backups. Food is out, drinks stay.
Not tried on a real band or iPhone yet: alarm, calls, rest and zone buzz, widgets and controls, the coach with a real key.

**0.12 (26 December 2026).** A new frame. The page is a panel with round corners above a bar with five equal places: Today, Overview, Coach, Training and the plus. A sidebar holds Health, the entries, the alarm, the band and the settings; it opens by pulling the page aside or tapping the name. The header has a small day bar and a ring for the battery. Settings are one line each. The theme can be picked, light mode has stronger colors, the weather moves quietly on every page, the coach has a background, and three cards (plan, tonight, workouts) carry a soft glow with grain.

Still to come:

1. **Real bands.** Try all of it with a real WHOOP. The alarm on a 5.0 or MG is experimental.
2. **Looks.** Rounds of feedback on the pages, the Mac menu, the widgets.
3. **Finish.** Name, icon, own pictures of the bands, README for GitHub.

## What noop's users ran into

December 2026: all 831 issues and 2,173 pull requests of ryanbr/noop, sorted by topic, the most discussed ones read in full.

| What they wrote | Here |
|---|---|
| Too many pages, hard to understand (2463, 2711) | Three scores first, everything else one tap away, no menu of features |
| Charts can't be read exactly (2942, 2610, 1855) | A finger on a chart gives time and value, durations are in hours and minutes |
| Order of the sleep stages, needless legend (2534, 1536) | Awake, REM, light, deep from top to bottom, named at the side |
| Home and the page behind it differ (386, 110, 2219) | Both read the same stored result |
| A night is cut at a short wake (1657, 2849) | All parts of a night are joined, the gap counts as awake. Joining small fragments (pull request 1605) is not taken over, it was still an experiment |
| Clock change (2517, 2852) | Days have their real length of 23 or 25 hours |
| The band doesn't come back overnight (1413, 1997) | The wait after a refusal is shorter than the time iOS gives an app in the background, and opening the app tries again |
| Strain too high on easy days (2438, 2006) | Still to be checked with a real band |

## Working on it

`xcodegen generate` makes the Xcode project from `project.yml`. Each package has its own checks: `swift test` in its folder.
`swift run vault-bench` in `Packages/Vault` repeats the measurements above.
