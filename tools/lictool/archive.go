// آرشیو صادره‌ها — CSV با BOM برای اکسل + شماره‌گذاری لایسنس‌ها
package main

import (
        "fmt"
        "os"
        "path/filepath"
        "strings"
        "sync"
)

const archiveFileName = "jsh_license_archive.csv"

var archiveMu sync.Mutex

// archivePath — کنار exe یا در مسیر فعلی
func archivePath() string {
        if exe, err := os.Executable(); err == nil {
                p := filepath.Join(filepath.Dir(exe), archiveFileName)
                if _, err := os.Stat(filepath.Dir(exe)); err == nil {
                        return p
                }
        }
        return archiveFileName
}

var archiveHeader = []string{
        "kind", "code_or_token", "license_id", "customer",
        "fingerprint", "edition", "platform", "max_devices",
        "expiry_jalali", "created_at",
}

func appendArchiveV1(code, deviceID string, expiryJ epochDate, maxRe int) {
        row := []string{
                "activation_code", code, "", "",
                shortDeviceID(deviceID), "", "", fmt.Sprintf("%d", maxRe),
                formatJalali(expiryJ), nowLocalISO(),
        }
        appendArchiveRow(row)
}

func appendArchiveV2(p *LicenseV2Payload, token string) {
        row := []string{
                "license_v2", token, p.LicenseID, p.CustomerID,
                p.DeviceFingerprint, p.Edition, p.Platform, fmt.Sprintf("%d", p.MaxDevices),
                "", nowLocalISO(),
        }
        appendArchiveRow(row)
}

func appendArchiveRow(row []string) {
        archiveMu.Lock()
        defer archiveMu.Unlock()
        p := archivePath()
        writeHeader := false
        if _, err := os.Stat(p); err != nil {
                writeHeader = true
        }
        f, err := os.OpenFile(p, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
        if err != nil {
                return
        }
        defer f.Close()
        if writeHeader {
                // BOM برای اکسل + سربرگ
                f.Write([]byte("\xEF\xBB\xBF"))
                f.Write([]byte(strings.Join(archiveHeader, ",") + "\r\n"))
        }
        escaped := make([]string, len(row))
        for i, v := range row {
                escaped[i] = csvEscape(v)
        }
        f.Write([]byte(strings.Join(escaped, ",") + "\r\n"))
}

func csvEscape(s string) string {
        if strings.ContainsAny(s, ",\"\n\r") {
                return "\"" + strings.ReplaceAll(s, "\"", "\"\"") + "\""
        }
        return s
}

// archiveNextSeq — شماره بعدی لایسنس v2 (تعداد ردیف‌های license_v2 + ۱)
func archiveNextSeq() int {
        archiveMu.Lock()
        defer archiveMu.Unlock()
        p := archivePath()
        data, err := os.ReadFile(p)
        if err != nil {
                return 1
        }
        lines := strings.Split(string(data), "\n")
        n := 0
        for i, ln := range lines {
                if i == 0 && strings.HasPrefix(ln, "\xEF\xBB\xBF") {
                        ln = ln[3:]
                }
                ln = strings.TrimRight(ln, "\r")
                if strings.Contains(ln, ",license_v2,") || strings.HasPrefix(ln, "license_v2,") {
                        n++
                }
        }
        return n + 1
}

func nowLocalISO() string {
        return nowLocal().Format("2006-01-02T15:04:05")
}

// reportMenu — نمایش آخرین صادره‌ها
func reportMenu() {
        printLine("\n┌── گزارش صادره‌ها ──")
        p := archivePath()
        data, err := os.ReadFile(p)
        if err != nil {
                printLine("هنوز چیزی صادر نشده است. آرشیو در: " + p)
                pause()
                return
        }
        lines := strings.Split(string(data), "\n")
        // حذف BOM سربرگ
        for i, ln := range lines {
                lines[i] = strings.TrimRight(strings.TrimPrefix(ln, "\xEF\xBB\xBF"), "\r")
        }
        if len(lines) <= 1 {
                printLine("آرشیو خالی است: " + p)
                pause()
                return
        }
        const maxShow = 15
        start := 1
        if len(lines)-1 > maxShow {
                start = len(lines) - maxShow
                printf("(نمایش %s مورد آخر از %s)\n", toPersianDigits(fmt.Sprint(len(lines)-start)), toPersianDigits(fmt.Sprint(len(lines)-1)))
        }
        printf("%-6s %-14s %-18s %-16s %s\n", "نوع", "شناسه/هش", "مشتری", "اعتبار", "زمان صدور")
        for i := start; i < len(lines); i++ {
                if lines[i] == "" {
                        continue
                }
                cols := splitCSVLine(lines[i])
                if len(cols) < 10 {
                        continue
                }
                kind := map[string]string{"activation_code": "کد", "license_v2": "توکن"}[cols[0]]
                if kind == "" {
                        kind = cols[0]
                }
                idOrHash := cols[2]
                if idOrHash == "" {
                        idOrHash = cols[4]
                }
                licShort := idOrHash
                if len(licShort) > 18 {
                        licShort = licShort[:18] + "…"
                }
                printf("%-6s %-14s %-18s %-16s %s\n", kind, licShort, cols[3], cols[8], cols[9])
        }
        printf("\nآرشیو کامل: %s\n", p)
        pause()
}

// splitCSVLine — تجزیه ساده CSV با کوتیشن
func splitCSVLine(line string) []string {
        var out []string
        var cur strings.Builder
        inQ := false
        for i := 0; i < len(line); i++ {
                c := line[i]
                switch {
                case inQ:
                        if c == '"' {
                                if i+1 < len(line) && line[i+1] == '"' {
                                        cur.WriteByte('"')
                                        i++
                                } else {
                                        inQ = false
                                }
                        } else {
                                cur.WriteByte(c)
                        }
                case c == '"':
                        inQ = true
                case c == ',':
                        out = append(out, cur.String())
                        cur.Reset()
                default:
                        cur.WriteByte(c)
                }
        }
        out = append(out, cur.String())
        return out
}
