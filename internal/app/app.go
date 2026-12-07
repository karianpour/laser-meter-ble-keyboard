package app

import (
	"bufio"
	"errors"
	"flag"
	"fmt"
	"io"
	"math"
	"os"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
	"unicode"

	"charm.land/huh/v2"
	"github.com/example/laser-meter-ble-keyboard/internal/device"
	"github.com/example/laser-meter-ble-keyboard/internal/feedback"
	"github.com/example/laser-meter-ble-keyboard/internal/keyboard"
	"tinygo.org/x/bluetooth"
)

const restartExitCode = 75

var errScanStopTimedOut = errors.New("Bluetooth scan did not stop")

type options struct {
	scanTimeout time.Duration
	format      string
	dryRun      bool
	list        bool
	device      string
}

type discovered struct {
	address    string
	name       string
	rssi       int
	profile    device.Profile
	bleAddress bluetooth.Address
}

type scanResults struct {
	supported   []discovered
	unsupported []discovered
}

type scanEntries map[string]discovered

func (entries scanEntries) record(entry discovered) {
	previous := entries[entry.address]
	profile, supported := device.Find(entry.name)
	if supported {
		entry.profile = profile
	} else if previous.profile.ID != "" || strings.TrimSpace(entry.name) == "" {
		entry.name, entry.profile = previous.name, previous.profile
	}
	entries[entry.address] = entry
}

func (entries scanEntries) results() scanResults {
	var results scanResults
	for _, entry := range entries {
		if entry.profile.ID == "" {
			results.unsupported = append(results.unsupported, entry)
		} else {
			results.supported = append(results.supported, entry)
		}
	}
	for _, group := range [][]discovered{results.supported, results.unsupported} {
		sort.Slice(group, func(i, j int) bool {
			if group[i].name == group[j].name {
				return group[i].address < group[j].address
			}
			return group[i].name < group[j].name
		})
	}
	return results
}

func Run(args []string) int {
	options, err := parseFlags(args)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 2
	}
	printBanner(options)

	adapter := bluetooth.DefaultAdapter
	if err := adapter.Enable(); err != nil {
		fmt.Fprintln(os.Stderr, "✗ Bluetooth could not be enabled:", err)
		fmt.Fprintln(os.Stderr, "  Check that Bluetooth is on and that this terminal has the required permission.")
		return 1
	}

	devices, err := scan(adapter, options.scanTimeout)
	if errors.Is(err, errScanStopTimedOut) {
		fmt.Println("⚠ Bluetooth scan appears stuck; restarting the Bluetooth session…")
		return restartExitCode
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "✗ Scan failed:", err)
		return 1
	}
	if options.list {
		printDevices(devices.supported)
		return 0
	}

	selected, action := choose(devices, options.device, promptMenu)
	if action == "quit" {
		return 0
	}
	if action == "restart" || action == "rescan" {
		return restartExitCode
	}
	if selected == nil {
		return 1
	}

	// Huh restores the terminal before the command reader starts. Rescanning
	// restarts the child, which avoids competing readers on stdin and resets BLE.
	input := startInput(os.Stdin)
	for {
		action = connectAndListen(adapter, *selected, options, input)
		switch action {
		case "quit":
			return 0
		case "restart", "rescan":
			return restartExitCode
		case "reconnect":
			continue
		}
	}
}

func parseFlags(args []string) (options, error) {
	var options options
	flags := flag.NewFlagSet("laser-meter-ble-keyboard", flag.ContinueOnError)
	flags.SetOutput(io.Discard)
	flags.DurationVar(&options.scanTimeout, "scan-timeout", 20*time.Second, "how long to scan")
	flags.StringVar(&options.format, "format", "mm", "keyboard format: mm or m")
	flags.BoolVar(&options.dryRun, "dry-run", false, "do not type into the focused application")
	flags.BoolVar(&options.list, "list", false, "list supported meters and exit")
	flags.StringVar(&options.device, "device", "", "choose device by address or advertised name")
	if err := flags.Parse(args); err != nil {
		return options, err
	}
	if options.scanTimeout <= 0 {
		return options, errors.New("--scan-timeout must be positive")
	}
	if options.format != "mm" && options.format != "m" {
		return options, errors.New("--format must be mm or m")
	}
	return options, nil
}

func printBanner(options options) {
	mode := "keyboard output enabled"
	if options.dryRun {
		mode = "DRY RUN — keyboard output disabled"
	}
	fmt.Printf("\n╭──────────────────────────────────────╮\n│       LASER METER · BLE KEYBOARD      │\n╰──────────────────────────────────────╯\n  %s · format: %s\n\n", mode, options.format)
}

func scan(adapter *bluetooth.Adapter, timeout time.Duration) (scanResults, error) {
	fmt.Printf("⌁ Scanning for BLE devices for %s…\n", timeout.Round(time.Second))
	entries := scanEntries{}
	var lock sync.Mutex
	done := make(chan error, 1)
	go func() {
		done <- adapter.Scan(func(_ *bluetooth.Adapter, result bluetooth.ScanResult) {
			entry := discovered{
				address:    result.Address.String(),
				bleAddress: result.Address,
				name:       result.LocalName(),
				rssi:       int(result.RSSI),
			}
			lock.Lock()
			entries.record(entry)
			lock.Unlock()
		})
	}()

	timer := time.NewTimer(timeout)
	select {
	case err := <-done:
		if err != nil {
			return scanResults{}, err
		}
	case <-timer.C:
		adapter.StopScan()
		select {
		case err := <-done:
			if err != nil {
				return scanResults{}, err
			}
		case <-time.After(4 * time.Second):
			return scanResults{}, errScanStopTimedOut
		}
	}
	if !timer.Stop() {
		select {
		case <-timer.C:
		default:
		}
	}
	lock.Lock()
	defer lock.Unlock()
	return entries.results(), nil
}

func printDevices(devices []discovered) {
	if len(devices) == 0 {
		fmt.Println("  No supported laser meters found.")
		return
	}
	fmt.Println("\n  Available laser meters")
	for index, entry := range devices {
		fmt.Printf("  %d. %-14s  %s  RSSI %d dBm\n", index+1, entry.name, entry.address, entry.rssi)
	}
}

type menuPrompt func(title, description string, choices []huh.Option[string]) (string, error)

func promptMenu(title, description string, choices []huh.Option[string]) (string, error) {
	var answer string
	err := huh.NewSelect[string]().Title(title).Description(description).Options(choices...).Value(&answer).Run()
	return answer, err
}

func choose(results scanResults, requested string, prompt menuPrompt) (*discovered, string) {
	devices := results.supported
	if requested != "" {
		for i := range devices {
			if strings.EqualFold(requested, devices[i].address) || strings.EqualFold(strings.TrimSpace(requested), strings.TrimSpace(devices[i].name)) {
				return &devices[i], ""
			}
		}
		fmt.Printf("\n  No supported device matches %q; choose from this scan instead.\n", requested)
	}

	title := "Choose a laser meter"
	if len(devices) == 0 {
		title = "No supported meters found"
		if len(results.unsupported) == 0 {
			title = "No BLE devices were seen during this scan"
		}
	}
	choices := make([]huh.Option[string], 0, len(devices)+4)
	byAddress := make(map[string]*discovered, len(devices))
	for index := range devices {
		entry := &devices[index]
		label := fmt.Sprintf("%s  ·  %s  ·  RSSI %d dBm", entry.name, entry.address, entry.rssi)
		choices = append(choices, huh.NewOption(label, entry.address))
		byAddress[entry.address] = entry
	}
	if count := len(results.unsupported); count > 0 {
		choices = append(choices, huh.NewOption(fmt.Sprintf("View unsupported devices (%d)", count), "unsupported"))
	}
	choices = append(choices,
		huh.NewOption("↻ Scan again", "rescan"),
		huh.NewOption("⟳ Restart Bluetooth", "restart"),
		huh.NewOption("Quit", "quit"),
	)

	for {
		answer, err := prompt(title, "Use ↑/↓ (or j/k), then Enter. Esc cancels.", choices)
		if err == nil && answer == "unsupported" {
			err = viewUnsupported(results.unsupported, prompt)
			if err == nil {
				continue
			}
		}
		if err != nil {
			if !errors.Is(err, huh.ErrUserAborted) {
				fmt.Fprintln(os.Stderr, "✗ Device selector failed:", err)
			}
			return nil, "quit"
		}
		if entry := byAddress[answer]; entry != nil {
			return entry, ""
		}
		return nil, answer
	}
}

func viewUnsupported(devices []discovered, prompt menuPrompt) error {
	const pageSize = 6
	for start := 0; ; {
		end := min(start+pageSize, len(devices))
		title := fmt.Sprintf("Unsupported devices (%d–%d of %d)", start+1, end, len(devices))
		var description strings.Builder
		description.WriteString("These advertisements did not match a supported meter profile.")
		for _, entry := range devices[start:end] {
			name := strings.TrimSpace(entry.name)
			if name == "" {
				name = "(no name advertised)"
			} else {
				name = strings.Map(func(r rune) rune {
					if unicode.IsPrint(r) {
						return r
					}
					return '�'
				}, name)
			}
			fmt.Fprintf(&description, "\n%s  ·  %s  ·  RSSI %d dBm", name, entry.address, entry.rssi)
		}

		choices := []huh.Option[string]{huh.NewOption("Back", "back")}
		if end < len(devices) {
			choices = append(choices, huh.NewOption("Next page", "next"))
		}
		if start > 0 {
			choices = append(choices, huh.NewOption("Previous page", "previous"))
		}
		answer, err := prompt(title, description.String(), choices)
		if err != nil {
			return err
		}
		switch answer {
		case "next":
			start = end
		case "previous":
			start -= pageSize
		default:
			return nil
		}
	}
}

func connectAndListen(adapter *bluetooth.Adapter, selection discovered, options options, input <-chan string) string {
	fmt.Printf("\n↗ Connecting to %s (%s)…\n", selection.profile.DisplayName, selection.address)
	peripheral, err := adapter.Connect(selection.bleAddress, bluetooth.ConnectionParams{})
	if err != nil {
		fmt.Println("✗ Connection failed:", err)
		return "rescan"
	}
	defer peripheral.Disconnect()
	characteristic, err := measurementCharacteristic(peripheral, selection.profile)
	if err != nil {
		fmt.Println("✗ Could not prepare measurement subscription:", err)
		return "rescan"
	}

	measurements := make(chan float64, 8)
	err = characteristic.EnableNotifications(func(raw []byte) {
		value, decodeErr := selection.profile.Decode(raw)
		if errors.Is(decodeErr, device.ErrNotMeasurement) {
			return
		}
		if decodeErr != nil {
			fmt.Printf("⚠ Ignored invalid %s packet: %v\n", selection.profile.DisplayName, decodeErr)
			return
		}
		select {
		case measurements <- value:
		default:
			fmt.Println("⚠ Measurement queue full; dropping an older update.")
		}
	})
	if err != nil {
		fmt.Println("✗ Subscription failed:", err)
		return "rescan"
	}
	if command := selection.profile.StartCommand; len(command) > 0 {
		// On Linux the library exposes BlueZ's default write via WriteWithoutResponse.
		write := characteristic.WriteWithoutResponse
		if writer, ok := any(characteristic).(io.Writer); ok {
			write = writer.Write
		}
		n, err := write(command)
		if err == nil && n != len(command) {
			err = io.ErrShortWrite
		}
		if err != nil {
			fmt.Printf("✗ Could not start measurement transfer on %s: %v\n", selection.name, err)
			return "rescan"
		}
	}

	fmt.Printf("✓ Connected to %s. Listening for measurements.\n", selection.profile.DisplayName)
	fmt.Println("  Commands: [r]econnect · [s]can/select · [R]estart Bluetooth · [q]uit")
	for {
		select {
		case metres := <-measurements:
			output := format(metres, options.format)
			fmt.Printf("\n  📏 %.4f m  →  %s%s\n", metres, output, map[bool]string{true: "  (dry run)", false: ""}[options.dryRun])
			if !options.dryRun {
				if err := keyboard.TypeAndSubmit(output); err != nil {
					fmt.Println("  ✗ Could not type measurement:", err)
				} else {
					feedback.Beep()
				}
			}
		case line, ok := <-input:
			if !ok {
				return "quit"
			}
			switch strings.TrimSpace(line) {
			case "r", "reconnect":
				fmt.Println("↻ Reconnecting…")
				return "reconnect"
			case "s", "scan":
				return "rescan"
			case "R", "restart":
				return "restart"
			case "q", "quit":
				return "quit"
			case "", "help", "h":
				fmt.Println("  Commands: r reconnect · s scan/select · R restart Bluetooth · q quit")
			default:
				fmt.Println("  Unknown command. Press Enter for help.")
			}
		}
	}
}

func measurementCharacteristic(peripheral bluetooth.Device, profile device.Profile) (*bluetooth.DeviceCharacteristic, error) {
	services, err := peripheral.DiscoverServices([]bluetooth.UUID{profile.ServiceUUID})
	if err != nil {
		return nil, fmt.Errorf("discover service: %w", err)
	}
	for _, service := range services {
		if service.UUID() != profile.ServiceUUID {
			continue
		}
		characteristics, err := service.DiscoverCharacteristics([]bluetooth.UUID{profile.CharacteristicUUID})
		if err != nil {
			return nil, fmt.Errorf("discover characteristic: %w", err)
		}
		for index := range characteristics {
			if characteristics[index].UUID() == profile.CharacteristicUUID {
				return &characteristics[index], nil
			}
		}
	}
	return nil, fmt.Errorf("measurement characteristic %s was not found", profile.CharacteristicUUID)
}

func format(metres float64, style string) string {
	if style == "m" {
		return fmt.Sprintf("%.3f", metres)
	}
	return strconv.FormatInt(int64(math.Round(metres*1000)), 10)
}

func startInput(reader io.Reader) <-chan string {
	lines := make(chan string)
	go func() {
		defer close(lines)
		scanner := bufio.NewScanner(reader)
		for scanner.Scan() {
			lines <- scanner.Text()
		}
	}()
	return lines
}
