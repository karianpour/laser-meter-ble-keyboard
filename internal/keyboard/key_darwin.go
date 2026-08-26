//go:build darwin

package keyboard

import (
	"fmt"
	"time"

	"github.com/micmonay/keybd_event"
)

var dotKey = keybd_event.VK_KeypadDecimal

// TypeAndSubmit writes ASCII numeric output using macOS keyboard events.
// macOS requires the terminal/app to have Accessibility permission.
func TypeAndSubmit(value string) error {
	if !validateOutput(value) {
		return fmt.Errorf("unsupported keyboard output %q", value)
	}
	kb, err := keybd_event.NewKeyBonding()
	if err != nil {
		return fmt.Errorf("create keyboard injector: %w", err)
	}
	time.Sleep(100 * time.Millisecond)
	for _, character := range value {
		key, ok := keyFor(character)
		if !ok {
			return fmt.Errorf("unsupported output character %q", character)
		}
		kb.SetKeys(key)
		kb.Launching()
		time.Sleep(30 * time.Millisecond)
	}
	kb.SetKeys(keybd_event.VK_ENTER)
	kb.Launching()
	return nil
}

func keyFor(character rune) (int, bool) {
	switch character {
	case '0':
		return keybd_event.VK_0, true
	case '1':
		return keybd_event.VK_1, true
	case '2':
		return keybd_event.VK_2, true
	case '3':
		return keybd_event.VK_3, true
	case '4':
		return keybd_event.VK_4, true
	case '5':
		return keybd_event.VK_5, true
	case '6':
		return keybd_event.VK_6, true
	case '7':
		return keybd_event.VK_7, true
	case '8':
		return keybd_event.VK_8, true
	case '9':
		return keybd_event.VK_9, true
	case '.':
		return dotKey, true
	case '-':
		return keybd_event.VK_MINUS, true
	default:
		return 0, false
	}
}
