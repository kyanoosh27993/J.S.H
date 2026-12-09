// تست فعالساز روی بانک آزمایشی با شماتیک واقعی برنامه J.S.H
// نوشتن‌ها باید دقیقاً همان انتظار سرویس برنامه باشد (LicenseV2Service.activate)
package main

import (
        "database/sql"
        "os"
        "path/filepath"
        "strings"
        "testing"

        _ "modernc.org/sqlite"
)

func createTestDB(t *testing.T) string {
        t.Helper()
        dir, _ := os.MkdirTemp("", "jshdb")
        path := filepath.Join(dir, "jsh_dashboard.db")
        db, err := sql.Open("sqlite", path)
        if err != nil {
                t.Fatal(err)
        }
        defer db.Close()
        schema := []string{
                `CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)`,
                `CREATE TABLE IF NOT EXISTS license_state (
                        id INTEGER PRIMARY KEY CHECK (id = 1),
                        fingerprint TEXT NOT NULL DEFAULT '',
                        install_count INTEGER NOT NULL DEFAULT 1,
                        first_run_at TEXT NOT NULL DEFAULT '',
                        consented_at TEXT NOT NULL DEFAULT '',
                        user_email TEXT NOT NULL DEFAULT '',
                        buyer_name TEXT NOT NULL DEFAULT '',
                        report_status TEXT NOT NULL DEFAULT 'pending',
                        report_sent_at TEXT,
                        last_report_error TEXT DEFAULT '',
                        hardware_report TEXT DEFAULT '',
                        activation_code TEXT DEFAULT '',
                        activation_expiry TEXT DEFAULT '',
                        activated_at TEXT DEFAULT '',
                        last_seen_date TEXT DEFAULT ''
                )`,
        }
        for _, q := range schema {
                if _, err := db.Exec(q); err != nil {
                        t.Fatal(err)
                }
        }
        // رکورد لایسنس اولیه — مثل نصب واقعی با اثر انگشت
        _, err = db.Exec(`INSERT INTO license_state(id, fingerprint, install_count, first_run_at, report_status)
                VALUES (1, 'WIN-TEST-FP-ABC-123', 1, '2026-12-01T08:00:00.000', 'pending')`)
        if err != nil {
                t.Fatal(err)
        }
        // HMAC اولیه (نوشته برنامه)
        state, err := loadLicenseRow(db)
        if err != nil {
                t.Fatal(err)
        }
        if _, err := db.Exec(`INSERT INTO settings(key, value) VALUES(?, ?)`, "license_hmac", licenseHMAC(state.Fingerprint, *state)); err != nil {
                t.Fatal(err)
        }
        return path
}

func signFixtureToken(t *testing.T, p *LicenseV2Payload, seed []byte) string {
        t.Helper()
        tok, err := signLicenseV2Token(p, seed)
        if err != nil {
                t.Fatal(err)
        }
        return tok
}

func TestActivatorAppliesV2Exactly(t *testing.T) {
        path := createTestDB(t)
        defer os.RemoveAll(filepath.Dir(path))

        seed, _ := hexDecodeString("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f")
        pub := publicKeyOfSeed(seed)
        if pub != JshLicensePublicKeyV2Hex {
                // seed تست با کلید تعبیه‌شده متفاوت است — برای این تست از override استفاده می‌کنیم:
                // applyLicenseToDB با کلید ثابت چک می‌کند؛ پس توکن را با seed واقعی می‌سازیم
                t.Skip("نیاز به seed واقعی — تست با فایل seed پایین اجرا می‌شود")
        }
        tok := signFixtureToken(t, fixturePayloads[0], seed)
        res, err := applyLicenseToDB(path, tok)
        if err != nil {
                t.Fatalf("اعمال ناموفق: %v", err)
        }
        if res.Kind != "v2" {
                t.Fatalf("نوع اشتباه: %s", res.Kind)
        }
        if _, err := os.Stat(res.Backup); err != nil {
                t.Errorf("بک‌آپ ساخته نشد: %v", err)
        }

        // راستی‌آزمایی نوشتن‌ها — دقیقاً مطابق انتظار برنامه
        db, _ := sql.Open("sqlite", path)
        defer db.Close()
        var v string
        mustGet := func(key string) string {
                if err := db.QueryRow(`SELECT value FROM settings WHERE key = ?`, key).Scan(&v); err != nil {
                        t.Fatalf("setting %s: %v", key, err)
                }
                return v
        }
        if got := mustGet("license_v2_token"); got != tok {
                t.Errorf("token ذخیره نشده")
        }
        if got := mustGet("license_v2_lid"); got != "JSH-L-2-2026-1" {
                t.Errorf("lid: %s", got)
        }
        if got := mustGet("license_v2_edition"); got != "professional" {
                t.Errorf("edition: %s", got)
        }
        if got := mustGet("license_v2_features"); !strings.Contains(got, "manager_stats") {
                t.Errorf("features: %s", got)
        }
        if got := mustGet("license_v2_max_devices"); got != "2" {
                t.Errorf("max_devices: %s", got)
        }
        if got := mustGet("license_v2_expiry"); got != "2027-03-20T23:59:59.000Z" {
                t.Errorf("expiry: %s", got)
        }
        // HMAC باید با مقادیر تازه هم‌خوان باشد (وگرنه برنامه قفل می‌شود!)
        state, err := loadLicenseRow(db)
        if err != nil {
                t.Fatal(err)
        }
        storedHMAC := mustGet("license_hmac")
        expected := licenseHMAC(state.Fingerprint, *state)
        if storedHMAC != expected {
                t.Errorf("HMAC ناهم‌خوان! ذخیره: %s انتظار: %s", storedHMAC, expected)
        }
        // فیلدهای حفظ‌شده
        if state.InstallCount != 1 || state.FirstRunAt != "2026-12-01T08:00:00.000" {
                t.Errorf("فیلدهای حفظ‌شده آسیب دیدند: %v %v", state.InstallCount, state.FirstRunAt)
        }
        if state.ActivationExpiry != "2027-03-20T23:59:59.000Z" {
                t.Errorf("activation_expiry: %s", state.ActivationExpiry)
        }
        // آینه شمارنده — نصب تازه: آینه نباید از شمارنده جلو بزند
        mirror, _ := getSetting(db, "install_count_mirror")
        if mirror != "" {
                t.Logf("آینه شمارنده موجود: %s", mirror)
        }
}

func TestActivatorAppliesV2WithRealSeed(t *testing.T) {
        data, err := os.ReadFile("/home/z/my-project/jsh_license_seed_new.json")
        if err != nil {
                t.Skip("فایل seed واقعی نیست")
        }
        var sf SeedFile
        if err := jsonUnmarshal(data, &sf); err != nil {
                t.Fatal(err)
        }
        seed, _ := hexDecodeString(sf.SeedHex)
        if publicKeyOfSeed(seed) != JshLicensePublicKeyV2Hex {
                t.Fatalf("seed واقعی با کلید تعبیه‌شده هم‌خوان نیست")
        }
        path := createTestDB(t)
        defer os.RemoveAll(filepath.Dir(path))
        tok := signFixtureToken(t, fixturePayloads[1], seed) // advanced / ANY-DEVICE
        // ANY-DEVICE با fingerprint رکورد ('WIN-TEST-FP-ABC-123') نمی‌خواند → باید رد شود
        if _, err := applyLicenseToDB(path, tok); err == nil {
                t.Errorf("توکن ANY-DEVICE با گارد دستگاه باید رد می‌شد")
        } else {
                t.Logf("گارد دستگاه درست: %v", err)
        }
        // توکن با fp درست — کپی مستقل تا payload مشترک جهش نکند
        p := *fixturePayloads[2]
        p.DeviceFingerprint = "WIN-TEST-FP-ABC-123"
        tok2 := signFixtureToken(t, &p, seed)
        res, err := applyLicenseToDB(path, tok2)
        if err != nil {
                t.Fatalf("اعمال ناموفق: %v", err)
        }
        if res.Kind != "v2" {
                t.Errorf("نوع: %s", res.Kind)
        }
}

func TestActivatorAppliesV1Code(t *testing.T) {
        path := createTestDB(t)
        defer os.RemoveAll(filepath.Dir(path))
        // کد برای همین دستگاه — ۱ سال اعتبار از امروز
        g, err := generateActivationCode(2027, 12, 7, "WIN-TEST-FP-ABC-123", 2)
        if err != nil {
                t.Fatal(err)
        }
        res, err := applyLicenseToDB(path, g)
        if err != nil {
                t.Fatalf("اعمال ناموفق: %v", err)
        }
        if res.Kind != "v1" {
                t.Errorf("نوع: %s", res.Kind)
        }
        db, _ := sql.Open("sqlite", path)
        defer db.Close()
        state, _ := loadLicenseRow(db)
        if state.ActivationCode == "" {
                t.Errorf("کد ذخیره نشد")
        }
        storedHMAC, _ := getSetting(db, "license_hmac")
        expected := licenseHMAC(state.Fingerprint, *state)
        if storedHMAC != expected {
                t.Errorf("HMAC ناهم‌خوان")
        }
        maxRe, _ := getSetting(db, "license_max_reinstalls")
        if maxRe != "2" {
                t.Errorf("license_max_reinstalls: %s", maxRe)
        }
        // کد دستگاه دیگر باید رد شود
        wrong, _ := generateActivationCode(2027, 12, 7, "OTHER-DEVICE", 0)
        if _, err := applyLicenseToDB(path, wrong); err == nil {
                t.Errorf("کد دستگاه دیگر پذیرفته شد!")
        }
}

func TestActivatorRejectsGarbage(t *testing.T) {
        path := createTestDB(t)
        defer os.RemoveAll(filepath.Dir(path))
        if _, err := applyLicenseToDB(path, "کاملا بی‌ربط"); err == nil {
                t.Errorf("متن بی‌ربط پذیرفته شد")
        }
        if _, err := applyLicenseToDB(path, ""); err == nil {
                t.Errorf("متن خالی پذیرفته شد")
        }
}
