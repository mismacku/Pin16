# pin16-report

A command-line program that reads Pin16's recordings with the same code the app uses
(OBDCore): it makes a drive's summary, writes its report page, finds the drives that
still need one, and lists the bits that changed in a block's replies. It only reads
recordings already on disk; it never talks to a truck or an adapter.

It is made to be run by a script: plain subcommands, no prompts, JSON on stdout where
noted, messages on stderr, and the exit code says how it went.

| Exit code | Meaning |
|-----------|---------|
| 0 | Done. |
| 1 | It failed: a file is missing, not downloaded from iCloud, or cannot be read or written. |
| 2 | The command line was wrong. |

## Getting it

GitHub builds it for Linux x86_64 (`.github/workflows/report-tool.yml`) on every push to
`main` that touches `OBDCore/`, `Tools/` or the workflow, and publishes it as the one
asset of the release tagged `report-tool`. No login is needed:

```
curl -fsSL -o pin16-report.tar.gz \
  https://github.com/<owner>/<repo>/releases/download/report-tool/pin16-report-linux-x86_64.tar.gz
tar -xzf pin16-report.tar.gz
pin16-report/pin16-report --version
```

The archive holds one folder, `pin16-report/`, with the program, the
`OBDCore_OBDCore.resources` folder (the rules file; it must stay beside the program) and
`VERSION` (the commit and date it was built from). The Swift runtime is linked in, so it
runs on Ubuntu 24.04 or later with nothing else installed. Unpack it anywhere and run it
from anywhere; a link to it on the `PATH` works too.

To build it yourself (Swift 6, Linux or macOS):

```
cd Tools/pin16-report
swift build -c release --static-swift-stdlib     # on macOS, leave out --static-swift-stdlib
.build/release/pin16-report --help
./smoke-test.sh .build/release                   # runs every command on a made-up drive
```

## The folder it works on

The folder the app copies recordings to: one folder per day, each recording a CSV with
its side files beside it.

```
<folder>/2026-11-14/drive-0815.csv                 the recording
<folder>/2026-11-14/drive-0815.csv.meta.json       how it was made, and whether it ended cleanly
<folder>/2026-11-14/drive-0815.gps.csv             side files: GPS track, motion, marks
<folder>/2026-11-14/drive-0815.summary.json        the drive summary (the app makes it and copies it here)
<folder>/2026-11-14/drive-0815.report.html         the report page (this tool)
<folder>/_notes/...                                the Mac side's own; never scanned
```

A recording is a `.csv` with one dot in its name, as the app defines one. iCloud Drive
leaves a hidden `.<file>.icloud` in place of a file it has not downloaded yet; the tool
counts such a file as there but unreadable, and says so.

## Commands

### summary

```
pin16-report summary <recording.csv> [--save]
                     [--pedal-released X --pedal-floored Y] [--fuel-correction Z]
```

Makes the recording's drive summary and prints it as JSON, exactly the bytes of a saved
`<name>.summary.json`. `--save` also writes that file beside the recording, replacing
one already there.

The pedal's two readings and the fuel correction come from the options when given, and
otherwise from the summary already saved beside the recording (even one made by an older
version), so a summary the phone made with the owner's settings is not made again with
the standard ones. With neither, the standard settings are used.

```
$ pin16-report summary ~/Drives/2026-11-14/drive-0815.csv --save > /dev/null
$ pin16-report summary drive-0815.csv | jq '.miles, .mpg'
14.6
15.1
```

### page

```
pin16-report page <recording.csv> [--notes <file>] [--earlier <summary.json> ...] [--out <file>]
```

Writes the recording's report page and prints the path it wrote. The summary is the one
saved beside the recording if it is current (made by this version of the arithmetic),
and otherwise is made now with the saved settings, as `summary` would, without being
saved. A saved summary from before misfire counts were kept, of a recording that read the
misfire monitor, has them filled in from the recording for the page, the rest as saved;
so does an earlier drive's summary with its recording beside it.

- `--notes`: a plain UTF-8 text file written about the drive, shown on the page.
- `--earlier`: any number of saved summaries of earlier drives, to compare with. They
  may be given after one `--earlier` or each after its own; the tool puts them oldest
  first by when each drive started.
- `--out`: where to write the page. By default `<name>.report.html` beside the recording.

```
$ pin16-report page ~/Drives/2026-11-14/drive-0815.csv \
    --notes ~/Drives/_notes/drive-0815.txt \
    --earlier ~/Drives/2026-12-05/*.summary.json
/Users/me/Drives/2026-11-14/drive-0815.report.html
```

### scan

```
pin16-report scan <folder> [--json] [--needs-report]
```

Lists every recording directly in the folder or in a folder inside it (one level, as
the day folders are), oldest first. Folders whose names start with `_` or `.` are
skipped. Without `--json` it prints a table for reading.

`--needs-report` lists only the recordings with no report page or one older than the
recording or its summary. That includes recordings not downloaded yet
(`"downloaded": false`): download them (on a Mac, `brctl download <path>`) before
running `summary` or `page` on them.

With `--json`, an array with these keys, always all present (null when not known):

| Key | |
|-----|-|
| `path` | The CSV's full path (where it will be, if not downloaded). |
| `day` | The name of the folder it is in. |
| `name` | The recording's name, the CSV's name without `.csv`. |
| `downloaded` | False when only iCloud's placeholder is there. |
| `started` | From the sidecar: `"2026-11-14T08:15:04.118000-07:00"`. |
| `finishedCleanly` | False when the sidecar has no end: the app was closed or the phone died. |
| `bytes` | The CSV's size (for a placeholder, as iCloud records it, if it does). |
| `hasCurrentSummary` | A summary made by this version is beside it. |
| `hasReport` | A report page is beside it. |
| `reportOutdated` | The page is older than the recording or its summary. |
| `needsReport` | No page, or an outdated one. |
| `notDownloaded` | The names of its files that are only placeholders. |

```
$ pin16-report scan ~/Drives --needs-report --json | jq -r '.[] | select(.downloaded) | .path'
/Users/me/Drives/2026-11-14/drive-0815.csv
```

### changes

```
pin16-report changes <recording.csv> [--block 2125] [--max-per-byte N] [--json]
```

The raw material for finding on/off signals that are not named yet. For one block (or
every block), each moment its reply changed: seconds in, the byte's index into the
reply as the recording holds it (counting from 0, the echoed block id included), the old
and new value in hex, and the bits that turned on and off, as their values in the byte
(32 for 0x20). A byte that changed more than `--max-per-byte` times (40 unless given)
is a measured value, not a switch, and is given only as how many times it changed,
which bits, and when first and last.

A paced recording carries a block's reply until it is read again, so a time here is when
the change was first seen, which can be a few seconds after it happened for a block
read seldom. A row where the block did not answer is passed over.

```
$ pin16-report changes drive-0815.csv --block 2125
drive-0815: 1838.0 s

block 2125: 1214 rows with a reply
    410.000 s  byte  2  00 -> 01  on 0x01
    505.500 s  byte  2  01 -> 00  off 0x01
  byte  5: changed 312 times (bits 0x3f), from 2.125 s to 1836.250 s
```

With `--json`: `{recording, seconds, maxPerByte, blocks: [{block, rows, lengthChanges,
bytes: [{byte, count, bitsChanged, first, last, listed, changes: [{at, old, new, on,
off}]}]}]}`, where `changes` is empty when `listed` is false.

### demo

```
pin16-report demo <folder>
```

Writes a made-up recording, two minutes of the app's demo drive with three full-throttle
pulls and one mark, to `<folder>/2026-11-14/demo-0815.csv` with its sidecar and marks
file, and prints the CSV's path. It is written the way the app writes a recording, from
a fixed start time, so every run writes the same bytes. It refuses to write over a demo
already there. None of it was measured; it is for trying the other commands.

```
$ csv=$(pin16-report demo /tmp/drives)
$ pin16-report summary "$csv" --save > /dev/null && pin16-report page "$csv"
/tmp/drives/2026-11-14/demo-0815.report.html
```

### --version, --help

`--version` prints the tool's version and, for a packaged build, the commit and date it
was built from. `--help` prints the commands.
