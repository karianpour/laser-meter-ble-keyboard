package device

import (
	"encoding/binary"
	"fmt"
	"math"
	"strconv"
	"strings"

	"tinygo.org/x/bluetooth"
)

type Profile struct {
	ID                 string
	DisplayName        string
	MatchesName        func(string) bool
	ServiceUUID        bluetooth.UUID
	CharacteristicUUID bluetooth.UUID
	Decode             func([]byte) (float64, error) // metres
}

func Profiles() []Profile {
	return []Profile{
		{
			ID: "tlm165s", DisplayName: "TLM165s",
			MatchesName:        func(name string) bool { return strings.EqualFold(strings.TrimSpace(name), "TLM165s") },
			ServiceUUID:        uuid("0000cafe-0000-1000-8000-00805f9b34fb"),
			CharacteristicUUID: uuid("0000fff2-0000-1000-8000-00805f9b34fb"),
			Decode:             decodeTLM,
		},
		{
			ID: "leica-disto", DisplayName: "Leica DISTO",
			MatchesName: func(name string) bool { return strings.EqualFold(strings.TrimSpace(name), "Leica DISTO") },
			// These are the Leica UUIDs retained in the original proof of concept.
			ServiceUUID:        uuid("3ab10100-f831-4395-b29d-570977d5bf94"),
			CharacteristicUUID: uuid("3ab10101-f831-4395-b29d-570977d5bf94"),
			Decode:             decodeLeica,
		},
	}
}

func Find(name string) (Profile, bool) {
	for _, profile := range Profiles() {
		if profile.MatchesName(name) {
			return profile, true
		}
	}
	return Profile{}, false
}

func decodeTLM(data []byte) (float64, error) {
	payload := strings.TrimSpace(string(data))
	if !strings.HasPrefix(payload, "<DT") || !strings.HasSuffix(payload, ">") {
		return 0, fmt.Errorf("expected <DT…> payload, got %q", payload)
	}
	return validate(strconv.ParseFloat(payload[3:len(payload)-1], 64))
}

func decodeLeica(data []byte) (float64, error) {
	if len(data) < 4 {
		return 0, fmt.Errorf("expected at least 4 bytes, got %d", len(data))
	}
	metres := float64(math.Float32frombits(binary.LittleEndian.Uint32(data[:4])))
	return validate(metres, nil)
}

func validate(value float64, err error) (float64, error) {
	if err != nil {
		return 0, err
	}
	if math.IsNaN(value) || math.IsInf(value, 0) || value < 0 {
		return 0, fmt.Errorf("invalid measurement %v", value)
	}
	return value, nil
}

func uuid(value string) bluetooth.UUID {
	value = strings.ReplaceAll(value, "-", "")
	var bytes [16]byte
	for i := range bytes {
		part, err := strconv.ParseUint(value[i*2:i*2+2], 16, 8)
		if err != nil {
			panic(err)
		}
		bytes[i] = byte(part)
	}
	return bluetooth.NewUUID(bytes)
}
