package app

import (
	"fmt"
	"strings"
	"testing"

	"charm.land/huh/v2"
)

func TestScanEntriesMergeAdvertisements(t *testing.T) {
	entries := scanEntries{}
	for _, entry := range []discovered{
		{address: "A"},
		{address: "A", name: "TLM165s "},
		{address: "A", rssi: -47},
		{address: "B", name: "Other"},
		{address: "B", rssi: -63},
		{address: "C"},
	} {
		entries.record(entry)
	}
	results := entries.results()
	if len(results.supported) != 1 || len(results.unsupported) != 2 {
		t.Fatalf("got %d supported and %d unsupported", len(results.supported), len(results.unsupported))
	}
	meter := results.supported[0]
	if meter.address != "A" || meter.profile.ID != "tlm165s" || meter.name != "TLM165s " || meter.rssi != -47 {
		t.Errorf("unexpected meter %+v", meter)
	}
	other := results.unsupported[1]
	if results.unsupported[0].address != "C" || other.address != "B" || other.name != "Other" || other.rssi != -63 {
		t.Errorf("unexpected unsupported devices %+v", results.unsupported)
	}
}

func TestScanMenu(t *testing.T) {
	for _, tc := range []struct {
		name, title, first string
		entries            []discovered
	}{
		{"empty", "No BLE devices were seen during this scan", "↻ Scan again", nil},
		{"unsupported only", "No supported meters found", "View unsupported devices (1)", []discovered{{address: "A"}}},
		{"mixed", "Choose a laser meter", "DISTO 24252842", []discovered{{address: "A"}, {address: "B", name: "DISTO 24252842"}}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			entries := scanEntries{}
			for _, entry := range tc.entries {
				entries.record(entry)
			}
			results := entries.results()
			prompt := func(title, description string, choices []huh.Option[string]) (string, error) {
				if title != tc.title || !strings.HasPrefix(choices[0].Key, tc.first) {
					t.Fatalf("unexpected menu %q %v", title, choices)
				}
				index := len(results.supported)
				if len(results.unsupported) > 0 {
					if choices[index].Key != "View unsupported devices (1)" {
						t.Fatalf("missing unsupported option after meters: %v", choices)
					}
					index++
				}
				if choices[index].Value != "rescan" || len(choices) != index+3 {
					t.Fatalf("unexpected actions: %v", choices)
				}
				return "rescan", nil
			}
			if selected, action := choose(results, "", prompt); selected != nil || action != "rescan" {
				t.Fatalf("expected a fresh scan, got %v %q", selected, action)
			}
		})
	}
}

func TestBrowseUnsupportedAndReturnToMeter(t *testing.T) {
	entries := scanEntries{}
	entries.record(discovered{address: "meter", name: "TLM165s"})
	for i := range 7 {
		entries.record(discovered{address: fmt.Sprintf("id-%d", i), rssi: -60})
	}
	steps := []struct{ title, contains, answer string }{
		{"Choose a laser meter", "", "unsupported"},
		{"Unsupported devices (1–6 of 7)", "(no name advertised)  ·  id-0  ·  RSSI -60 dBm", "next"},
		{"Unsupported devices (7–7 of 7)", "id-6", "previous"},
		{"Unsupported devices (1–6 of 7)", "id-5", "back"},
		{"Choose a laser meter", "", "meter"},
	}
	prompt := func(title, description string, choices []huh.Option[string]) (string, error) {
		if len(steps) == 0 {
			t.Fatal("unexpected extra prompt")
		}
		step := steps[0]
		steps = steps[1:]
		if title != step.title || !strings.Contains(description, step.contains) {
			t.Fatalf("unexpected screen %q %q", title, description)
		}
		for _, choice := range choices {
			if choice.Value == step.answer {
				return step.answer, nil
			}
		}
		t.Fatalf("missing %q in %v", step.answer, choices)
		return "", nil
	}
	selected, action := choose(entries.results(), "id-0", prompt)
	if len(steps) != 0 || selected == nil || selected.address != "meter" || action != "" {
		t.Fatalf("unexpected selection %v %q, remaining steps %v", selected, action, steps)
	}
}
