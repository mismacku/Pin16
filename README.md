# Pin16

An iPhone gauge and fault-code reader. It talks to a vehicle through a Bluetooth LE
adapter in the 16-pin OBD-II port, which is where the name comes from.

Today it knows one vehicle, the 2012 Toyota Tacoma V6 (1GR-FE), and was written for the
Veepeak OBDCheck BLE adapter.

**The app reads, with one exception: it clears fault codes when you ask it to and
confirm.** It cannot flash or write anything on the ECU. Every other request has to pass
an allowlist of read-only services before it leaves the phone
(`OBDCore/Sources/OBDCore/ReadOnlyPolicy.swift`); the clear is one fixed request that
only the confirmation on the Codes tab can send.

## What it does

* **Dash**: the values watched while driving, large enough to read at a glance: engine
  speed on an arc, then speed, gear and lock-up, boost, engine power and torque, and the
  three temperatures, each with a bar showing how near it is to its limits. Beside the gear
  is how the truck is driving its wheels: 2WD, 4H or 4L. Boost is an
  estimate worked out from airflow, since the engine has no manifold pressure sensor;
  power and torque are estimates too, worked out from fuel flow.
  Turn the phone sideways for a dash-mount layout.
* **Your own pages**: swipe sideways from the Dash. A page holds the gauges you pick,
  small or wide, as a number or as a graph of the last minute (tap Edit, then press and
  drag to arrange them), or one of the app's instruments: Trip, Timers, Power, G-force,
  Inclinometer or Map. **Edit pages** in the Dash's ··· menu adds, removes and reorders
  them. The ··· menu also starts and stops a recording, and holds the page's own actions
  (zero the G-force circle, reset the trip, and so on).
* **Data**: every value the app decodes, in imperial units, grouped (engine, fuel,
  transmission, temperatures, misfires, phone) with a filter along the top and a line of
  each value's last minute beside it. Most come from Toyota's `21 xx` data blocks on the
  engine computer, among them the knock feedback (the retard the engine computer applies
  when it hears knock) and its learned value, the decel fuel cut, and the misfires
  counted on each cylinder in the last few hundred revolutions. Tap a value for its graph over the last ten minutes, with its lowest
  and highest since you reset them.
* **Instruments**: what the app works out from the engine's values, all of it estimated:
  fuel flow and economy with a trip computer (Trip), engine and wheel power (Power), and
  0 to 60 mph, eighth-mile and quarter-mile times (Timers). From the phone itself: a
  G-force circle, pitch and roll (Inclinometer), and a map of where the truck went. Each
  is a page you add to the Dash.
* **Pulls**: full-throttle pulls are found in your recordings and each gets a report:
  speed and engine speed through it, peak estimated boost, power and torque, ignition
  advance, fuel trims, the rise in intake air temperature, and the engine speed at each
  shift. Two pulls can be put side by side.
* **Fuel trims**: a grid of engine speed by load, each cell coloured by the average fuel
  trim the engine computer applied there, built up across drives with the engine warm,
  or for one recording.
* **Fill-ups**: enter the gallons and the odometer at each fill-up. The tank's mpg at the
  pump is shown beside the app's own, and the fuel correction is set from the last three
  tanks.
* **Alarms**: a banner, with a sound, a buzz or a spoken warning as you choose, when
  engine speed, coolant, transmission fluid, intake air or boost passes a limit. The
  limits are yours to set, and they colour the Dash.
* **Codes**: stored, pending and permanent fault codes, the VIN and the calibration ids.
  **Clear codes** asks first. It clears the stored and pending codes, the freeze frame and
  the monitors' results on the engine computer and puts the check-engine lamp out; a
  fault that is still there sets its code again, and permanent codes stay until the truck
  has checked itself. Also here: which emissions monitors have run, the freeze frame
  kept with a code, and the engine computer's own monitor test results.
* **Recordings**: record a drive, from this tab or the Dash's ··· menu. You tick what to record by name (engine basics, knock, misfire
  counts and so on). A recording is a CSV with each block's raw reply in it and a
  `.meta.json` beside it. A row is written each time the engine's values are read, about
  seven times a second; fuel trims and timing are read two or three times a second, and
  the rest every second or two, each carried in its column until it is read again (a
  setting reads every block equally instead, one row a second). The misfire monitor, the
  standard fuel trims, EVAP and pedal-and-load groups are read only while a recording asks
  for them; their values show on the Data tab while it does, and when it plays back. It
  carries on with the app in the background or the phone locked. Recordings are kept by day, can be shared, and show in
  the Files app. With the settings on, the GPS track and the phone's motion are saved
  beside each recording as `.gps.csv` and `.motion.csv`. Open a recording to see it drawn
  across the drive and to play it back on every screen, as if the truck were driving it
  again. Pulls, fuel trims and fill-ups across all recordings are at the top of the tab.
* **Drive summary**: when a recording ends, its fixed numbers are worked out and saved
  beside it as `.summary.json`, and shown at the top of the recording's page: distance,
  estimated mpg, time moving, top speed, the highest of each value worth watching with
  anything past a limit marked, and a line where there is something to say (misfires the
  engine computer counted, fuel trims out of range, pulls, time in four-wheel drive, slow
  reading, the speedometer against GPS). A summary is in the units the screen shows and
  holds no coordinates.
* **Settings**: its own tab. The adapter (connection, voltage at the port, connect
  automatically, the raw traffic with the adapter), the truck (weight, fuel correction,
  accelerator pedal), limits and alarms, what a recording saves, copies, and the app's
  version.
* **Copies**: in Settings, choose a folder once and each finished recording is copied
  there with its side files. Choose a folder in iCloud Drive and the recordings reach
  your other devices by themselves. Nothing in the folder is ever deleted, and files the
  app did not put there are left alone.
* **Mark**: while recording, a Mark button on every Dash page notes the moment, for something
  felt or heard. Marks are kept beside the recording as `.marks.csv`, drawn on its
  graphs, and can be jumped to during playback.
* **Lock Screen and Dynamic Island**: while recording, the recording's clock, the coolant,
  transmission fluid and intake air temperatures, an alarm when one is up, and a Mark
  button, with the phone locked or another app in front.
* **Apple Watch**: a small watch app is a remote control for the recording: Record, Stop
  and a large Mark button (or a double tap of the fingers on watches that have it). It
  talks only to the phone app, never to the adapter.

## Using it

1. Plug the adapter in and turn the ignition on.
2. Do not pair the adapter in iOS Settings. Open the app, tap **Connect** and allow
   Bluetooth. Close other OBD apps first: only one app can hold the adapter. After the
   first time the app goes back to that adapter by itself when it is opened (there is a
   switch for this in the settings).
3. Or tap **Demo** to run without an adapter.

## Build

GitHub Actions builds every push on hosted Apple silicon runners with Xcode 27
(`.github/workflows/build.yml`). Each run tests the library. If the push changed
anything that goes into the app, it then builds the app with its Apple Watch app and its
widget extension inside it, and saves Simulator screenshots of both (the watch ones are
skipped with a notice if the runner has no watchOS Simulator) and an unsigned `.ipa` as
artifacts. A push that only touches writing, the report tool or the library's tests
stops after the tests (`ci/needs-app-build.sh` decides).

Whether the app builds is known in about five minutes. The screenshots, which are most
of the work, are taken afterwards on three Simulators at once and gathered into one
artifact, `screenshots`. `ci/screenshots.sh` has the screens in groups for that; run
with no group named, it takes them all.

A second workflow, `.github/workflows/testflight.yml`, signs the app and uploads it to
TestFlight, which is how it gets onto a phone. It runs only when started by hand
(Actions, then *testflight*, then *Run workflow*) and needs four repository secrets from
an Apple Developer Program account:

| Secret | What it is |
| --- | --- |
| `APPLE_TEAM_ID` | the team id shown under Membership details |
| `ASC_KEY_ID` | the id of an App Store Connect API key with the Admin role |
| `ASC_ISSUER_ID` | the issuer id shown above the list of keys |
| `ASC_KEY_P8` | the whole text of that key's `.p8` file |

The app's record must already exist in App Store Connect under the bundle identifier
`com.mismacku.pin16`. The watch app's bundle identifier is
`com.mismacku.pin16.watchkitapp`; the TestFlight workflow registers it the first time it
signs a build.

Each upload has a version of its own, `MARKETING_VERSION` in `project.yml`: raise the third
number for fixes and the second for anything new before starting the workflow. The build
number is the workflow's run number. The workflow tags each version it uploads (`v0.2.0`)
and refuses one already tagged, so a version is never uploaded twice.

To work on it locally:

```sh
cd OBDCore && swift test    # the library's tests: macOS or Linux, no Xcode needed
xcodegen generate           # on a Mac with Xcode 27: writes Pin16.xcodeproj
```

Building it needs the watchOS platform in Xcode (`xcodebuild -downloadPlatform watchOS`).

The second command needs [XcodeGen](https://github.com/yonaskolb/XcodeGen).

## Reports on a computer

`Tools/pin16-report` is a command-line program that reads recordings with the same code
the app uses. Pointed at the folder the app copies to, it lists the recordings that still
need a report (`scan`), makes a recording's summary (`summary`), writes its report page
(`page`: one HTML file beside the recording, with no script and nothing fetched, so it
opens in the Files app), and prints each change of a block's raw reply (`changes`), which
is how a signal nothing has named yet gets found. `Tools/pin16-report/README.md` has
each command with an example.

The `report-tool` workflow builds it for Linux x86_64 on every push that touches it and
publishes the package as the one asset of a release tagged `report-tool`, so it can be
downloaded and run with nothing installed.

## Layout

```
OBDCore/    Swift package: adapter session, parsing, decode rules, the allowlist of requests
App/        the SwiftUI app and the Bluetooth link
Watch/      the watch app: a remote control for a recording
Widgets/    the Lock Screen and Dynamic Island view of a recording
Shared/     what the app and the widgets both use
Tools/      pin16-report, the command-line program for reports
ci/         scripts the workflow runs
```
