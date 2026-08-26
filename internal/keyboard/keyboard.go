// Package keyboard injects a formatted measurement into the focused application.
// Each supported operating system provides TypeAndSubmit in a build-tagged file.
package keyboard

// validateOutput restricts output to the numeric characters emitted by the CLI.
func validateOutput(value string) bool {
	for _, character := range value {
		if (character < '0' || character > '9') && character != '.' && character != '-' {
			return false
		}
	}
	return value != ""
}
