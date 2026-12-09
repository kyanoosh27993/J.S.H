// تست تطبیق بیت‌به‌بیت پیاده‌سازی Go با هسته Dart
// fixtureها از dart_fixtures/bin/gen_fixtures.dart می‌آیند (/tmp/lic_fixtures.json)
// + تست‌های مستقل تقویم شمسی با تاریخ‌های معلوم
package main

import (
        "encoding/hex"
        "encoding/json"
        "fmt"
        "os"
        "testing"
        "time"
)

type fixturesFile struct {
        V1 []struct {
                DeviceID  string `json:"deviceId"`
                Gregorian string `json:"gregorian"`
                MaxRe     int    `json:"maxRe"`
                Code      string `json:"code"`
                Short     string `json:"short"`
        } `json:"v1"`
        V2 []struct {
                Canonical string `json:"canonical"`
                Token     string `json:"token"`
                PubHex    string `json:"pubHex"`
        } `json:"v2"`
}

func loadFixtures(t *testing.T) *fixturesFile {
        t.Helper()
        data, err := os.ReadFile("/tmp/lic_fixtures.json")
        if err != nil {
                t.Skipf("fixture نیست — اول dart run bin/gen_fixtures.dart را اجرا کنید: %v", err)
        }
        var f fixturesFile
        if err := json.Unmarshal(data, &f); err != nil {
                t.Fatalf("fixture JSON خراب: %v", err)
        }
        return &f
}

// ── v1: تولید کد در Go باید همان خروجی Dart را بدهد ──
func TestV1CodeMatchesDart(t *testing.T) {
        fx := loadFixtures(t)
        for i, c := range fx.V1 {
                var y, m, d int
                fmt.Sscanf(c.Gregorian, "%d-%d-%d", &y, &m, &d)
                got, err := generateActivationCode(y, m, d, c.DeviceID, c.MaxRe)
                if err != nil {
                        t.Fatalf("case %d: %v", i, err)
                }
                if got != c.Code {
                        t.Errorf("case %d کد متفاوت:\n  Go:   %s\n  Dart: %s", i, got, c.Code)
                }
                if shortDeviceID(c.DeviceID) != c.Short {
                        t.Errorf("case %d هش کوتاه متفاوت: %s != %s", i, shortDeviceID(c.DeviceID), c.Short)
                }
                // راستی‌آزمایی برگشتی — کد باید با ورودی معتبر تأیید شود
                today := epochDate{y: 2026, m: 12, d: 7}
                chk, _, _, _ := verifyActivationCode(got, c.DeviceID, today, nil)
                if chk != ActOK {
                        t.Errorf("case %d کد Go در verify رد شد (%d)", i, chk)
                }
        }
}

// ── v1:verify — خطاهای دستگاه اشتباه و دستکاری ──
func TestV1VerifyFailures(t *testing.T) {
        fx := loadFixtures(t)
        c := fx.V1[0]
        // دستگاه دیگر
        chk, _, _, _ := verifyActivationCode(c.Code, "OTHER-DEVICE", epochDate{2026, 12, 7}, nil)
        if chk != ActWrongDevice {
                t.Errorf("دستگاه اشتباه رد نشد (%d)", chk)
        }
        // دستکاری یک کاراکتر
        b := []byte(c.Code)
        // تغییر یک حرف از بدنه
        for i := 4; i < len(b); i++ {
                if b[i] != '-' {
                        b[i] = 'X'
                        break
                }
        }
        chk, _, _, _ = verifyActivationCode(string(b), c.DeviceID, epochDate{2026, 12, 7}, nil)
        if chk != ActTampered && chk != ActBadFormat {
                t.Errorf("دستکاری رد نشد (%d)", chk)
        }
}

// ── v2: canonical JSON + توکن باید دقیقاً همان خروجی Dart باشد ──
func TestV2TokenMatchesDart(t *testing.T) {
        fx := loadFixtures(t)
        seed, _ := hex.DecodeString("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f")
        for i, c := range fx.V2 {
                got := goCanonicalForFixture(i)
                if got != c.Canonical {
                        t.Errorf("case %d canonical متفاوت:\n  Go:   %s\n  Dart: %s", i, got, c.Canonical)
                }
                token, err := signLicenseV2Token(goPayloadForFixture(i), seed)
                if err != nil {
                        t.Fatalf("case %d: %v", i, err)
                }
                if token != c.Token {
                        t.Errorf("case %d توکن متفاوت:\n  Go:   %s\n  Dart: %s", i, token, c.Token)
                }
                // verify با کلید عمومی مشتق
                pubHex := publicKeyOfSeed(seed)
                vr := verifyLicenseV2Token(token, goPayloadForFixture(i).DeviceFingerprint, pubHex)
                if vr.Err != "" {
                        t.Errorf("case %d توکن Go در verify رد شد: %v", i, vr.Err)
                }
        }
}

// ── v2: کلید عمومی تعبیه‌شده باید همان public_hex فایل seed واقعی باشد ──
func TestEmbeddedPublicKeyConsistency(t *testing.T) {
        data, err := os.ReadFile("/home/z/my-project/jsh_license_seed_new.json")
        if err != nil {
                t.Skip("فایل seed واقعی در دسترس نیست")
        }
        var sf SeedFile
        if err := json.Unmarshal(data, &sf); err != nil {
                t.Fatalf("seed JSON خراب: %v", err)
        }
        seed, _ := hex.DecodeString(sf.SeedHex)
        derived := publicKeyOfSeed(seed)
        if derived != JshLicensePublicKeyV2Hex {
                t.Errorf("کلید تعبیه‌شده با seed واقعی هم‌خوان نیست:\n  derived:  %s\n  embedded: %s", derived, JshLicensePublicKeyV2Hex)
        }
        if derived != sf.PublicHex {
                t.Errorf("public_hex فایل با مشتق فرق دارد: %s != %s", sf.PublicHex, derived)
        }
}

// ── تقویم شمسی — تاریخ‌های معلوم (شامل روزهای مرزی و کبیسه) ──
func TestJalaliKnownDates(t *testing.T) {
        cases := []struct {
                jalali epochDate
                greg   epochDate
        }{
                {epochDate{1405, 9, 17}, epochDate{2026, 12, 8}}, // امروز تقریبی
                {epochDate{1405, 1, 1}, epochDate{2026, 3, 21}},  // نوروز
                {epochDate{1404, 12, 29}, epochDate{2026, 3, 20}},
                {epochDate{1403, 12, 30}, epochDate{2025, 3, 20}}, // کبیسه ۱۴۰۳
                {epochDate{1403, 1, 1}, epochDate{2024, 3, 20}},
                {epochDate{1406, 12, 29}, epochDate{2028, 3, 19}},
                {epochDate{1408, 12, 30}, epochDate{2030, 3, 20}}, // کبیسه ۱۴۰۸
                {epochDate{1398, 10, 11}, epochDate{2020, 1, 1}},
                {epochDate{1405, 6, 31}, epochDate{2026, 9, 22}}, // پایان شهریور
        }
        for _, c := range cases {
                got := toGregorian(c.jalali)
                if got != c.greg {
                        t.Errorf("j2g %v → %v، انتظار %v", c.jalali, got, c.greg)
                }
                gotJ := toJalali(c.greg)
                if gotJ != c.jalali {
                        t.Errorf("g2j %v → %v، انتظار %v", c.greg, gotJ, c.jalali)
                }
        }
}

// ── رفت و برگشت شمسی روی بازه گسترده ──
func TestJalaliRoundTrip(t *testing.T) {
        // ۳ سال کامل روزبه‌روز: 1404/1/1 تا 1407/1/1
        start := toGregorian(epochDate{1404, 1, 1})
        for i := 0; i < 1100; i++ {
                g := epochFromDays(start.daysFromEpoch() + int64(i))
                j := toJalali(g)
                back := toGregorian(j)
                if back != g {
                        t.Fatalf("رفت‌وبرگشت شکست: %v → %v → %v", g, j, back)
                }
        }
}

// ── b64url بدون padding — رفتار Dart ──
func TestB64urlNoPadding(t *testing.T) {
        got := b64url([]byte("any carnal pleasure."))
        // محاسبه مرجع: base64url بدون = 
        want := stringsTrimRightB64("YW55IGNhcm5hbCBwbGVhc3VyZS4")
        if got != want {
                t.Errorf("b64url: %s != %s", got, want)
        }
}

func stringsTrimRightB64(s string) string {
        for len(s) > 0 && (s[len(s)-1] == '=') {
                s = s[:len(s)-1]
        }
        return s
}

// ── expiryEndOfDayUTC — الگوی ابزار سازنده Dart ──
func TestExpiryEndOfDay(t *testing.T) {
        got := expiryEndOfDayUTC(epochDate{1405, 12, 29})
        greg := toGregorian(epochDate{1405, 12, 29})
        want := time.Date(greg.y, time.Month(greg.m), greg.d, 23, 59, 59, 0, time.UTC)
        if !got.Equal(want) {
                t.Errorf("expiry: %v != %v", got, want)
        }
        if isoUTC(want) != fmt.Sprintf("%04d-%02d-%02dT23:59:59.000Z", greg.y, greg.m, greg.d) {
                t.Errorf("iso: %s", isoUTC(want))
        }
}

// ── بازسازی همان payloadهای fixture در Go (آینه gen_fixtures.dart) ──
var fixturePayloads = []*LicenseV2Payload{
        {
                LicenseID: "JSH-L-2-2026-1", CustomerID: "تعمیرگاه شاهین", ProductID: "JSH",
                DeviceFingerprint: "WIN-TEST-FP-ABC-123", Platform: "both", Edition: "professional",
                Features: append([]string{}, licenseV2Editions["professional"]...),
                IssuedAt: "2026-12-07T10:00:00.000Z", Expiry: "2027-03-20T23:59:59.000Z",
                MaxDevices: 2, Version: LicenseV2FormatVersion, KeyID: JshLicenseKeyId,
        },
        {
                LicenseID: "JSH-L-2-2026-2", CustomerID: "CUST-007", ProductID: "JSH",
                DeviceFingerprint: "ANY-DEVICE", Platform: "android", Edition: "advanced",
                Features: append([]string{}, licenseV2Editions["advanced"]...),
                IssuedAt: "2026-06-01T08:30:00.000Z", Expiry: "2028-06-01T23:59:59.000Z",
                MaxDevices: 5, Version: LicenseV2FormatVersion, KeyID: JshLicenseKeyId,
        },
        {
                LicenseID: "JSH-L-2-2026-3", CustomerID: "کاربر آزمایشی", ProductID: "JSH",
                DeviceFingerprint: "FP-X", Platform: "windows", Edition: "enterprise",
                Features: append([]string{}, licenseV2Editions["enterprise"]...),
                IssuedAt: "2026-12-07T00:00:00.000Z", Expiry: "2027-01-01T23:59:59.000Z",
                MaxDevices: 1, Version: LicenseV2FormatVersion, KeyID: JshLicenseKeyId,
        },
}

func goPayloadForFixture(i int) *LicenseV2Payload { return fixturePayloads[i] }
func goCanonicalForFixture(i int) string          { return fixturePayloads[i].canonicalJSON() }
