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
  speed, gear, lock-up, load, throttle and boost, with temperatures along the bottom.
  Boost is an estimate worked out from airflow, since the engine has no manifold
  pressure sensor. Turn the phone sideways for a dash-mount layout.
* **Your own pages**: swipe sideways from the Dash. Each page holds the gauges you pick,
  small or wide; tap Edit, then press and drag to arrange them.
* **Data**: every value the app decodes, in imperial units. Most come from Toyota's
  `21 xx` data blocks on the engine computer.
* **Codes**: stored, pending and permanent fault codes, the VIN and the calibration ids.
  **Clear codes** asks first. It clears the stored and pending codes, the freeze frame and
  the monitors' results on the engine computer and puts the check-engine lamp out; a
  fault that is still there sets its code again, and permanent codes stay until the truck
  has checked itself.
* **Log**: record a drive. You tick what to record by name (engine basics, knock, misfire
  counts and so on). A recording is a CSV with one row per pass and each block's raw
  reply in it, with a `.meta.json` beside it. It carries on with the app in the
  background or the phone locked. Recordings are kept by day, can be shared, and show in
  the Files app. The raw traffic with the adapter is here too.

## Using it

1. Plug the adapter in and turn the ignition on.
2. Do not pair the adapter in iOS Settings. Open the app, tap **Connect** and allow
   Bluetooth. Close other OBD apps first: only one app can hold the adapter.
3. Or tap **Demo** to run without an adapter.

## Build

GitHub Actions builds every push on a hosted Apple silicon runner with Xcode 27
(`.github/workflows/build.yml`). Each run tests the library, builds the app, and saves
Simulator screenshots and an unsigned `.ipa` as artifacts.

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
`com.mismacku.pin16`.

To work on it locally:

```sh
cd OBDCore && swift test    # the library's tests: macOS or Linux, no Xcode needed
xcodegen generate           # on a Mac with Xcode 27: writes Pin16.xcodeproj
```

The second command needs [XcodeGen](https://github.com/yonaskolb/XcodeGen).

## Layout

```
OBDCore/    Swift package: adapter session, parsing, decode rules, the allowlist of requests
App/        the SwiftUI app and the Bluetooth link
ci/         scripts the workflow runs
```
