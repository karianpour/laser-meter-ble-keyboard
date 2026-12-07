package device

import (
	"encoding/hex"
	"errors"
	"math"
	"testing"
)

func TestBoschSingleDistance(t *testing.T) {
	profile, ok := Find("Bosch GLM50C x5641")
	if !ok || profile.ID != "bosch-glm50c" {
		t.Fatal("scanned Bosch name did not select the GLM 50 C profile")
	}

	// Single-distance indication from https://github.com/lz1asl/CaveSurvey/issues/150.
	frame, err := hex.DecodeString("c05510060854056f81043f0000000000000000ec")
	if err != nil {
		t.Fatal(err)
	}
	metres, err := profile.Decode(frame)
	if err != nil || math.Abs(metres-0.5176) > 0.0001 {
		t.Fatalf("got %v metres, error %v", metres, err)
	}
	if _, err := profile.Decode(frame[:11]); err == nil {
		t.Fatal("accepted a truncated measurement")
	}
	for _, packet := range [][]byte{{0, 0, 0x82}, {0xc0, 0x55, 0x10, 0x12}} {
		if _, err := profile.Decode(packet); !errors.Is(err, ErrNotMeasurement) {
			t.Fatalf("expected to skip acknowledgement or area packet %x, got %v", packet, err)
		}
	}
}
