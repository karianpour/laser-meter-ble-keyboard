//go:build windows

package feedback

import "syscall"

var messageBeep = syscall.NewLazyDLL("user32.dll").NewProc("MessageBeep")

// Beep plays the standard Windows notification sound. Failure is deliberately
// ignored: audio feedback must never interrupt measurement capture.
func Beep() { _, _, _ = messageBeep.Call(0) }
