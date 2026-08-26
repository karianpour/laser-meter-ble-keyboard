//go:build linux

package feedback

import "fmt"

// Beep emits the terminal bell. Whether it is audible is controlled by the
// user's terminal emulator and desktop sound settings.
func Beep() { fmt.Print("\a") }
