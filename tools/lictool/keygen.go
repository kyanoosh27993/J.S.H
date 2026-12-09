// تولید جفت‌کلید Ed25519 لایسنس نسخه ۲ — معادل tool/keygen.dart هسته Dart
package main

import (
	"crypto/ed25519"
	"crypto/rand"
	"encoding/hex"
	"fmt"
)

// newKeyPair — seed تصادفی ۳۲بایتی + کلید عمومی مشتق
func newKeyPair() *SeedFile {
	seed := make([]byte, 32)
	if _, err := rand.Read(seed); err != nil {
		fmt.Fprintln(osStderr(), "تولید تصادفی ناموفق")
		osExit(1)
	}
	priv := ed25519.NewKeyFromSeed(seed)
	pub := priv.Public().(ed25519.PublicKey)
	return &SeedFile{
		SeedHex:   hex.EncodeToString(seed),
		PublicHex: hex.EncodeToString(pub),
		KeyID:     JshLicenseKeyId,
		Note:      "seed_hex = کلید خصوصی — هرگز در مخزن قرار نگیرد؛ فقط نزد سازنده",
	}
}
