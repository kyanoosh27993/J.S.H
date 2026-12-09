// بازسازی بیت‌به‌بیت موتور کد فعال‌سازی J.S.H از packages/activation_core
// payload  = magic(1) + version(1) + expiryDays(3) + maxReinstalls(1) + deviceHash(8)
// code     = "JSH-" + base32(payload + HMAC-SHA256(payload, key)[0..8])
package main

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/binary"
	"fmt"
	"strings"
)

// الفبای انسان‌پسند base32 — بدون I, L, O, U
const base32Alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"

const magicByte = 0x4A // 'J'
const versionByte = 0x01
const payloadLen = 14 // 1+1+3+1+8
const macLen = 8

// کلید HMAC — دقیقاً همان منطق ActivationCodec._key در هسته Dart
func activationKey() []byte {
	const mask = 0x5C
	p1 := []byte{0x39, 0x2e, 0x1f, 0x28, 0x33, 0x3f, 0x2c, 0x1e}
	p2 := []byte{0x61, 0x5f, 0x33, 0x6a, 0x40, 0x29, 0x66, 0x35}
	p3 := []byte{0x08, 0x6c, 0x14, 0x58, 0x3d, 0x71, 0x0b, 0x4f}
	bytes := make([]byte, 0, 24)
	for i := 0; i < 8; i++ {
		bytes = append(bytes, (p1[i]^mask)&0xFF)
		bytes = append(bytes, (p2[i]^mask)&0xFF)
		bytes = append(bytes, (p3[i]^mask)&0xFF)
	}
	salt := []byte("JSH::AVRIN_SEGAL::ACTIVATION::1405")
	combined := append(bytes, salt...)
	h := sha256.Sum256(combined)
	return h[:]
}

// هش ۸ بایتی دستگاه — کد فقط برای همین hash معتبر است
func deviceHash(deviceID string) []byte {
	h := sha256.Sum256([]byte("JSH-DEV|" + deviceID))
	return h[:8]
}

// نمایش خلاصه‌شده شناسه دستگاه — ۸ کاراکتر اول هش (همان shortDeviceId)
func shortDeviceID(deviceID string) string {
	h := deviceHash(deviceID)
	return strings.ToUpper(fmt.Sprintf("%x", h))[:8]
}

func epochDaysUTC(year, month, day, hour int) int64 {
	// روزهای سپری‌شده از epoch میلادی — با ساعت مشخص (۱۲ ظهر برای پایداری)
	t := timeUTC(year, month, day, hour)
	return t.Unix() / 86400
}

func base32Encode(data []byte) string {
	var sb strings.Builder
	var value uint64
	var bits uint
	for _, b := range data {
		value = (value << 8) | uint64(b)
		bits += 8
		for bits >= 5 {
			sb.WriteByte(base32Alphabet[(value>>(bits-5))&31])
			bits -= 5
		}
	}
	if bits > 0 {
		sb.WriteByte(base32Alphabet[(value<<(5-bits))&31])
	}
	return sb.String()
}

func base32Decode(s string) []byte {
	if len(s) != 36 {
		return nil
	}
	var out []byte
	var value uint64
	var count uint
	for _, ch := range s {
		idx := strings.IndexRune(base32Alphabet, ch)
		if idx < 0 {
			return nil
		}
		value = (value << 5) | uint64(idx)
		count += 5
		if count >= 8 {
			out = append(out, byte((value>>(count-8))&0xFF))
			count -= 8
		}
	}
	return out
}

// generateActivationCode — همان ActivationCodec.generate در Dart
// expiry به وقت UTC ساعت ۱۲ ظهر (پایداری منطقه زمانی)
func generateActivationCode(expiryYear, expiryMonth, expiryDay int, deviceID string, maxReinstalls int) (string, error) {
	expDays := epochDaysUTC(expiryYear, expiryMonth, expiryDay, 12)
	if expDays <= 0 || expDays > 0xFFFFFF {
		return "", fmt.Errorf("تاریخ اعتبار خارج از بازه مجاز است")
	}
	payload := make([]byte, 0, payloadLen)
	payload = append(payload, magicByte)
	payload = append(payload, versionByte)
	b := make([]byte, 4)
	binary.BigEndian.PutUint32(b, uint32(expDays))
	payload = append(payload, b[1], b[2], b[3]) // 3 بایت
	if maxReinstalls < 0 {
		maxReinstalls = 0
	}
	if maxReinstalls > 255 {
		maxReinstalls = 255
	}
	payload = append(payload, byte(maxReinstalls))
	payload = append(payload, deviceHash(deviceID)...)

	mac := hmacSHA256(activationKey(), payload)[:macLen]
	all := append(payload, mac...)
	b32 := base32Encode(all)
	// گروه‌بندی ۶تایی با خط تیره — همان _format
	var groups []string
	for i := 0; i < len(b32); i += 6 {
		end := i + 6
		if end > len(b32) {
			end = len(b32)
		}
		groups = append(groups, b32[i:end])
	}
	return "JSH-" + strings.Join(groups, "-"), nil
}

// normalizeActivationCode — حذف پیشوند/جداکننده + تبدیل حروف مشابه (همان _normalize)
func normalizeActivationCode(raw string) string {
	s := strings.ToUpper(strings.TrimSpace(raw))
	s = strings.Map(func(r rune) rune {
		if r == ' ' || r == '-' || r == '–' || r == '—' || r == '‌' || r == 'ـ' {
			return -1
		}
		return r
	}, s)
	if strings.HasPrefix(s, "JSH") {
		s = s[3:]
	}
	s = strings.NewReplacer("I", "1", "L", "1", "O", "0").Replace(s)
	return s
}

type ActivationCheck int

const (
	ActOK ActivationCheck = iota
	ActBadFormat
	ActTampered
	ActWrongDevice
	ActExpired
	ActWrongVersion
)

// verifyActivationCode — همان ActivationCodec.verify در Dart
func verifyActivationCode(code, deviceID string, today epochDate, lastSeen *epochDate) (ActivationCheck, int64, int, int) {
	normalized := normalizeActivationCode(code)
	if len(normalized) != 36 {
		return ActBadFormat, 0, 0, 0
	}
	bytes := base32Decode(normalized)
	if bytes == nil || len(bytes) != payloadLen+macLen {
		return ActBadFormat, 0, 0, 0
	}
	payload := bytes[:payloadLen]
	mac := bytes[payloadLen:]
	expected := hmacSHA256(activationKey(), payload)[:macLen]
	if !hmac.Equal(mac, expected) {
		return ActTampered, 0, 0, 0
	}
	if payload[0] != magicByte {
		return ActBadFormat, 0, 0, 0
	}
	if payload[1] != versionByte {
		return ActWrongVersion, 0, 0, 0
	}
	expDays := int64(payload[2])<<16 | int64(payload[3])<<8 | int64(payload[4])
	maxRe := int(payload[5])
	dh := payload[6:14]
	dh2 := deviceHash(deviceID)
	for i := 0; i < 8; i++ {
		if dh[i] != dh2[i] {
			return ActWrongDevice, expDays, maxRe, 0
		}
	}
	// تاریخ مؤثر = بیشینه امروز و آخرین تاریخ دیده‌شده
	effective := today
	if lastSeen != nil && lastSeen.after(today) {
		effective = *lastSeen
	}
	if effective.daysFromEpoch() > expDays {
		return ActExpired, expDays, maxRe, 0
	}
	return ActOK, expDays, maxRe, 0
}

func hmacSHA256(key, data []byte) []byte {
	m := hmac.New(sha256.New, key)
	m.Write(data)
	return m.Sum(nil)
}
