package main

import (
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
