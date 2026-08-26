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
	address string
	name    string
	rssi    int
	profile device.Profile
	result  bluetooth.ScanResult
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
		printDevices(devices)
		return 0
	}

	selected, action := choose(devices, options.device)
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

func scan(adapter *bluetooth.Adapter, timeout time.Duration) ([]discovered, error) {
	fmt.Printf("⌁ Scanning for supported meters for %s…\n", timeout.Round(time.Second))
	entries := map[string]discovered{}
	var lock sync.Mutex
	done := make(chan error, 1)
	go func() {
		done <- adapter.Scan(func(_ *bluetooth.Adapter, result bluetooth.ScanResult) {
			profile, supported := device.Find(result.LocalName())
			if !supported {
				return
			}
			entry := discovered{address: result.Address.String(), name: result.LocalName(), rssi: int(result.RSSI), profile: profile, result: result}
			lock.Lock()
			entries[entry.address] = entry
			lock.Unlock()
		})
	}()

	timer := time.NewTimer(timeout)
	select {
	case err := <-done:
		if err != nil {
			return nil, err
		}
	case <-timer.C:
		adapter.StopScan()
		select {
		case err := <-done:
			if err != nil {
				return nil, err
			}
		case <-time.After(4 * time.Second):
			return nil, errScanStopTimedOut
		}
	}
	if !timer.Stop() {
		select {
		case <-timer.C:
		default:
		}
	}
	lock.Lock()
	devices := make([]discovered, 0, len(entries))
	for _, entry := range entries {
		devices = append(devices, entry)
	}
	lock.Unlock()
	sort.Slice(devices, func(i, j int) bool { return devices[i].name < devices[j].name })
	return devices, nil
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

func choose(devices []discovered, requested string) (*discovered, string) {
	if requested != "" {
		for i := range devices {
			if strings.EqualFold(requested, devices[i].address) || strings.EqualFold(strings.TrimSpace(requested), strings.TrimSpace(devices[i].name)) {
				return &devices[i], ""
			}
		}
		fmt.Printf("\n  No discovered device matches %q; choose from this scan instead.\n", requested)
	}

	const (
		rescanChoice  = "__rescan__"
		restartChoice = "__restart__"
		quitChoice    = "__quit__"
	)
	choices := make([]huh.Option[string], 0, len(devices)+3)
	byAddress := make(map[string]*discovered, len(devices))
	for index := range devices {
		entry := &devices[index]
		label := fmt.Sprintf("%s  ·  %s  ·  RSSI %d dBm", entry.name, entry.address, entry.rssi)
		choices = append(choices, huh.NewOption(label, entry.address))
		byAddress[entry.address] = entry
	}
	choices = append(choices,
		huh.NewOption("↻ Scan again", rescanChoice),
		huh.NewOption("⟳ Restart Bluetooth", restartChoice),
		huh.NewOption("Quit", quitChoice),
	)

	var answer string
	selector := huh.NewSelect[string]().
		Title("Choose a laser meter").
		Description("Use ↑/↓ (or j/k), then Enter. Esc cancels.").
		Options(choices...).
		Value(&answer)
	if err := selector.Run(); err != nil {
		if errors.Is(err, huh.ErrUserAborted) {
			return nil, "quit"
		}
		fmt.Fprintln(os.Stderr, "✗ Device selector failed:", err)
		return nil, "quit"
	}
	switch answer {
	case rescanChoice:
		return nil, "rescan"
	case restartChoice:
		return nil, "restart"
	case quitChoice:
		return nil, "quit"
	}
	return byAddress[answer], ""
}

func connectAndListen(adapter *bluetooth.Adapter, selection discovered, options options, input <-chan string) string {
	fmt.Printf("\n↗ Connecting to %s (%s)…\n", selection.profile.DisplayName, selection.address)
	peripheral, err := adapter.Connect(selection.result.Address, bluetooth.ConnectionParams{})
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
