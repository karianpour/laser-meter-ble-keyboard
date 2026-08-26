package main

import (
	"fmt"
	"os"
	"os/exec"
	"time"

	"github.com/example/laser-meter-ble-keyboard/internal/app"
)

const restartExitCode = 75

func main() {
	if os.Getenv("LASER_METER_CHILD") == "1" {
		os.Exit(app.Run(os.Args[1:]))
	}

	// A separate child process makes --restart useful when a native Bluetooth
	// stack gets stuck: all adapter and connection state is then recreated.
	executable, err := os.Executable()
	if err != nil {
		fmt.Fprintln(os.Stderr, "cannot locate executable:", err)
		os.Exit(1)
	}
	for {
		command := exec.Command(executable, os.Args[1:]...)
		command.Stdin, command.Stdout, command.Stderr = os.Stdin, os.Stdout, os.Stderr
		command.Env = append(os.Environ(), "LASER_METER_CHILD=1")
		err = command.Run()
		if exitCode(err) != restartExitCode {
			if err != nil {
				fmt.Fprintln(os.Stderr, "laser-meter-ble-keyboard:", err)
				os.Exit(exitCode(err))
			}
			return
		}
		fmt.Println("\n↻ Restarting Bluetooth session…")
		time.Sleep(750 * time.Millisecond)
	}
}

func exitCode(err error) int {
	if err == nil {
		return 0
	}
	if exitErr, ok := err.(*exec.ExitError); ok {
		return exitErr.ExitCode()
	}
	return 1
}
