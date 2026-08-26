//go:build darwin

package feedback

import (
	"fmt"
	"os/exec"
)

// Beep plays the standard macOS alert sound. The terminal bell remains a
// fallback for environments where osascript is unavailable.
func Beep() {
	if err := exec.Command("osascript", "-e", "beep 1").Run(); err != nil {
		fmt.Print("\a")
	}
}
