# TacomaOBD

A read-only iPhone gauge and fault-code reader for the 2012 Tacoma (1GR-FE), talking to
the truck through a Bluetooth LE OBD-II adapter (built for the Veepeak OBDCheck BLE).

It reads the same `21 xx` live-data blocks `toyotatune`'s logger reads and decodes them
with the same rules file, so every number on the screen traces back to the evidence in
`toyotatune/truck_capture/`.

**The app only reads.** It never flashes, erases, writes or clears anything on an ECU,
and it has no way to: see `AGENTS.md` and `OBDCore/Sources/OBDCore/ReadOnlyPolicy.swift`.

## Status

Written 2026-12-04. Checked so far, on Linux with Swift 6.3.3:

* `OBDCore` builds with no warnings, also under complete concurrency checking and in
  Swift 6 mode. Its 44 tests pass, including twenty repeated runs and a run under the
  thread sanitizer.
* `App/AppModel.swift` and `App/Presentation.swift` compile and run end to end against
  the demo adapter, using stand-ins for Combine and SwiftUI.

**Not yet compiled:** `App/BLETransport.swift` (CoreBluetooth), the SwiftUI views and
`TacomaOBDApp.swift`. Nothing has run on a phone or the truck. Update this section once
the first build on the runner is green.

## Build

There is no Mac in this project's loop. GitHub Actions builds it on a hosted Apple
silicon runner with Xcode 27 (`.github/workflows/build.yml`, runner label `xcode-27`),
which is free while this repository is public. Every push to `main`:

* runs the `OBDCore` tests on macOS;
* generates the Xcode project from `project.yml` with
  [XcodeGen](https://github.com/yonaskolb/XcodeGen) and builds the app for the Simulator
  and for the phone;
* runs the app in the Simulator on its demo adapter and saves a screenshot of each
  screen (`ci/screenshots.sh`).

Each run leaves three downloads on its page under Artifacts: `screenshots`,
`build-logs` and `TacomaOBD-unsigned`, an `.ipa` that has **not** been signed.

**Getting it onto the phone is not set up yet.** The runner cannot reach a phone, and
iOS will not install an unsigned app. The `.ipa` has to be signed with an Apple account
first, either by the workflow (paid developer program, then TestFlight) or by a
sideloading tool afterwards.

The library's tests need only a Swift toolchain, on macOS or Linux:

```sh
cd OBDCore && swift test
```

On a Mac with Xcode 27, `xcodegen generate` writes `TacomaOBD.xcodeproj`; pick a team
under Signing & Capabilities and run.

## Using it

1. Plug the adapter in and turn the ignition on.
2. Do not pair the adapter in iOS Settings. Open the app and tap **Connect**; allow
   Bluetooth when asked.
3. **Live** shows one tile per field in the rules file, in imperial units. **Codes**
   reads stored, pending and permanent codes, the VIN and the calibration ids. **Log**
   shows every command sent and every reply, and can share them as text.

**Demo** connects to a built-in stand-in adapter instead of the radio. It replays one
real pass from `truck_capture/drive2.csv`, so the app runs in the Simulator. Launching
with `-demo` does the same without a tap, and `-tab codes` (or `live`, `log`) picks the
screen; the screenshot script uses both.

## How it is put together

```
OBDCore/                      Swift package: everything that is not screen or radio
  Sources/OBDCore/
    ReadOnlyPolicy.swift      the lock: the only requests and adapter commands allowed
    ELM327Session.swift       the one conversation with the adapter, one command at a time
    ELMParser.swift           adapter text -> CAN frames -> ISO-TP messages -> the reply
    DecodeRules.swift         Field / Rules: the rules.json format and its arithmetic
    Reads.swift               blocks, fault codes, VIN, calibration ids, port voltage
    Units.swift               metric (rules file) -> imperial (screen)
    DemoAdapter.swift         the stand-in adapter and the captured pass it replays
    Resources/rules.json      copy of toyotatune/truck_capture/rules.json
  Tests/OBDCoreTests/
App/                          the iOS app
  BLETransport.swift          CoreBluetooth link to the adapter
  AppModel.swift              link state, the polling loop, codes, log
  Presentation.swift          titles, decimals and order of the tiles
  LaunchOptions.swift         the -demo and -tab launch arguments
  Views/
ci/                           scripts the workflow runs: build wrapper, Simulator, screenshots
.github/workflows/build.yml   the build on GitHub's Xcode 27 runner
project.yml                   XcodeGen spec
```

What goes over the air, for one pass: `21 01`, `21 03`, `21 04`, `21 05`, `21 51`,
`21 25`, `21 85`, `21 82`, `21 AD`, each to `7E0` and answered from `7E8`. The adapter
runs with CAN headers on (`ATH1`) on ISO 15765-4 CAN, 11-bit, 500 kbaud (`ATSP6`), and
the app does the ISO-TP reassembly itself.

## Where the Toyota knowledge comes from

* `rules.json` is `toyotatune/truck_capture/rules.json`, copied unchanged on 2026-12-04
  (SHA-256 `6418b81aba89dcbc3f0f281afc82300af61a10d9df2a111a13d20126f0041e03`). To pick
  up new fields, copy the file again; a field with no entry in `App/Presentation.swift`
  still gets a tile, under its own name.
* `Field.extract` mirrors `Field.Extract` in `toyotatune/pkg/battlelog/battlelog.go`.
  `DecodeRulesTests` holds it to the values `analyse decode` logged for a real pass.
* The read-only list mirrors `rawReads` in `toyotatune/pkg/ecu/raw.go`.

## Adapter notes

* The Veepeak OBDCheck BLE advertises as `VEEPEAK` (newer batches `VEEPEAK-xxxxxxxx`),
  with serial service `FFF0`: `FFF1` notifies, `FFF2` takes writes. The app matches by
  name (`BLETransport.namePrefixes`) and picks the characteristics by what they can do,
  so other ELM327-style Bluetooth LE adapters should work once their name is on the list.
* Only one app can hold the adapter at a time. Close other OBD apps first.
* A pass is nine requests, one after another. On this class of adapter that is probably
  around a pass a second (an estimate, not yet measured). Fewer blocks per pass is the
  first thing to try if that is too slow.
