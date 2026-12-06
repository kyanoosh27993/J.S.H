// فعالساز — اعمال لایسنس روی بانک برنامه J.S.H در دستگاه مشتری
// نوشتن‌ها عیناً مطابق LicenseV2Service.activate / ActivationService.activate
package main

import (
	"crypto/hmac"
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	_ "modernc.org/sqlite"
)

const dbFileName = "jsh_dashboard.db"
const licenseSaltPrefix = "JSH::AVRIN_SEGAL::LICENSE"

// LicenseRow رکورد license_state (id=1)
type LicenseRow struct {
	ID             int
	Fingerprint    string
	InstallCount   int
	FirstRunAt     string
	ConsentedAt    string
	UserEmail      string
	BuyerName      string
	ReportStatus   string
	ReportSentAt   sql.NullString
	LastReportErr  string
	HardwareReport string
	ActivationCode string
	ActivationExpiry string
	ActivatedAt    string
	LastSeenDate   string
}

// licenseHMAC — عیناً مطابق LicenseIntegrity.compute در supervisor_service.dart
// payload = fingerprint|install_count|user_email|buyer_name|consented_at|report_status|first_run_at
func licenseHMAC(fingerprint string, r LicenseRow) string {
	key := []byte(licenseSaltPrefix + "|HMAC|" + fingerprint)
	payload := strings.Join([]string{
		r.Fingerprint,
		fmt.Sprintf("%d", r.InstallCount),
		r.UserEmail,
		r.BuyerName,
		r.ConsentedAt,
		r.ReportStatus,
		r.FirstRunAt,
	}, "|")
	m := hmac.New(sha256.New, key)
	m.Write([]byte(payload))
	return hex.EncodeToString(m.Sum(nil))
}

// discoverDB — یافتن بانک برنامه (الگوی InstallPaths.resolveBaseDir):
//  1. کنار همین ابزار (حالت پرتابل — ابزار در پوشه نصب کپی می‌شود)
//  2. مسیر پشتیبانی ویندوز: %APPDATA%\com.example\jsh_service_dashboard\
//  3. %LOCALAPPDATA% هم بررسی می‌شود
//  4. در صورت شکست: ورود دستی مسیر
func discoverDB() (string, []string) {
	var candidates []string
	// ۱ — کنار exe/ابزار
	if exe, err := os.Executable(); err == nil {
		candidates = append(candidates, filepath.Join(filepath.Dir(exe), dbFileName))
	}
	if wd, err := os.Getwd(); err == nil {
		candidates = append(candidates, filepath.Join(wd, dbFileName))
	}
	// ۲/۳ — مسیرهای پشتیبانی (path_provider ویندوز: APPDATA + LOCALAPPDATA)
	for _, env := range []string{"APPDATA", "LOCALAPPDATA"} {
		if base := os.Getenv(env); base != "" {
			candidates = append(candidates,
				filepath.Join(base, "com.example", "jsh_service_dashboard", dbFileName))
		}
	}
	// PROGRAMDATA برای نصب همه‌کاربره (نادر)
	if pd := os.Getenv("PROGRAMDATA"); pd != "" {
		candidates = append(candidates, filepath.Join(pd, "JSH", dbFileName))
	}
	var found []string
	for _, c := range candidates {
		if st, err := os.Stat(c); err == nil && !st.IsDir() {
			found = append(found, c)
		}
	}
	return "", found
}

// openDB — باز کردن بانک (فقط-خواندن برای کشف؛ نوشتن بعد از بک‌آپ)
func openDB(path string) (*sql.DB, error) {
	// journal_mode=WAL ممکن است فایل‌های -wal داشته باشد — درایور pure-Go پشتیبانی می‌کند
	return sql.Open("sqlite", path)
}

// loadLicenseRow — خواندن رکورد لایسنس
func loadLicenseRow(db *sql.DB) (*LicenseRow, error) {
	row := db.QueryRow(`SELECT id, fingerprint, install_count, first_run_at, consented_at,
		user_email, buyer_name, report_status, report_sent_at, last_report_error,
		hardware_report, activation_code, activation_expiry, activated_at, last_seen_date
		FROM license_state WHERE id = 1`)
	var r LicenseRow
	err := row.Scan(&r.ID, &r.Fingerprint, &r.InstallCount, &r.FirstRunAt, &r.ConsentedAt,
		&r.UserEmail, &r.BuyerName, &r.ReportStatus, &r.ReportSentAt, &r.LastReportErr,
		&r.HardwareReport, &r.ActivationCode, &r.ActivationExpiry, &r.ActivatedAt, &r.LastSeenDate)
	if err == sql.ErrNoRows {
		return nil, errors.New("رکورد لایسنس هنوز ساخته نشده — برنامه را یک بار اجرا کنید تا اثر انگشت ثبت شود")
	}
	if err != nil {
		return nil, err
	}
	return &r, nil
}

// getSetting / setSetting — جدول settings
func getSetting(db *sql.DB, key string) (string, error) {
	var v string
	err := db.QueryRow(`SELECT value FROM settings WHERE key = ?`, key).Scan(&v)
	if err == sql.ErrNoRows {
		return "", nil
	}
	return v, err
}

func setSetting(db *sql.DB, key, value string) error {
	_, err := db.Exec(`INSERT INTO settings(key, value) VALUES(?, ?)
		ON CONFLICT(key) DO UPDATE SET value = excluded.value`, key, value)
	return err
}

// backupDB — بک‌آپ ایمن قبل از نوشتن (حفظ -wal/-shm)
func backupDB(path string) (string, error) {
	ts := time.Now().Format("20060102-150405")
	bak := path + ".bak-" + ts
	in, err := os.ReadFile(path)
	if err != nil {
		return "", err
	}
	if err := os.WriteFile(bak, in, 0o644); err != nil {
		return "", err
	}
	// فایل‌های WAL/SHM هم کپی شوند (اگر هستند)
	for _, ext := range []string{"-wal", "-shm"} {
		if b, err := os.ReadFile(path + ext); err == nil {
			_ = os.WriteFile(bak+ext, b, 0o644)
		}
	}
	return bak, nil
}

// ApplyResult نتیجه اعمال لایسنس
type ApplyResult struct {
	Kind     string // v1 | v2
	Backup   string
	Expiry   string
	Detail   string
}

// applyLicenseToDB — تنها نقطه نوشتن فعالساز؛ گام‌به‌گام مطابق سرویس برنامه:
// v2: LicenseV2Service.activate | v1: ActivationService.activate
func applyLicenseToDB(dbPath, licenseInput string) (*ApplyResult, error) {
	input := strings.TrimSpace(licenseInput)
	if input == "" {
		return nil, errors.New("متن لایسنس خالی است")
	}

	db, err := openDB(dbPath)
	if err != nil {
		return nil, fmt.Errorf("باز کردن بانک ناموفق: %v", err)
	}
	defer db.Close()

	state, err := loadLicenseRow(db)
	if err != nil {
		return nil, err
	}
	if strings.TrimSpace(state.Fingerprint) == "" {
		return nil, errors.New("اثر انگشت دستگاه در بانک ثبت نشده — برنامه را یک بار اجرا کنید")
	}

	// ── مسیر نسخه ۲: توکن امضاشده ──
	res := &ApplyResult{}
	if strings.HasPrefix(input, "JSHLIC2.") {
		vr := verifyLicenseV2Token(input, state.Fingerprint, JshLicensePublicKeyV2Hex)
		if vr.Err != "" {
			return nil, errors.New(vr.Err)
		}
		p := vr.Payload
		// بک‌آپ قبل از هر نوشتن
		bak, err := backupDB(dbPath)
		if err != nil {
			return nil, fmt.Errorf("بک‌آپ ناموفق — نوشتن لغو شد: %v", err)
		}
		res.Backup = bak
		feats := strings.Join(licenseV2Editions[p.Edition], ",")
		now := time.Now()
		today := epochDate{y: now.Year(), m: int(now.Month()), d: now.Day()}
		lastSeen := today.toISO()

		tx, err := db.Begin()
		if err != nil {
			return nil, err
		}
		writes := []struct {
			q string
			a []interface{}
		}{
			{"INSERT INTO settings(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", []interface{}{"license_v2_token", input}},
			{"INSERT INTO settings(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", []interface{}{"license_v2_lid", p.LicenseID}},
			{"INSERT INTO settings(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", []interface{}{"license_v2_customer", p.CustomerID}},
			{"INSERT INTO settings(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", []interface{}{"license_v2_edition", p.Edition}},
			{"INSERT INTO settings(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", []interface{}{"license_v2_features", feats}},
			{"INSERT INTO settings(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", []interface{}{"license_v2_max_devices", fmt.Sprintf("%d", p.MaxDevices)}},
			{"INSERT INTO settings(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", []interface{}{"license_v2_key_id", p.KeyID}},
			// license_v2_expiry — عیناً رشته exp توکن (مطابق payload.expiry.toIso8601String)
			{"INSERT INTO settings(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", []interface{}{"license_v2_expiry", p.Expiry}},
		}
		for _, w := range writes {
			if _, err := tx.Exec(w.q, w.a...); err != nil {
				_ = tx.Rollback()
				return nil, err
			}
		}
		// به‌روزرسانی رکورد لایسنس — فقط سه فیلد (بقیه از رکورد موجود حفظ می‌شوند)
		activatedAt := now.Format("2006-01-02T15:04:05.000")
		newExpiry := p.Expiry
		if _, err := tx.Exec(`UPDATE license_state SET activation_expiry = ?, activated_at = ?, last_seen_date = ? WHERE id = 1`,
			newExpiry, activatedAt, lastSeen); err != nil {
			_ = tx.Rollback()
			return nil, err
		}
		// محاسبه مجدد HMAC با مقادیر تازه (مطابق LicenseIntegrity.write)
		var fresh LicenseRow
		if err := tx.QueryRow(`SELECT id, fingerprint, install_count, first_run_at, consented_at,
			user_email, buyer_name, report_status, report_sent_at, last_report_error,
			hardware_report, activation_code, activation_expiry, activated_at, last_seen_date
			FROM license_state WHERE id = 1`).Scan(&fresh.ID, &fresh.Fingerprint, &fresh.InstallCount,
			&fresh.FirstRunAt, &fresh.ConsentedAt, &fresh.UserEmail, &fresh.BuyerName,
			&fresh.ReportStatus, &fresh.ReportSentAt, &fresh.LastReportErr, &fresh.HardwareReport,
			&fresh.ActivationCode, &fresh.ActivationExpiry, &fresh.ActivatedAt, &fresh.LastSeenDate); err != nil {
			_ = tx.Rollback()
			return nil, err
		}
		h := licenseHMAC(fresh.Fingerprint, fresh)
		if _, err := tx.Exec(`INSERT INTO settings(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value`,
			"license_hmac", h); err != nil {
			_ = tx.Rollback()
			return nil, err
		}
		if _, err := tx.Exec(`INSERT INTO settings(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value`,
			"last_seen_mirror", lastSeen); err != nil {
			_ = tx.Rollback()
			return nil, err
		}
		if err := tx.Commit(); err != nil {
			return nil, err
		}
		res.Kind = "v2"
		res.Expiry = newExpiry
		res.Detail = fmt.Sprintf("لایسنس %s / نسخه %s / %s", p.LicenseID, p.Edition, p.CustomerID)
		return res, nil
	}

	// ── مسیر نسخه ۱: کد فعال‌سازی JSH- ──
	code := normalizeActivationCode(toEnglishDigitsStr(input))
	// امروزِ دستگاه مشتری + آخرین تاریخ دیده‌شده (ضد عقب‌بردن)
	today := todayLocalDate()
	var lastSeen *epochDate
	if state.LastSeenDate != "" {
		if t, err := time.Parse("2006-01-02T15:04:05", state.LastSeenDate); err == nil {
			ls := epochDate{y: t.Year(), m: int(t.Month()), d: t.Day()}
			lastSeen = &ls
		} else if t, err := time.Parse("2006-01-02", state.LastSeenDate); err == nil {
			ls := epochDate{y: t.Year(), m: int(t.Month()), d: t.Day()}
			lastSeen = &ls
		}
	}
	chk, expDays, maxRe, _ := verifyActivationCode(input, state.Fingerprint, today, lastSeen)
	switch chk {
	case ActOK:
	case ActBadFormat:
		return nil, errors.New("قالب کد فعال‌سازی درست نیست")
	case ActTampered:
		return nil, errors.New("کد فعال‌سازی معتبر نیست (دستکاری‌شده)")
	case ActWrongDevice:
		return nil, errors.New("این کد برای دستگاه دیگری صادر شده است")
	case ActExpired:
		return nil, errors.New("اعتبار کد فعال‌سازی به پایان رسیده است")
	case ActWrongVersion:
		return nil, errors.New("این کد برای نسخه دیگری از برنامه است")
	}
	bak, err := backupDB(dbPath)
	if err != nil {
		return nil, fmt.Errorf("بک‌آپ ناموفق — نوشتن لغو شد: %v", err)
	}
	res.Backup = bak
	expiryISO := ""
	if expDays > 0 {
		g := epochFromDays(expDays)
		expiryISO = expiryNoonUTC(g).Format("2006-01-02T15:04:05.000")
	}
	now := time.Now()
	todayISO := today.toISO()
	activatedAt := now.Format("2006-01-02T15:04:05.000")

	tx, err := db.Begin()
	if err != nil {
		return nil, err
	}
	if _, err := tx.Exec(`INSERT INTO settings(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value`,
		"license_max_reinstalls", fmt.Sprintf("%d", maxRe)); err != nil {
		_ = tx.Rollback()
		return nil, err
	}
	if _, err := tx.Exec(`UPDATE license_state SET activation_code = ?, activation_expiry = ?, activated_at = ?, last_seen_date = ? WHERE id = 1`,
		code, expiryISO, activatedAt, todayISO); err != nil {
		_ = tx.Rollback()
		return nil, err
	}
	var fresh LicenseRow
	if err := tx.QueryRow(`SELECT id, fingerprint, install_count, first_run_at, consented_at,
		user_email, buyer_name, report_status, report_sent_at, last_report_error,
		hardware_report, activation_code, activation_expiry, activated_at, last_seen_date
		FROM license_state WHERE id = 1`).Scan(&fresh.ID, &fresh.Fingerprint, &fresh.InstallCount,
		&fresh.FirstRunAt, &fresh.ConsentedAt, &fresh.UserEmail, &fresh.BuyerName,
		&fresh.ReportStatus, &fresh.ReportSentAt, &fresh.LastReportErr, &fresh.HardwareReport,
		&fresh.ActivationCode, &fresh.ActivationExpiry, &fresh.ActivatedAt, &fresh.LastSeenDate); err != nil {
		_ = tx.Rollback()
		return nil, err
	}
	h := licenseHMAC(fresh.Fingerprint, fresh)
	if _, err := tx.Exec(`INSERT INTO settings(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value`,
		"license_hmac", h); err != nil {
		_ = tx.Rollback()
		return nil, err
	}
	if _, err := tx.Exec(`INSERT INTO settings(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value`,
		"last_seen_mirror", todayISO); err != nil {
		_ = tx.Rollback()
		return nil, err
	}
	if err := tx.Commit(); err != nil {
		return nil, err
	}
	res.Kind = "v1"
	res.Expiry = expiryISO
	res.Detail = fmt.Sprintf("کد فعال‌سازی — انقضا %s", expiryISO)
	return res, nil
}

func (e epochDate) toISO() string {
	return fmt.Sprintf("%04d-%02d-%02d", e.y, e.m, e.d)
}

// statusOfDB — وضعیت فعال‌سازی فعلی بانک (نمایش در فعالساز)
func statusOfDB(dbPath string) (string, error) {
	db, err := openDB(dbPath)
	if err != nil {
		return "", err
	}
	defer db.Close()
	state, err := loadLicenseRow(db)
	if err != nil {
		return "", err
	}
	var sb strings.Builder
	sb.WriteString("اثر انگشت دستگاه: " + displayDeviceID(state.Fingerprint) + "\n")
	if state.ActivationCode != "" {
		sb.WriteString("کد فعال‌سازی فعلی: " + state.ActivationCode + "\n")
	}
	if state.ActivationExpiry != "" {
		sb.WriteString("انقضای ثبت‌شده: " + state.ActivationExpiry + "\n")
	}
	v2lid, _ := getSetting(db, "license_v2_lid")
	if v2lid != "" {
		ed, _ := getSetting(db, "license_v2_edition")
		sb.WriteString("لایسنس نسخه ۲: " + v2lid + " / نسخه " + ed + "\n")
	}
	sb.WriteString(fmt.Sprintf("شمار نصب: %d | خریدار: %s", state.InstallCount, state.BuyerName))
	return sb.String(), nil
}

// displayDeviceId — نمایش چندقطعه‌ای برای خوانایی (همان سرویس برنامه)
func displayDeviceID(raw string) string {
	if len(raw) <= 16 {
		return raw
	}
	var chunks []string
	for i := 0; i < len(raw); i += 8 {
		end := i + 8
		if end > len(raw) {
			end = len(raw)
		}
		chunks = append(chunks, raw[i:end])
	}
	return strings.Join(chunks, "-")
}
