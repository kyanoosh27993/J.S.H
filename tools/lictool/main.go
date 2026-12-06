// J.S.H License Tool — مولد کد فعال‌سازی، مولد توکن لایسنس نسخه ۲ و فعالساز
// ابزار خصوصی سازنده — هرگز برای مشتری ارسال نمی‌شود
package main

import (
        "bufio"
        "encoding/json"
        "fmt"
        "os"
        "path/filepath"
        "strconv"
        "strings"
)

// ─────────── ورودی/خروجی کنسول ───────────

var stdin *bufio.Reader

func init() {
        stdin = bufio.NewReader(os.Stdin)
}

func printLine(s string) { fmt.Println(s) }

func printf(format string, a ...interface{}) { fmt.Printf(format, a...) }

// ask — پرسش با مقدار پیش‌فرض
func ask(prompt, def string) string {
        if def != "" {
                printf("%s [%s]: ", prompt, toPersianDigits(def))
        } else {
                printf("%s: ", prompt)
        }
        line, _ := stdin.ReadString('\n')
        line = strings.TrimSpace(toEnglishDigitsStr(line))
        if line == "" && def != "" {
                return def
        }
        return line
}

func askInt(prompt string, def int) int {
        for {
                s := ask(prompt, strconv.Itoa(def))
                n, err := strconv.Atoi(s)
                if err == nil {
                        return n
                }
                printf("  ✗ عدد معتبر وارد کنید.\n")
        }
}

func askShamsiDate(prompt string) epochDate {
        for {
                s := ask(prompt+" (شمسی، مثل ۱۴۰۶/۰۹/۰۴)", "")
                if j, err := parseShamsiDate(s); err == nil {
                        return j
                }
                if g, err := parseGregorianDate(s); err == nil {
                        printf("  (تاریخ میلادی پذیرفته شد)\n")
                        return g
                }
                printf("  ✗ قالب تاریخ درست نیست.\n")
        }
}

func chooseOption(prompt string, options []string, def int) int {
        maxOpt := len(options)
        if maxOpt == 0 {
                maxOpt = 9 // منوی اصلی — گزینه‌ها بیرون چاپ می‌شوند (۱ تا ۹)
        }
        if prompt != "" {
                printf("%s\n", prompt)
        }
        for i, o := range options {
                marker := " "
                if i+1 == def {
                        marker = "»"
                }
                printf("  %s %s) %s\n", marker, toPersianDigits(strconv.Itoa(i+1)), o)
        }
        for {
                s := ask("انتخاب", strconv.Itoa(def))
                n, err := strconv.Atoi(s)
                if err == nil && n >= 1 && n <= maxOpt {
                        return n
                }
                printf("  ✗ شماره درست را وارد کنید.\n")
        }
}

func pause() {
        printf("\n── Enter برای ادامه ── ")
        stdin.ReadString('\n')
}

func readFileSync(path string) ([]byte, error) {
        return os.ReadFile(path)
}

func writeFileAtomic(path string, data []byte, perm os.FileMode) error {
        tmp := path + ".tmp"
        if err := os.WriteFile(tmp, data, perm); err != nil {
                return err
        }
        return os.Rename(tmp, path)
}

// ─────────── کنسول ویندوز: فعال‌سازی UTF-8 ───────────

func setupWindowsConsole() {
        // SetConsoleOutputCP(65001) — نمایش درست فارسی در cmd
        kernel32 := newLazyKernel32()
        if kernel32 != nil {
                _ = kernel32(65001)
        }
}

// ─────────── منوی اصلی ───────────

func main() {
        setupWindowsConsole()
        printLine("╔══════════════════════════════════════════════════════╗")
        printLine("║   ابزار لایسنس J.S.H — مولد کد فعال‌سازی / فعالساز    ║")
        printLine("║   نسخه ۳٫۶٫۲ — ابزار خصوصی سازنده                     ║")
        printLine("╚══════════════════════════════════════════════════════╝")
        printLine("")
        for {
                printLine("────────────────────────────────────────────")
                printLine("۱) مولد کد فعال‌سازی (JSH-… — همه نسخه‌های برنامه)")
                printLine("۲) مولد توکن لایسنس نسخه ۲ (JSHLIC2 — امضای دیجیتال)")
                printLine("۳) فعالساز — اعمال لایسنس روی بانک برنامه مشتری")
                printLine("۴) نمایش وضعیت لایسنس بانک")
                printLine("۵) گزارش صادره‌ها (آرشیو CSV)")
                printLine("۶) کلید: بررسی فایل کلید / ساخت جفت‌کلید جدید")
                printLine("۷) محاسبه هش کوتاه دستگاه")
                printLine("۰) خروج")
                // گزینه ۰ (خروج) هم مجاز است — تفاوت با chooseOption عادی
                var n int
                for {
                        s := ask("یک گزینه را انتخاب کنید", "1")
                        v, err := strconv.Atoi(s)
                        if err == nil && v >= 0 && v <= 7 {
                                n = v
                                break
                        }
                        printf("  ✗ شماره درست را وارد کنید (۰ تا ۷).\n")
                }
                if n == 0 {
                        return
                }
                switch n {
                case 1:
                        generateV1Menu()
                case 2:
                        generateV2Menu()
                case 3:
                        activatorMenu()
                case 4:
                        statusMenu()
                case 5:
                        reportMenu()
                case 6:
                        keyMenu()
                case 7:
                        hashMenu()
                case 0:
                        return
                }
        }
}

// ─────────── ۱) مولد کد v1 ───────────

func generateV1Menu() {
        printLine("\n┌── مولد کد فعال‌سازی (متصل به دستگاه) ──")
        printLine("شناسه دستگاه را از صفحه فعال‌سازی برنامه مشتری بگیرید (اثر انگشت کامل).")
        deviceID := ask("شناسه کامل دستگاه", "")
        if deviceID == "" {
                printf("✗ شناسه دستگاه خالی است.\n")
                return
        }
        j := askShamsiDate("تاریخ پایان اعتبار")
        maxRe := askInt("سقف نصب مجدد روی همان دستگاه (۰ = پیش‌فرض برنامه یعنی ۳ بار)", 0)
        g := toGregorian(j)
        code, err := generateActivationCode(g.y, g.m, g.d, deviceID, maxRe)
        if err != nil {
                printf("✗ خطا: %v\n", err)
                return
        }
        printf("\n┌──────────────────────────────────────\n")
        printf("│ کد فعال‌سازی: %s\n", code)
        printf("│ هش کوتاه دستگاه: %s\n", shortDeviceID(deviceID))
        printf("│ اعتبار تا (شمسی): %s — پایان روز\n", toPersianDigits(formatJalali(j)))
        printf("│ سقف نصب مجدد: %s\n", toPersianDigits(strconv.Itoa(maxRe)))
        printf("└──────────────────────────────────────\n")
        // اعتبارسنجی برگشتی خودکار — گارد داخلی
        today := todayLocalDate()
        chk, _, _, _ := verifyActivationCode(code, deviceID, today, nil)
        if chk != ActOK {
                printf("⚠️ هشدار: کد تولیدشده در راستی‌آزمایی برگشتی رد شد (%d) — با پشتیبانی تماس بگیرید.\n", chk)
                return
        }
        printf("✓ راستی‌آزمایی برگشتی: کد معتبر است.\n")
        appendArchiveV1(code, deviceID, j, maxRe)
        pause()
}

// ─────────── ۲) مولد توکن v2 ───────────

func findSeedFile() string {
        var candidates []string
        if exe, err := os.Executable(); err == nil {
                candidates = append(candidates, filepath.Join(filepath.Dir(exe), "jsh_license_seed.json"))
        }
        if wd, err := os.Getwd(); err == nil {
                candidates = append(candidates, filepath.Join(wd, "jsh_license_seed.json"))
        }
        for _, c := range candidates {
                if _, err := os.Stat(c); err == nil {
                        return c
                }
        }
        return ""
}

func loadSeedInteractive() (*SeedFile, error) {
        p := findSeedFile()
        if p != "" {
                printf("فایل کلید پیدا شد: %s\n", p)
        } else {
                p = ask("مسیر فایل کلید (jsh_license_seed.json)", "")
                if p == "" {
                        return nil, fmt.Errorf("فایل کلید مشخص نشد")
                }
        }
        sf, err := loadSeedFile(p)
        if err != nil {
                return nil, err
        }
        // گارد تطبیق با کلید عمومی برنامه
        derived := publicKeyOfSeed(mustHex(sf.SeedHex))
        if derived != JshLicensePublicKeyV2Hex {
                return sf, fmt.Errorf(
                        "⚠️ کلید فایل با کلید عمومی داخل برنامه هم‌خوان نیست!\n"+
                                "  فایل: %s\n  برنامه: %s\n"+
                                "توکن‌های این فایل در برنامه فعلی تأیید نمی‌شوند — فایل کلید درست را کنار ابزار بگذارید.",
                        derived, JshLicensePublicKeyV2Hex)
        }
        return sf, nil
}

func generateV2Menu() {
        printLine("\n┌── مولد توکن لایسنس نسخه ۲ (امضای Ed25519) ──")
        sf, err := loadSeedInteractive()
        if err != nil {
                printf("✗ %v\n", err)
                return
        }
        customer := ask("نام/شناسه مشتری", "")
        if customer == "" {
                printf("✗ مشتری خالی است.\n")
                return
        }
        fp := ask("اثر انگشت دستگاه مشتری (خالی = لایسنس سیار ANY-DEVICE — فقط اندروید)", "")
        if fp == "" {
                fp = "ANY-DEVICE"
        }
        j := askShamsiDate("تاریخ پایان اعتبار")
        ed := chooseOption("نسخه محصول", []string{
                "trial — آزمایشی",
                "basic — پایه",
                "professional — حرفه‌ای",
                "advanced — پیشرفته",
                "enterprise — سازمانی",
        }, 3)
        editions := []string{"trial", "basic", "professional", "advanced", "enterprise"}
        edition := editions[ed-1]
        pl := chooseOption("پلتفرم", []string{"هر دو (ویندوز + اندروید)", "فقط ویندوز", "فقط اندروید"}, 1)
        platforms := []string{"both", "windows", "android"}
        platform := platforms[pl-1]
        maxDev := askInt("سقف دستگاه‌ها", 1)
        if maxDev < 1 {
                maxDev = 1
        }
        if maxDev > 50 {
                maxDev = 50
        }

        seed, err := sf.seedBytes()
        if err != nil {
                printf("✗ فایل کلید خراب است: %v\n", err)
                return
        }
        seq := archiveNextSeq()
        payload := &LicenseV2Payload{
                LicenseID:         fmt.Sprintf("JSH-L-2-%d-%d", nowUTC().Year(), seq),
                CustomerID:        customer,
                ProductID:         "JSH",
                DeviceFingerprint: fp,
                Platform:          platform,
                Edition:           edition,
                Features:          append([]string{}, licenseV2Editions[edition]...),
                IssuedAt:          isoUTC(nowUTC()),
                Expiry:            isoUTC(expiryEndOfDayUTC(j)),
                MaxDevices:        maxDev,
                Version:           LicenseV2FormatVersion,
                KeyID:             JshLicenseKeyId,
        }
        token, err := signLicenseV2Token(payload, seed)
        if err != nil {
                printf("✗ خطا در امضا: %v\n", err)
                return
        }
        // راستی‌آزمایی برگشتی — گارد داخلی
        vr := verifyLicenseV2Token(token, payload.DeviceFingerprint, publicKeyOfSeed(seed))
        if vr.Err != "" {
                printf("⚠️ هشدار: توکن تولیدشده رد شد: %v\n", vr.Err)
                return
        }
        printf("\n┌──────────────────────────────────────\n")
        printf("│ شناسه لایسنس: %s\n", payload.LicenseID)
        printf("│ مشتری: %s\n", payload.CustomerID)
        printf("│ نسخه: %s | پلتفرم: %s | سقف دستگاه: %s\n", payload.Edition, payload.Platform, toPersianDigits(strconv.Itoa(maxDev)))
        printf("│ دستگاه: %s\n", payload.DeviceFingerprint)
        printf("│ اعتبار تا (شمسی): %s — پایان روز\n", toPersianDigits(formatJalali(j)))
        printf("│\n│ توکن (برای مشتری — یک خط):\n")
        printLine(token)
        printf("└──────────────────────────────────────\n")
        appendArchiveV2(payload, token)
        pause()
}

// ─────────── ۳) فعالساز ───────────

func activatorMenu() {
        printLine("\n┌── فعالساز — اعمال لایسنس روی بانک برنامه مشتری ──")
        printLine("این ابزار را روی دستگاه مشتری اجرا کنید (کنار exe برنامه یا هر جا).")
        dbPath := pickDBPath()
        if dbPath == "" {
                printf("✗ بانک برنامه پیدا نشد. مسیر کامل فایل jsh_dashboard.db را وارد کنید.\n")
                p := ask("مسیر بانک", "")
                if p == "" {
                        return
                }
                if st, err := os.Stat(p); err != nil || st.IsDir() {
                        printf("✗ فایل در این مسیر نیست.\n")
                        return
                }
                dbPath = p
        }
        printf("بانک: %s\n", dbPath)
        st, err := statusOfDB(dbPath)
        if err != nil {
                printf("✗ %v\n", err)
                return
        }
        printLine("وضعیت فعلی:")
        printLine("  " + strings.ReplaceAll(st, "\n", "\n  "))

        printLine("\nمتن لایسنس را چگونه می‌دهید؟")
        n := chooseOption("", []string{
                "چسباندن متن (کد JSH- یا توکن JSHLIC2)",
                "خواندن از فایل متنی (مثلاً jsh_license.txt که سازنده فرستاده)",
        }, 1)
        var input string
        if n == 1 {
                printf("کد/توکن: ")
                line, _ := stdin.ReadString('\n')
                input = strings.TrimSpace(toEnglishDigitsStr(line))
        } else {
                p := ask("مسیر فایل لایسنس", "")
                if p == "" {
                        return
                }
                b, err := os.ReadFile(p)
                if err != nil {
                        printf("✗ خواندن فایل ناموفق: %v\n", err)
                        return
                }
                input = strings.TrimSpace(toEnglishDigitsStr(string(b)))
                // اگر چند خط است — خطی که لایسنس دارد
                for _, ln := range strings.Split(input, "\n") {
                        ln = strings.TrimSpace(ln)
                        if strings.HasPrefix(ln, "JSHLIC2.") || strings.HasPrefix(ln, "JSH-") {
                                input = ln
                                break
                        }
                }
        }
        if input == "" {
                printf("✗ متن لایسنس خالی است.\n")
                return
        }
        res, err := applyLicenseToDB(dbPath, input)
        if err != nil {
                printf("✗ اعمال نشد: %v\n", err)
                pause()
                return
        }
        printf("\n✓ لایسنس با موفقیت اعمال شد!\n")
        printf("  نوع: %s\n", map[string]string{"v1": "کد فعال‌سازی", "v2": "توکن نسخه ۲"}[res.Kind])
        printf("  %s\n", res.Detail)
        printf("  انقضا: %s\n", res.Expiry)
        printf("  بک‌آپ بانک: %s\n", res.Backup)
        printLine("برنامه مشتری را ببندید و دوباره باز کنید — فعال‌سازی اثر می‌کند.")
        pause()
}

func pickDBPath() string {
        _, found := discoverDB()
        if len(found) == 0 {
                return ""
        }
        if len(found) == 1 {
                return found[0]
        }
        printLine("چند بانک پیدا شد:")
        for i, f := range found {
                printf("  %s) %s\n", toPersianDigits(strconv.Itoa(i+1)), f)
        }
        n := askInt("کدام؟", 1)
        if n < 1 || n > len(found) {
                return ""
        }
        return found[n-1]
}

// ─────────── ۴) وضعیت بانک ───────────

func statusMenu() {
        printLine("\n┌── وضعیت لایسنس بانک ──")
        dbPath := pickDBPath()
        if dbPath == "" {
                printLine("✗ بانک برنامه پیدا نشد — اول ابزار را کنار exe برنامه بگذارید یا مسیر را دستی بدهید.")
                pause()
                return
        }
        printf("بانک: %s\n", dbPath)
        st, err := statusOfDB(dbPath)
        if err != nil {
                printf("✗ %v\n", err)
        } else {
                printLine(st)
        }
        pause()
}

// ─────────── ۶) کلید ───────────

func keyMenu() {
        n := chooseOption("مدیریت کلید نسخه ۲", []string{
                "بررسی فایل کلید موجود",
                "ساخت جفت‌کلید جدید (فقط وقتی کلید قبلی از دست رفته — کلید عمومی برنامه باید هم عوض شود!)",
        }, 1)
        if n == 1 {
                sf, err := loadSeedInteractive()
                if err != nil {
                        printf("%v\n", err)
                        pause()
                        return
                }
                derived := publicKeyOfSeed(mustHex(sf.SeedHex))
                printf("seed فایل:   %s\n", sf.SeedHex)
                printf("کلید عمومی: %s\n", derived)
                if derived == JshLicensePublicKeyV2Hex {
                        printLine("✓ این فایل با کلید عمومی داخل برنامه هم‌خوان است — آماده صدور.")
                } else {
                        printLine("✗ هم‌خوان نیست — توکن‌ها در برنامه فعلی رد می‌شوند.")
                }
                pause()
                return
        }
        // ساخت جفت‌کلید جدید
        printLine("⚠️ هشدار مهم: کلید جدید فقط با نسخه جدید برنامه (کلید عمومی جدید داخل آن) کار می‌کند.")
        confirm := ask("مطمئنید؟ (بله/خیر)", "خیر")
        if confirm != "بله" && confirm != "yes" && confirm != "y" {
                return
        }
        out := newKeyPair()
        p := ask("مسیر ذخیره فایل کلید (jsh_license_seed.json)", "jsh_license_seed.json")
        if st, err := os.Stat(p); err == nil && !st.IsDir() {
                ow := ask("فایل موجود است — بازنویسی شود؟ (بله/خیر)", "خیر")
                if ow != "بله" {
                        return
                }
        }
        b, _ := json.MarshalIndent(out, "", "  ")
        if err := writeFileAtomic(p, b, 0o600); err != nil {
                printf("✗ نوشتن ناموفق: %v\n", err)
                return
        }
        printf("✓ فایل کلید ذخیره شد: %s\n", p)
        printf("  کلید عمومی جدید: %s\n", out.PublicHex)
        printLine("این کلید عمومی باید در kJshLicensePublicKeyV2Hex هسته برنامه جایگزین شود و برنامه دوباره منتشر گردد.")
        printLine("فایل کلید را در جای امن بایگانی کنید — اگر گم شود صدور لایسنس نسخه ۲ غیرممکن می‌شود!")
        pause()
}

// ─────────── ۷) هش کوتاه دستگاه ───────────

func hashMenu() {
        printLine("\n┌── محاسبه هش کوتاه دستگاه ──")
        deviceID := ask("شناسه کامل دستگاه", "")
        if deviceID == "" {
                return
        }
        printf("هش کوتاه: %s\n", shortDeviceID(deviceID))
        pause()
}

func mustHex(s string) []byte {
        b, err := hexDecodeString(s)
        if err != nil {
                fmt.Fprintln(os.Stderr, "seed hex خراب است")
                os.Exit(1)
        }
        return b
}
