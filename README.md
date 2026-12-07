# Laser Meter BLE Keyboard — Design

## Purpose

Create a standalone Go command-line application that receives measurements from
supported Bluetooth Low Energy laser meters and types the measurement into the
currently focused application, followed by Enter. The directory is deliberately
self-contained so it can later become its own Git repository, tentatively named
`laser-meter-ble-keyboard`.

## Run it

From this directory:

```sh
go run ./cmd/laser-meter-ble-keyboard --dry-run
```

Remove `--dry-run` only after verifying measurements and granting the necessary
OS input permission. Device selection is an arrow-key radio-style list: use
Up/Down (or `j`/`k`) and Enter. The interactive session accepts `r` to
reconnect, `s` to scan/select again, `R` to terminate and relaunch its
Bluetooth child process, and `q` to quit. Scanning again restarts that child
first, so both Bluetooth and terminal-input state start clean. A scan that
cannot stop within four seconds is also restarted automatically, which recovers
from the Bluetooth-stack hang observed in the proof of concept.

Choose **View unsupported devices** to see the advertised name, Bluetooth
identifier, and signal strength of each device the scan could not match to a
meter profile. **Back** returns to the meter menu with the same results. If the
scan saw no BLE devices, the menu says so and offers **Scan again**.

After a measurement has been typed and Enter has been sent, the CLI plays one
confirmation beep. On macOS this is the system alert sound; Windows uses its
native notification beep; Linux emits the terminal bell (whose audibility is
controlled by the terminal and desktop settings).

Useful alternatives:

```sh
go run ./cmd/laser-meter-ble-keyboard --list
go run ./cmd/laser-meter-ble-keyboard --device TLM165s --format m
go build -o laser-meter-ble-keyboard ./cmd/laser-meter-ble-keyboard
```

## Releases

Published binaries belong in GitHub Releases, rather than in the source tree.
Pushing a version tag such as `v0.1.0` runs the release workflow, which builds
native binaries for macOS Apple Silicon, macOS Intel, Linux x64, and Windows
x64. It publishes those files with `SHA256SUMS.txt` as a GitHub Release.

```sh
git tag v0.1.0
git push origin v0.1.0
```

Download the matching asset from the repository's **Releases** page and verify
it against the published checksum before running it. macOS may require the
user to approve an unsigned downloaded app in System Settings before first use.

The first supported devices are:

| Device | BLE advertised name | Measurement source | Decoder |
| --- | --- | --- | --- |
| Leica DISTO | `DISTO 24252842` | Leica measurement notification characteristic (UUID to be confirmed from the existing commented configuration) | First 4 bytes as little-endian IEEE-754 `float32`, in metres |
| Bosch GLM 50 C | `Bosch GLM50C x5641` | AutoSync over the Bosch measurement characteristic | Single-distance readings in metres ([GLM 50 C protocol reference](https://github.com/tonygloaguen/GLM_tools#readme)) |
| TLM165s | `TLM165s ` (including the currently observed trailing space) | Service `0000cafe-0000-1000-8000-00805f9b34fb`, characteristic `0000fff2-0000-1000-8000-00805f9b34fb` | `<DT…>` ASCII payload parsed as metres |

The TLM name should be matched after trimming surrounding whitespace, while the
original advertised name remains visible to the user.

## User experience

Default invocation:

```text
laser-meter-ble-keyboard
```

1. Enable the local Bluetooth adapter.
2. Scan for a bounded period (for example, 15–20 seconds).
3. Group advertisements by Bluetooth identifier and match supported meters by name.
4. Show supported meters in the selection menu and offer a read-only list of
   other devices seen during the scan.
5. If exactly one device is found, still display it and select it only after a
   clear confirmation or an explicit documented auto-select option.
6. Connect to the selected device, discover its service and characteristic, and
   subscribe to notifications.
7. For each valid measurement, print both metres and whole millimetres, then
   type the configured output into the focused application and press Enter.
8. Keep running until Ctrl+C. On exit, unsubscribe/disconnect where supported
   and report any cleanup error without hiding the original error.

Proposed non-interactive options:

```text
--device <address-or-name>   Select a discovered supported device
--scan-timeout <duration>    Scan duration; default 20s
--format <mm|m>              Keyboard output; default mm (integer)
--dry-run                    Print decoded output, never synthesize keys
--list                       Scan and print supported devices, then exit
```

`--dry-run` is important for safely verifying Bluetooth support and decoding
before granting accessibility/input permissions or typing into another program.

## Proposed architecture

```text
cmd/laser-meter-ble-keyboard/main.go
                 |
                 v
              internal/app
       (CLI flow, selection, lifecycle)
          /          |           \
         v           v            v
internal/ble   internal/device  internal/keyboard
(adapter,      (supported       (platform-neutral
 scan, connect) profiles,        interface)
                decode)
                                  |
                                  v
                       internal/keyboard/<os>
                       (darwin, windows, linux implementations)
```

Core interfaces should keep operating-system and BLE-library details out of the
application flow:

```go
type DeviceProfile interface {
    ID() string
    MatchesAdvertisement(name string) bool
    Subscribe(device BLEDevice, onMeasurement func(Measurement)) error
}

type Keyboard interface {
    TypeAndSubmit(text string) error
}
```

The BLE package will own adapter enablement, scanning, scan cancellation,
connection, service discovery, and notification subscription. Device profiles
will own the expected UUIDs and payload decoding. The application layer will
format the decoded measurement and pass it to `Keyboard`.

## Device profiles

### TLM165s

- Match the trimmed advertised name `TLM165s`.
- Discover only service `0000cafe-0000-1000-8000-00805f9b34fb`.
- Subscribe to characteristic `0000fff2-0000-1000-8000-00805f9b34fb`.
- Require an ASCII payload beginning with `<DT` and ending with `>`.
- Parse the substring between those markers as a decimal metre value.
- Invalid packets are logged and ignored; they must not terminate the process.

### Leica DISTO

- Match advertised name `DISTO 24252842`.
- Re-use the Leica service and characteristic UUIDs from the existing PoC once
  they are identified/verified; they are not currently active in the PoC.
- Require at least four notification bytes.
- Decode the first four bytes as a little-endian IEEE-754 `float32` metre value.
- Validate that the result is finite and non-negative before emitting it.

The implementation should make adding another meter a new profile, not a new
branch throughout the CLI and BLE code.

## Cross-platform strategy

Use Go and a BLE library with native macOS, Windows, and Linux back ends (the
PoC currently uses `tinygo.org/x/bluetooth`; compatibility must be tested on
all three targets before committing to it). BLE support is an environmental
requirement: a machine needs a compatible adapter, OS Bluetooth permission, and
the corresponding native stack available.

Keyboard injection must be platform-specific. It must not retain the PoC's
single `keybd_event` implementation as an assumed universal solution.

| OS | Keyboard backend approach | Permissions / packaging concern |
| --- | --- | --- |
| macOS | Native CGEvent-based key events or a maintained Go wrapper | Accessibility/Input Monitoring permission; signed/notarized distribution may improve the permission experience |
| Windows | `SendInput` through the Windows API | Desktop-session restrictions and security software may block synthetic input |
| Linux | Backend selected by session type: X11 injection for X11; a documented Wayland-compatible method where available | Wayland intentionally restricts global input injection; may require a portal, compositor-specific setup, or offer clipboard-only/dry-run fallback |

Build tags will select exactly one keyboard implementation, for example
`keyboard_darwin.go`, `keyboard_windows.go`, and `keyboard_linux.go`. The common
keyboard interface remains testable using a fake implementation. A platform
backend that cannot safely inject keys must return an actionable error rather
than silently dropping measurements.

## Measurement formatting

The internal representation is metres as `float64`.

- Default keyboard value: nearest whole millimetre, e.g. `1.2345 m` becomes
  `1235` followed by Enter.
- `--format m`: fixed, documented decimal precision in metres (recommended:
  three decimal places), using `.` independent of the host locale.
- Print the raw decoded value and the final keyboard value in verbose logging.
- Reject NaN, infinity, malformed packets, and negative values.

## Reliability and safety

- Never call `log.Fatal` from a notification callback; a bad BLE packet affects
  only that packet.
- Deduplicate advertisements by Bluetooth address and retain the most recent
  name/RSSI details for the selection list.
- Stop scanning before connection; use contexts/timeouts for scanning,
  connecting, discovery, and shutdown.
- Serialize keyboard writes so rapid notifications cannot interleave keypresses.
- Display connection, subscription, decoding, and input-injection failures with
  a device/profile-specific message.
- Do not persist device addresses or measurements in the first version.
- Avoid logging measurements unless normal CLI output or an explicit verbose
  mode calls for it.

## Testing plan

- Unit tests for TLM parsing, Leica float decoding, malformed payloads,
  rounding, and format output.
- Unit tests for name matching, including the TLM trailing-space advertisement.
- Unit tests for selection behavior and the keyboard serialization layer using
  fakes.
- BLE integration testing with each physical meter on macOS, Windows, and
  Linux, including reconnect after the meter or adapter goes out of range.
- Manual keyboard injection checks in a harmless text editor on each OS.
- CI: cross-compile and run platform-independent tests for all three OSes;
  actual BLE and input injection remain hardware/manual integration tests.

## Delivery phases

1. Scaffold the independent Go module and CLI; implement scan/list/select with
   a fake BLE adapter for tests.
2. Add the TLM165s profile and a `--dry-run` notification path.
3. Add and verify the Leica profile against hardware.
4. Implement and validate native keyboard backends per OS.
5. Add packaging, release builds, user permission/setup documentation, and move
   this directory into its dedicated Git repository.

## Open decisions before implementation

- Confirm Leica's advertised name and the exact service/characteristic UUIDs.
- Decide whether a single discovered device should require confirmation or be
  selected automatically by default.
- Decide the Linux support contract, particularly for Wayland: native injection
  where supported, clipboard fallback, or X11-only initial support.
- Choose and validate the BLE dependency on real macOS, Windows, and Linux
  hardware.
