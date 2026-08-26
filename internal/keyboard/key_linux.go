//go:build linux

package keyboard

import (
	"errors"
	"fmt"
	"os/exec"
	"strconv"
)

// TypeAndSubmit uses xdotool, which supports X11 sessions. Wayland's security
// model intentionally prevents a universal synthetic-input implementation.
func TypeAndSubmit(value string) error {
	if !validateOutput(value) {
		return fmt.Errorf("unsupported keyboard output %q", value)
	}
	if _, err := exec.LookPath("xdotool"); err != nil {
		return errors.New("Linux keyboard output requires xdotool and an X11 session; use --dry-run on Wayland")
	}
	if err := exec.Command("xdotool", "type", "--delay", strconv.Itoa(30), "--", value).Run(); err != nil {
		return fmt.Errorf("xdotool type: %w", err)
	}
	if err := exec.Command("xdotool", "key", "Return").Run(); err != nil {
		return fmt.Errorf("xdotool Return: %w", err)
	}
	return nil
}
