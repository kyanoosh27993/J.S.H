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
                printf("  ✗ Enter a valid number / عدد معتبر وارد کنید.\n")
        }
}

func askShamsiDate(prompt string) epochDate {
        for {
                s := ask(prompt+" (شمسی، مثل ۱۴۰۶/۰۹/۰۴)", "")
                if j, err := parseShamsiDate(s); err == nil {
                        return j
                }
                if g, err := parseGregorianDate(s); err == nil {
                        printf("  (Gregorian accepted / تاریخ میلادی پذیرفته شد)\n")
                        return g
                }
                printf("  ✗ Invalid date format / قالب تاریخ درست نیست.\n")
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
                s := ask("Select / انتخاب", strconv.Itoa(def))
                n, err := strconv.Atoi(s)
                if err == nil && n >= 1 && n <= maxOpt {
                        return n
                }
                printf("  ✗ Enter a valid number / شماره درست را وارد کنید.\n")
        }
}

func pause() {
        printf("\n── Press Enter / Enter برای ادامه ── ")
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

// K-12 (v3.6.3) — توضیح باگ کاربر: SetConsoleOutputCP(65001) کدپیج را درست
// می‌کند ولی فونت پیش‌فرض کنسول قدیمی cmd (Raster/Consolas) گلیف فارسی
// ندارد → همه حروف فارسی مربع نمایش داده می‌شود. راه‌حل مطمئن: همه پیام‌های
// کلیدی دوزبانه (انگلیسی اول) شدند تا در هر کنسولی خوانا باشد؛ فارسی در
// Windows Terminal و کنسول‌های یونی‌کد هم نمایش داده می‌شود.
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
        printLine("║  J.S.H License Tool — Code Generator / Activator      ║")
        printLine("║  ابزار لایسنس J.S.H — مولد کد فعال‌سازی / فعالساز       ║")
        printLine("║  v3.6.3 — Private tool (ابزار خصوصی سازنده)            ║")
        printLine("╚══════════════════════════════════════════════════════╝")
        printLine("")
        for {
                printLine("────────────────────────────────────────────")
                printLine("1) Generate activation code v1 (JSH-… — all versions) | مولد کد فعال‌سازی")
                printLine("2) Generate license token v2 (JSHLIC2 — signed)       | مولد توکن لایسنس نسخه ۲")
                printLine("3) Activator — apply license to customer DB           | فعالساز — اعمال لایسنس روی بانک مشتری")
                printLine("4) Show DB license status                             | وضعیت لایسنس بانک")
                printLine("5) Issued licenses report (CSV archive)               | گزارش صادره‌ها")
                printLine("6) Key: check file / generate new keypair             | کلید: بررسی/ساخت جفت‌کلید")
                printLine("7) Short device hash                                  | هش کوتاه دستگاه")
                printLine("0) Exit                                               | خروج")
                printLine("(If Persian text shows as boxes, use these English labels —")
                printLine(" اگر فارسی مربع نشان داده شد، از همین برچسب‌های انگلیسی استفاده کنید)")
                // گزینه ۰ (خروج) هم مجاز است — تفاوت با chooseOption عادی
                var n int
                for {
                        s := ask("Select option / گزینه را انتخاب کنید", "1")
                        v, err := strconv.Atoi(s)
                        if err == nil && v >= 0 && v <= 7 {
                                n = v
                                break
                        }
                        printf("  ✗ Invalid — enter 0..7 / شماره درست را وارد کنید (۰ تا ۷).\n")
                }
                if n == 0 {
                        pause()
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
                        pause()
                        return
                }
        }
}

// ─────────── ۱) مولد کد v1 ───────────

func generateV1Menu() {
        printLine("\n┌── Generate activation code v1 / مولد کد فعال‌سازی (متصل به دستگاه) ──")
        printLine("Copy the full device fingerprint from the customer app activation page.")
        printLine("(شناسه دستگاه را از صفحه فعال‌سازی برنامه مشتری بگیرید — اثر انگشت کامل)")
        deviceID := ask("Device ID (شناسه کامل دستگاه)", "")
        if deviceID == "" {
                printf("✗ Device ID is empty / شناسه دستگاه خالی است.\n")
                return
        }
        j := askShamsiDate("Expiry date (شمسی، مثل ۱۴۰۶/۰۹/۰۴ — تاریخ پایان اعتبار)")
        maxRe := askInt("Max reinstalls (سقف نصب مجدد — ۰ = پیش‌فرض یعنی ۳ بار)", 0)
        g := toGregorian(j)
        code, err := generateActivationCode(g.y, g.m, g.d, deviceID, maxRe)
        if err != nil {
                printf("✗ Error / خطا: %v\n", err)
                return
        }
        printf("\n┌──────────────────────────────────────\n")
        printf("│ Activation code / کد فعال‌سازی: %s\n", code)
        printf("│ Device hash / هش کوتاه دستگاه: %s\n", shortDeviceID(deviceID))
        printf("│ Valid until (Shamsi) / اعتبار تا: %s — پایان روز\n", toPersianDigits(formatJalali(j)))
        printf("│ Max reinstalls / سقف نصب مجدد: %s\n", toPersianDigits(strconv.Itoa(maxRe)))
        printf("└──────────────────────────────────────\n")
        // اعتبارسنجی برگشتی خودکار — گارد داخلی
        today := todayLocalDate()
        chk, _, _, _ := verifyActivationCode(code, deviceID, today, nil)
        if chk != ActOK {
                printf("⚠ WARNING: generated code failed re-verification (%d) — call support / کد تولیدشده در راستی‌آزمایی رد شد — با پشتیبانی تماس بگیرید.\n", chk)
                return
        }
        printf("✓ Re-verified OK / راستی‌آزمایی برگشتی: کد معتبر است.\n")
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
                printf("Key file found / فایل کلید پیدا شد: %s\n", p)
        } else {
                p = ask("Key file path (مسیر فایل کلید — jsh_license_seed.json)", "")
                if p == "" {
                        return nil, fmt.Errorf("key file not specified / فایل کلید مشخص نشد")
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
        printLine("\n┌── Generate license token v2 (Ed25519 signed) / مولد توکن لایسنس نسخه ۲ ──")
        sf, err := loadSeedInteractive()
        if err != nil {
                printf("✗ %v\n", err)
                return
        }
        customer := ask("Customer ID (نام/شناسه مشتری)", "")
        if customer == "" {
                printf("✗ Customer is empty / مشتری خالی است.\n")
                return
        }
        fp := ask("Device fingerprint (خالی = ANY-DEVICE — لایسنس سیار فقط اندروید)", "")
        if fp == "" {
                fp = "ANY-DEVICE"
        }
        j := askShamsiDate("Expiry date (تاریخ پایان اعتبار — شمسی مثل ۱۴۰۶/۰۹/۰۴)")
        ed := chooseOption("Product edition / نسخه محصول", []string{
                "trial — آزمایشی",
                "basic — پایه",
                "professional — حرفه‌ای",
                "advanced — پیشرفته",
                "enterprise — سازمانی",
        }, 3)
        editions := []string{"trial", "basic", "professional", "advanced", "enterprise"}
        edition := editions[ed-1]
        pl := chooseOption("Platform / پلتفرم", []string{"both — هر دو (ویندوز + اندروید)", "windows only — فقط ویندوز", "android only — فقط اندروید"}, 1)
        platforms := []string{"both", "windows", "android"}
        platform := platforms[pl-1]
        maxDev := askInt("Max devices / سقف دستگاه‌ها", 1)
        if maxDev < 1 {
                maxDev = 1
        }
        if maxDev > 50 {
                maxDev = 50
        }

        seed, err := sf.seedBytes()
        if err != nil {
                printf("✗ Bad key file / فایل کلید خراب است: %v\n", err)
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
                printf("✗ Signing error / خطا در امضا: %v\n", err)
                return
        }
        // راستی‌آزمایی برگشتی — گارد داخلی
        vr := verifyLicenseV2Token(token, payload.DeviceFingerprint, publicKeyOfSeed(seed))
        if vr.Err != "" {
                printf("⚠ WARNING: generated token rejected / توکن تولیدشده رد شد: %v\n", vr.Err)
                return
        }
        printf("\n┌──────────────────────────────────────\n")
        printf("│ License ID / شناسه لایسنس: %s\n", payload.LicenseID)
        printf("│ Customer / مشتری: %s\n", payload.CustomerID)
        printf("│ Edition/Platform/MaxDevices: %s | %s | %s\n", payload.Edition, payload.Platform, toPersianDigits(strconv.Itoa(maxDev)))
        printf("│ Device / دستگاه: %s\n", payload.DeviceFingerprint)
        printf("│ Valid until (Shamsi) / اعتبار تا: %s — پایان روز\n", toPersianDigits(formatJalali(j)))
        printf("│\n│ Token for customer (one line) / توکن برای مشتری (یک خط):\n")
        printLine(token)
        printf("└──────────────────────────────────────\n")
        appendArchiveV2(payload, token)
        pause()
}

// ─────────── ۳) فعالساز ───────────

func activatorMenu() {
        printLine("\n┌── Activator — apply license to customer DB / فعالساز — اعمال لایسنس روی بانک مشتری ──")
        printLine("Run this on the customer PC (next to the app exe, or anywhere).")
        printLine("(این ابزار را روی دستگاه مشتری اجرا کنید — کنار exe برنامه یا هر جا)")
        dbPath := pickDBPath()
        if dbPath == "" {
                printf("✗ App DB not found — enter full path of jsh_dashboard.db / بانک برنامه پیدا نشد — مسیر کامل را وارد کنید.\n")
                p := ask("DB path (مسیر بانک)", "")
                if p == "" {
                        return
                }
                if st, err := os.Stat(p); err != nil || st.IsDir() {
                        printf("✗ File not found at this path / فایل در این مسیر نیست.\n")
                        return
                }
                dbPath = p
        }
        printf("DB / بانک: %s\n", dbPath)
        st, err := statusOfDB(dbPath)
        if err != nil {
                printf("✗ %v\n", err)
                return
        }
        printLine("Current status / وضعیت فعلی:")
        printLine("  " + strings.ReplaceAll(st, "\n", "\n  "))

        printLine("\nHow do you provide the license text? / متن لایسنس را چگونه می‌دهید؟")
        n := chooseOption("", []string{
                "Paste text (JSH- code or JSHLIC2 token) / چسباندن متن",
                "Read from a text file / خواندن از فایل متنی",
        }, 1)
        var input string
        if n == 1 {
                printf("License code/token (کد/توکن): ")
                line, _ := stdin.ReadString('\n')
                input = strings.TrimSpace(toEnglishDigitsStr(line))
        } else {
                p := ask("License file path (مسیر فایل لایسنس)", "")
                if p == "" {
                        return
                }
                b, err := os.ReadFile(p)
                if err != nil {
                        printf("✗ Cannot read file / خواندن فایل ناموفق: %v\n", err)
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
                printf("✗ License text is empty / متن لایسنس خالی است.\n")
                return
        }
        res, err := applyLicenseToDB(dbPath, input)
        if err != nil {
                printf("✗ Not applied / اعمال نشد: %v\n", err)
                pause()
                return
        }
        printf("\n✓ License applied successfully! / لایسنس با موفقیت اعمال شد!\n")
        printf("  Kind / نوع: %s\n", map[string]string{"v1": "activation code (کد فعال‌سازی)", "v2": "token v2 (توکن نسخه ۲)"}[res.Kind])
        printf("  %s\n", res.Detail)
        printf("  Expiry / انقضا: %s\n", res.Expiry)
        printf("  DB backup / بک‌آپ بانک: %s\n", res.Backup)
        printLine("Restart the customer app / برنامه مشتری را ببندید و دوباره باز کنید — فعال‌سازی اثر می‌کند.")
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
        printLine("Multiple DBs found / چند بانک پیدا شد:")
        for i, f := range found {
                printf("  %s) %s\n", toPersianDigits(strconv.Itoa(i+1)), f)
        }
        n := askInt("Which one? / کدام؟", 1)
        if n < 1 || n > len(found) {
                return ""
        }
        return found[n-1]
}

// ─────────── ۴) وضعیت بانک ───────────

func statusMenu() {
        printLine("\n┌── DB license status / وضعیت لایسنس بانک ──")
        dbPath := pickDBPath()
        if dbPath == "" {
                printLine("✗ App DB not found — put this tool next to the app exe, or enter the path. / بانک پیدا نشد — ابزار را کنار exe بگذارید یا مسیر را دستی بدهید.")
                pause()
                return
        }
        printf("DB / بانک: %s\n", dbPath)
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
        n := chooseOption("Key management v2 / مدیریت کلید نسخه ۲", []string{
                "Check existing key file / بررسی فایل کلید موجود",
                "Generate NEW keypair (only if old key is lost!) / ساخت جفت‌کلید جدید (فقط وقتی کلید قبلی گم شده)",
        }, 1)
        if n == 1 {
                sf, err := loadSeedInteractive()
                if err != nil {
                        printf("%v\n", err)
                        pause()
                        return
                }
                derived := publicKeyOfSeed(mustHex(sf.SeedHex))
                printf("seed file:  %s\n", sf.SeedHex)
                printf("public key / کلید عمومی: %s\n", derived)
                if derived == JshLicensePublicKeyV2Hex {
                        printLine("✓ Matches the app embedded public key — ready to issue. / هم‌خوان با کلید عمومی برنامه — آماده صدور.")
                } else {
                        printLine("✗ MISMATCH — tokens will be rejected by the current app. / هم‌خوان نیست — توکن‌ها در برنامه فعلی رد می‌شوند.")
                }
                pause()
                return
        }
        // ساخت جفت‌کلید جدید
        printLine("⚠ IMPORTANT: a new key only works with a new app build (new embedded public key). / هشدار مهم: کلید جدید فقط با نسخه جدید برنامه کار می‌کند.")
        confirm := ask("Are you sure? (yes / بله)", "no")
        if confirm != "بله" && confirm != "yes" && confirm != "y" {
                return
        }
        out := newKeyPair()
        p := ask("Save key file to (مسیر ذخیره فایل کلید)", "jsh_license_seed.json")
        if st, err := os.Stat(p); err == nil && !st.IsDir() {
                ow := ask("File exists — overwrite? (yes / بله)", "no")
                if ow != "بله" && ow != "yes" {
                        return
                }
        }
        b, _ := json.MarshalIndent(out, "", "  ")
        if err := writeFileAtomic(p, b, 0o600); err != nil {
                printf("✗ Cannot write / نوشتن ناموفق: %v\n", err)
                return
        }
        printf("✓ Key file saved / فایل کلید ذخیره شد: %s\n", p)
        printf("  New public key / کلید عمومی جدید: %s\n", out.PublicHex)
        printLine("Replace kJshLicensePublicKeyV2Hex in the app core and re-release the app. / این کلید عمومی باید در هسته برنامه جایگزین شود و برنامه دوباره منتشر گردد.")
        printLine("ARCHIVE THIS FILE SAFELY — if lost, v2 licensing becomes impossible! / فایل کلید را در جای امن بایگانی کنید — اگر گم شود صدور لایسنس نسخه ۲ غیرممکن می‌شود!")
        pause()
}

// ─────────── ۷) هش کوتاه دستگاه ───────────

func hashMenu() {
        printLine("\n┌── Short device hash / محاسبه هش کوتاه دستگاه ──")
        deviceID := ask("Device ID (شناسه کامل دستگاه)", "")
        if deviceID == "" {
                return
        }
        printf("Short hash / هش کوتاه: %s\n", shortDeviceID(deviceID))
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
