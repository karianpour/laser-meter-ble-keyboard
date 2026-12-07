package device

import (
	"bytes"
	_ "embed"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"strconv"
	"strings"

	"tinygo.org/x/bluetooth"
)

var ErrNotMeasurement = errors.New("packet contains no distance reading")

type Profile struct {
	ID                 string
	DisplayName        string
	MatchesName        func(string) bool
	ServiceUUID        bluetooth.UUID
	CharacteristicUUID bluetooth.UUID
	StartCommand       []byte                        // optional write after subscribing
	Decode             func([]byte) (float64, error) // metres
}

//go:embed profiles.json
var builtInCatalog []byte

func Profiles() []Profile {
	var rows []struct {
		ID, Name, Match, Service, Characteristic, Decoder, StartCommand string
	}
	if err := json.Unmarshal(builtInCatalog, &rows); err != nil {
		panic(err)
	}
	profiles := make([]Profile, 0, len(rows))
	for _, row := range rows {
		command, err := hex.DecodeString(strings.Join(strings.Fields(row.StartCommand), ""))
		if err != nil {
			panic(err)
		}
		decoder := map[string]func([]byte) (float64, error){
			"tlm": decodeTLM, "float32": decodeLeica, "bosch": decodeBosch,
		}[row.Decoder]
		if decoder == nil {
			panic("unknown built-in measurement decoder: " + row.Decoder)
		}
		profiles = append(profiles, Profile{
			ID: row.ID, DisplayName: row.Name,
			MatchesName: func(name string) bool { return strings.EqualFold(strings.TrimSpace(name), row.Match) },
			ServiceUUID: uuid(row.Service), CharacteristicUUID: uuid(row.Characteristic),
			StartCommand: command, Decode: decoder,
		})
	}
	return profiles
}

var knownProfiles = Profiles()

func Find(name string) (Profile, bool) {
	for _, profile := range knownProfiles {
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

func decodeBosch(data []byte) (float64, error) {
	if !bytes.HasPrefix(data, []byte{0xc0, 0x55, 0x10, 0x06}) {
		return 0, ErrNotMeasurement
	}
	if len(data) != 20 {
		return 0, fmt.Errorf("expected 20 bytes in Bosch distance packet, got %d", len(data))
	}
	metres := math.Float32frombits(binary.LittleEndian.Uint32(data[7:11]))
	return validate(float64(metres), nil)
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
