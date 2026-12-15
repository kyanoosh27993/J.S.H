package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const sampleKeytoolList = "Alias name: jsh_release\n" +
	"Signature algorithm name: SHA256withRSA\n" +
	"Subject Public Key Algorithm: 2048-bit RSA key\n" +
	"Certificate fingerprints:\n" +
	"         SHA1: 12:34:56:78:9A:BC:DE:F0:11:22:33:44:55:66:77:88:99:AA:BB:CC\n" +
	"         SHA256: 8C:B2:D6:92:F3:1C:0A:02:94:B4:8C:BA:EB:2D:3B:E3:67:2F:2E:AE:A0:9B:0C:FB:4B:C5:8F:70:A9:B8:39:0B\n"

func TestGenPasswordSchema(t *testing.T) {
	seen := map[string]bool{}
	for i := 0; i < 200; i++ {
		p, err := genPassword()
		if err != nil {
			t.Fatalf("genPassword error: %v", err)
		}
		if len(p) != 30 || !strings.HasPrefix(p, "Jk7") || !strings.HasSuffix(p, "!9x") {
			t.Fatalf("قالب رمز نادرست: %q", p)
		}
		body := p[3:27]
		if !strings.ContainsAny(body, pwUpper) || !strings.ContainsAny(body, pwLower) ||
			!strings.ContainsAny(body, pwDigits) || !strings.ContainsAny(body, pwSpecial) {
			t.Fatalf("کلاس نویسه ناقص: %q", p)
		}
		for _, r := range body {
			if !strings.ContainsRune(pwUpper+pwLower+pwDigits+pwSpecial, r) {
				t.Fatalf("نویسهٔ خارج از مجموعه: %q", p)
			}
		}
		seen[p] = true
	}
	if len(seen) < 190 {
		t.Fatalf("تنوع رمز کم است: %d", len(seen))
	}
}

func TestParseCertSHA256(t *testing.T) {
	got := parseCertSHA256(sampleKeytoolList)
	want := "8cb2d692f31c0a0294b48cbaeb2d3be3672f2eaea09b0cfb4bc58f70a9b8390b"
	if got != want {
		t.Fatalf("parseCertSHA256 = %q, want %q", got, want)
	}
	if parseCertSHA256("nothing here\nSHA1: AA:BB\n") != "" {
		t.Fatal("بدون الگو باید خالی باشد")
	}
	if !strings.HasPrefix(rawSHA256Line(sampleKeytoolList), "SHA256: 8C:B2:") {
		t.Fatal("rawSHA256Line قالب خام حفظ نشد")
	}
}

func TestGenKeyArgs(t *testing.T) {
	args := genKeyArgs("C:\\x\\k.keystore", "jsh_release", "pw", 10000)
	joined := strings.Join(args, " ")
	for _, want := range []string{
		"-genkeypair", "-keystore C:\\x\\k.keystore", "-alias jsh_release",
		"-keyalg RSA -keysize 2048", "-validity 10000", "-storetype PKCS12",
		"-storepass pw", "-keypass pw", "-dname " + dName,
	} {
		if !strings.Contains(joined, want) {
			t.Fatalf("آرگومان غایب %q در %q", want, joined)
		}
	}
}

func TestKeystorePropertiesText(t *testing.T) {
	p := keystorePropertiesText("C:/k/x.keystore", "pw", "alias", "pw")
	for _, want := range []string{
		"storeFile=C:/k/x.keystore", "storePassword=pw", "keyAlias=alias", "keyPassword=pw",
	} {
		if !strings.Contains(p, want) {
			t.Fatalf("%q در خروجی نیست", want)
		}
	}
}

func TestSheetAndGuideContainAllSecrets(t *testing.T) {
	sheet := infoSheetText("C:\\k\\jsh-release.keystore", "jsh_release", "pw", 10000, "SHA256: AA:BB", "aabb", "1405/09/24")
	guide := secretsGuideText("jsh_release", "pw", "aabb")
	for _, n := range secretNames {
		if !strings.Contains(sheet, n) {
			t.Fatalf("Secret %s در برگه نیست", n)
		}
		if !strings.Contains(guide, n) {
			t.Fatalf("Secret %s در راهنما نیست", n)
		}
	}
	if !strings.Contains(sheet, "ANDROID_SIGNING_CERT_SHA256   = aabb") {
		t.Fatal("اثر انگشت نرمال در برگه نیست")
	}
	if !strings.Contains(guide, "ANDROID_SIGNING_CERT_SHA256\n   مقدار: aabb") {
		t.Fatal("اثر انگشت نرمال در راهنما نیست")
	}
}

func TestUTF8BOM(t *testing.T) {
	if !strings.HasPrefix(string(utf8BOM("سلام")), "\xef\xbb\xbf") {
		t.Fatal("BOM غایب است")
	}
}

func TestJalaliTodayStr(t *testing.T) {
	// سال شمسی امروز باید ۱۴xx باشد (دورهٔ ۱۴۰۴..۱۴۲۹ برای سالهای میلادی ۲۰۲۵..۲۰۵۰)
	s := jalaliTodayStr()
	if !strings.HasPrefix(s, "14") && !strings.HasPrefix(s, "15") {
		t.Fatalf("سال شمسی نامعتبر: %q", s)
	}
	parts := strings.Split(s, "/")
	if len(parts) != 3 {
		t.Fatalf("قالب تاریخ نامعتبر: %q", s)
	}
}

func TestJalaliAnchors(t *testing.T) {
	if j := toJalali(epochDate{y: 2026, m: 3, d: 21}); j != (epochDate{y: 1405, m: 1, d: 1}) {
		t.Fatalf("نوروز ۱۴۰۵ نادرست: %+v", j)
	}
	if j := toJalali(epochDate{y: 2026, m: 12, d: 15}); j != (epochDate{y: 1405, m: 9, d: 24}) {
		t.Fatalf("2026-12-15 باید 1405/09/24 باشد: %+v", j)
	}
	g := todayLocalDate()
	if back := toGregorian(toJalali(g)); back != g {
		t.Fatalf("رفت‌وبرگشت شمسی نادرست: %+v", back)
	}
}

// ─────────── تست‌های نمایش بصری فارسی (bidi.go) ───────────

func TestVisualBidiASCIIUntouched(t *testing.T) {
	for _, s := range []string{
		"C:\\Program Files\\Java\\jdk-17\\bin\\keytool.exe",
		"[PASS] genPassword",
		"ANDROID_SIGNING_CERT_SHA256 = aabbcc",
		"",
	} {
		if got := visualBidi(s); got != s {
			t.Fatalf("ASCII تغییر کرد: %q → %q", s, got)
		}
	}
}

func TestShapeArabicSalams(t *testing.T) {
	// «سلام» → س(initial FEB3) + لام‌الف(final FEFC) + م(isolated FEE1)
	got := shapeArabic([]rune("سلام"))
	want := []rune{0xFEB3, 0xFEFC, 0xFEE1}
	if string(got) != string(want) {
		t.Fatalf("shapeArabic(سلام) = %X, want %X", got, want)
	}
	// «با» → ب(initial FE91) + ا(final FE8E)
	got = shapeArabic([]rune("با"))
	if string(got) != string([]rune{0xFE91, 0xFE8E}) {
		t.Fatalf("shapeArabic(با) = %X", got)
	}
	// «می‌شود» → م ini + ی fin + ش ini + و fin + د iso و بدون ZWNJ
	got = shapeArabic([]rune("می\u200cشود"))
	want = []rune{0xFEE3, 0xFBFD, 0xFEB7, 0xFEEE, 0xFEA9}
	if string(got) != string(want) {
		t.Fatalf("shapeArabic(می‌شود) = %X, want %X", got, want)
	}
}

func TestVisualBidiMixed(t *testing.T) {
	// «مسیر: C:\x» → مسیر باید در ترتیب بصری بعد از مسیر لاتین بیاید
	got := visualBidi("مسیر: C:\\x")
	want := "C:\\x :" + string([]rune{0xFEAE, 0xFBFF, 0xFEB4, 0xFEE3})
	if got != want {
		t.Fatalf("visualBidi(mixed) = %q, want %q", got, want)
	}
	// عدد لاتین دست‌نخورده می‌ماند (با فاصلهٔ بین توکن‌ها)
	got = visualBidi("گزینه 1")
	if got != "1 "+string([]rune{0xFEEA, 0xFEE8, 0xFBFE, 0xFEB0, 0xFB94}) {
		t.Fatalf("visualBidi(گزینه 1) = %q", got)
	}
	// پرانتز آینه می‌شود
	got = visualBidi("(سلام)")
	if got != "("+string([]rune{0xFEE1, 0xFEFC, 0xFEB3})+")" {
		t.Fatalf("visualBidi((سلام)) = %q", got)
	}
	// ZWNJ در خروجی حذف می‌شود
	if strings.ContainsRune(visualBidi("می\u200cشود"), zwnj) {
		t.Fatal("ZWNJ باید حذف می‌شد")
	}
	// خط بدون فارسی — تغییر نمی‌کند
	if visualLine("keytool: C:\\x") != "keytool: C:\\x" {
		t.Fatal("visualLine روی خط لاتین نباید اثر بگذارد")
	}
}

// ─────────── تست‌های keytool.go ───────────

func TestKeytoolPathCandidates(t *testing.T) {
	// فایل مستقیم
	got := keytoolPathCandidates(`C:\x\keytool.exe`)
	if len(got) != 1 || got[0] != `C:\x\keytool.exe` {
		t.Fatalf("file candidate: %v", got)
	}
	// کوتیشن و فاصلهٔ Drag & Drop
	got = keytoolPathCandidates(`  "C:\Program Files\Java\jdk-17\bin\keytool.exe"  `)
	if len(got) != 1 || got[0] != `C:\Program Files\Java\jdk-17\bin\keytool.exe` {
		t.Fatalf("quoted candidate: %v", got)
	}
	// پوشهٔ واقعی (bin → خودش، ریشه → jbr\bin)
	tmp := t.TempDir()
	got = keytoolPathCandidates(tmp)
	if len(got) != 3 ||
		got[0] != filepath.Join(tmp, "bin", "keytool.exe") ||
		got[1] != filepath.Join(tmp, "jbr", "bin", "keytool.exe") ||
		got[2] != filepath.Join(tmp, "keytool.exe") {
		t.Fatalf("dir candidate: %v", got)
	}
	// فایلی غیر از keytool.exe → هم‌پوشه‌ها
	other := filepath.Join(tmp, "java.exe")
	if err := os.WriteFile(other, []byte("x"), 0o600); err != nil {
		t.Fatal(err)
	}
	got = keytoolPathCandidates(other)
	if len(got) != 2 ||
		got[0] != filepath.Join(tmp, "bin", "keytool.exe") ||
		got[1] != filepath.Join(tmp, "keytool.exe") {
		t.Fatalf("sibling candidate: %v", got)
	}
	// ورودی خالی
	if keytoolPathCandidates("") != nil || keytoolPathCandidates(`"  "`) != nil {
		t.Fatal("ورودی خالی باید nil باشد")
	}
}

func TestKeytoolConfigRoundTrip(t *testing.T) {
	dir := t.TempDir()
	configFilePathOverride = filepath.Join(dir, "cfg.json")
	defer func() { configFilePathOverride = "" }()

	if loadKeytoolConfig() != "" {
		t.Fatal("پیکربندی تازه باید خالی باشد")
	}
	want := `C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe`
	saveKeytoolConfig(want)
	if got := loadKeytoolConfig(); got != want {
		t.Fatalf("roundtrip = %q, want %q", got, want)
	}
	// خرابی فایل → خالی (نه کرش)
	if err := os.WriteFile(configFilePathOverride, []byte("not json"), 0o600); err != nil {
		t.Fatal(err)
	}
	if loadKeytoolConfig() != "" {
		t.Fatal("فایل خراب باید خالی برگرداند")
	}
}
