# Laser Meter BLE Keyboard

## macOS menu bar app

Laser Meter Keyboard runs on macOS 13 or later on Apple Silicon and Intel. Download
`Laser-Meter-Keyboard-macOS.zip` from a release that includes the app, or build it
locally with the macOS command-line developer tools:

```sh
./macos/build-app.sh
open "macos/build/Laser Meter Keyboard.app"
```

For development in Xcode, open `macos/LaserMeterKeyboard.xcodeproj` and choose
the **LaserMeterKeyboard** scheme. The default build uses ad hoc signing, so macOS can
require fresh Accessibility permission after a rebuild. If you have a code-signing
identity, set `LASER_METER_SIGNING_IDENTITY` to that identity when building to use
the same signer across updates.

1. Click the laser meter icon in the menu bar and choose **Find Meter…**. Allow Bluetooth
   access when macOS asks. The picker scans for 20 seconds by default. Select a
   supported meter and click **Connect**. A checkmark means it is ready to send readings.
2. **Enable Keyboard Output** is on by default. Switch it off to keep receiving
   readings in the menu. To grant typing permission, choose **Open Accessibility Settings…**.
   Enable **Laser Meter Keyboard** under **Privacy & Security → Accessibility**.
   If it is missing, click **+** and select the copy of the app you run.
   After granting access, reopen the app if its menu still asks for permission.
   Close the meter menu, click the destination field, and take a new measurement.
   Each distance is typed in the selected unit, followed by Return and a confirmation
   sound.
3. Use **Reconnect** after a lost connection, or **Restart Bluetooth Session** to
   start a fresh scan. Output format, keyboard output and scan duration persist across launches.

### Last reading updates, but the Mac does not type after a build change

When **Last reading** updates, the meter is connected. If **Enable Keyboard
Output** is on and the menu still asks to “allow this app to control this
computer,” macOS may have an Accessibility approval for an older copy with the
same name. A rebuild or a switch between the direct download and a signed
archive can cause this.

1. Quit any other running copy of Laser Meter Keyboard. In the copy you intend
   to use, choose **Show This App in Finder**. Finder selects the exact app.
2. Choose **Open Accessibility Settings…** in the meter menu. Under **System
   Settings → Privacy & Security → Accessibility**, select the old **Laser Meter
   Keyboard** entry and click **−**. Leave other apps’ permissions alone.
3. Add the app Finder selected to the Accessibility list and switch it on.
   You can drag the selected app into the list. To use the **+** button instead,
   select the app in Finder and press **⌥⌘C** to copy its path. Click **+** in
   Accessibility, press **⇧⌘G**, paste the path, press Return, and click **Open**.
4. **Quit and reopen that same copy** to pick up the new approval. Use **Quit and
   Reopen App…** in the meter menu, or quit and double-click the selected app
   in Finder. Then choose **Find Meter…** and reconnect.
5. Click into a blank TextEdit document and take a **new** measurement with the
   meter menu closed. The number should appear in the document followed by Return.

### Add a meter to the device table

Open **Device Profiles…** to see the built-in TLM165s, Leica DISTO and Bosch GLM
50 C entries. To register another unit with a known protocol, select a row,
choose **Duplicate…**, and enter its advertised name. You can also select an
unrecognized device under **Find Meter… → Show other nearby devices → Add
Profile…**. This fills in its discovery details. Use **Copy protocol from** if
another meter uses the same service, characteristic and packet format.

For a new profile, enter the service UUID, notification characteristic UUID,
measurement format and any optional hexadecimal start command required by the
meter. The app supports TLM distance text, little-endian Float32 metres, Bosch
GLM 50 C distance packets and plain decimal text in metres. A different packet
layout requires a Swift decoder. Name matches ignore case and surrounding spaces.
Use the Bluetooth identifier to match one particular unit, including an unnamed
device. Save the profile, select the device in the picker and click **Connect**.

The app stores custom profiles in
`~/Library/Application Support/Laser Meter Keyboard/profiles.json`. Edits apply
on the next connection. The app and Go CLI share the bundled defaults in
`internal/device/profiles.json`.

## Go command-line application

The standalone Go command-line application receives measurements from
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
| Leica DISTO | `DISTO 24252842` | Leica measurement notification characteristic | First 4 bytes as little-endian IEEE-754 `float32`, in metres |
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
- Use the Leica service and characteristic UUIDs from the bundled device table.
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

- Decide whether a single discovered device should require confirmation or be
  selected automatically by default.
- Decide the Linux support contract, particularly for Wayland: native injection
  where supported, clipboard fallback, or X11-only initial support.
- Choose and validate the BLE dependency on real macOS, Windows, and Linux
  hardware.
