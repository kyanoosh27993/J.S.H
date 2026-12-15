// J.S.H Keystore Tool — مولد کلید امضای اندروید + فعالساز امضای محلی (REL-001)
// جایگزین مستقل generate_keystore.ps1 — بدون نیاز به PowerShell
// هر رمزی فقط روی همین دستگاه ساخته می‌شود؛ هیچ داده‌ای به هیچ‌جا ارسال نمی‌شود.
//
// v1.1.0 — رفع دو ایراد کاربر:
//
//	۱) یافتن keytool: پوشش گستردهٔ مسیرها + ورودی دستی Drag&Drop + ذخیرهٔ مسیر در پیکربندی
//	۲) نمایش فارسی: بازچینی بصری RTL برای کنسول کلاسیک ویندوز + فونت Tahoma + راهنما در Notepad
package main

import (
	"bufio"
	"crypto/rand"
	"encoding/base64"
	"errors"
	"flag"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"
)

const toolVersion = "1.1.0"

// هویت فروشگاه — همان امضای اسکریپت مرجع (generate_keystore.ps1)
const dName = "CN=JSH Service Dashboard, OU=AvrinSegal, O=AvrinSegalBiHamta, L=Rafsanjan, ST=Kerman, C=IR"

const defaultAlias = "jsh_release"
const defaultValidity = 10000

// پنج Secret لازم برای CI امضا (build.yml)
var secretNames = []string{
	"ANDROID_KEYSTORE_BASE64",
	"ANDROID_KEYSTORE_PASSWORD",
	"ANDROID_KEY_ALIAS",
	"ANDROID_KEY_PASSWORD",
	"ANDROID_SIGNING_CERT_SHA256",
}

var stdin = bufio.NewReader(os.Stdin)

// ─────────── ورودی/خروجی کنسول (با بازچینی بصری فارسی) ───────────

// printf — خروجی قالب‌دار؛ در کنسول بدون RTL متن فارسی «بصری» بازچینی می‌شود
func printf(format string, a ...interface{}) {
	fmt.Print(visualLine(fmt.Sprintf(format, a...)))
}

// line — یک خط ساده
func line(s string) {
	fmt.Println(visualLine(s))
}

func ask(prompt, def string) string {
	if def != "" {
		printf("%s [%s]: ", prompt, def)
	} else {
		printf("%s: ", prompt)
	}
	l, _ := stdin.ReadString('\n')
	l = strings.TrimSpace(l)
	if l == "" && def != "" {
		return def
	}
	return l
}

func askYesNo(prompt, def string) bool {
	a := strings.ToLower(ask(prompt, def))
	if a == "" {
		a = def
	}
	return a == "y" || a == "yes" || a == "ب" || a == "بله"
}

func pressEnter() {
	printf("\n(برای بستن Enter بزنید...) ")
	_, _ = stdin.ReadString('\n')
}

func timeNowLocal() time.Time { return time.Now() }

// ─────────── رمز قوی ───────────

const (
	pwUpper   = "ABCDEFGHJKLMNPQRSTUVWXYZ"
	pwLower   = "abcdefghijkmnpqrstuvwxyz"
	pwDigits  = "23456789"
	pwSpecial = "!@#%^*_-+=?"
)

// randIntn — عدد تصادفی امن بدون سوگیری
func randIntn(n int) (int, error) {
	if n <= 0 {
		return 0, errors.New("randIntn: n<=0")
	}
	max := 256 - (256 % n)
	for {
		var b [1]byte
		if _, err := rand.Read(b[:]); err != nil {
			return 0, err
		}
		if int(b[0]) < max {
			return int(b[0]) % n, nil
		}
	}
}

// genPassword — رمز ۳۰ نویسه‌ای با تضمین هر چهار کلاس نویسه (همان طرح ps1 مرجع)
func genPassword() (string, error) {
	classes := []string{pwUpper, pwLower, pwDigits, pwSpecial}
	all := pwUpper + pwLower + pwDigits + pwSpecial
	body := make([]byte, 0, 24)
	for _, c := range classes {
		i, err := randIntn(len(c))
		if err != nil {
			return "", err
		}
		body = append(body, c[i])
	}
	for len(body) < 24 {
		i, err := randIntn(len(all))
		if err != nil {
			return "", err
		}
		body = append(body, all[i])
	}
	for i := len(body) - 1; i > 0; i-- {
		j, err := randIntn(i + 1)
		if err != nil {
			return "", err
		}
		body[i], body[j] = body[j], body[i]
	}
	return "Jk7" + string(body) + "!9x", nil
}

// ─────────── یافتن keytool ───────────

// locateKeytool — ترتیب: پرچم --keytool ← پیکربندی ذخیره‌شده ← جستجوی خودکار ← ورودی دستی
func locateKeytool(interactive bool) (string, error) {
	// ۱) پرچم صریح --keytool
	if p := strings.TrimSpace(_flagKeytool); p != "" {
		if c, err := pickKeytool(p); err == nil {
			saveKeytoolConfig(c)
			return c, nil
		}
		if !interactive {
			return "", fmt.Errorf("--keytool %q is not a working keytool (مسیر معتبر نیست)", p)
		}
		printf("[!] مسیر داده‌شده با --keytool قابل اجرا نیست: %s\n", p)
	}

	// ۲) پیکربندی ذخیره‌شده از اجرای قبلی
	if strings.TrimSpace(_flagKeytool) == "" {
		if p := loadKeytoolConfig(); p != "" {
			if fileExists(p) && verifyKeytool(p) == nil {
				return p, nil
			}
			line("[!] مسیر ذخیره‌شدهٔ keytool دیگر معتبر نیست — جستجوی دوباره...")
		}
	}

	// ۳) جستجوی خودکار در مسیرهای شناخته‌شده
	for _, c := range keytoolCandidates() {
		if verifyKeytool(c) == nil {
			saveKeytoolConfig(c)
			return c, nil
		}
	}

	// ۴) ورودی دستی — با راهنمای دوزبانه
	if !interactive {
		return "", errors.New("keytool not found automatically — run interactively or use --keytool (keytool پیدا نشد)")
	}

	line("")
	line("[!] keytool به‌طور خودکار پیدا نشد — این برنامه همراه Java JDK یا Android Studio نصب می‌شود.")
	line("    مسیرهای معمول (یکی را کپی کنید):")
	line("")
	line("      C:\\Program Files\\Android\\Android Studio\\jbr\\bin\\keytool.exe")
	line("      C:\\Program Files\\Java\\jdk-17\\bin\\keytool.exe")
	line("      C:\\Program Files\\Eclipse Adoptium\\jdk-17...\\bin\\keytool.exe")
	line("      C:\\Users\\<YOUR-USER>\\.jdks\\jdk-17...\\bin\\keytool.exe")
	line("")
	line("[EN] keytool ships with Java JDK or Android Studio. Paste one path above,")
	line("     or simply DRAG & DROP keytool.exe into this window and press Enter.")
	line("     You can also drop the parent folder (bin, jbr, or Android Studio).")
	line("     برای خروج بنویسید: exit")
	line("")

	for tries := 0; tries < 10; tries++ {
		p := ask("مسیر keytool.exe (یا Drag & Drop فایل/پوشه)", "")
		if strings.ToLower(strings.TrimSpace(p)) == "exit" {
			return "", errors.New("keytool پیدا نشد — لغو شد؛ برای نصب JDK: https://adoptium.net/temurin/releases?version=17")
		}
		if c, err := pickKeytool(p); err == nil {
			saveKeytoolConfig(c)
			line("ذخیره شد — اجراهای بعدی همین مسیر به‌کار می‌رود.")
			return c, nil
		}
		printf("  [!] این مسیر قابل اجرا نیست — دوباره وارد کنید. / [EN] That path does not work — try again.\n")
	}
	return "", errors.New("keytool پیدا نشد — لغو شد؛ برای نصب JDK: https://adoptium.net/temurin/releases?version=17")
}

// ─────────── اجرای keytool و پارس اثر انگشت ───────────

func runCapture(name string, args ...string) (string, int, error) {
	cmd := exec.Command(name, args...)
	out, err := cmd.CombinedOutput()
	code := 0
	if err != nil {
		var ee *exec.ExitError
		if errors.As(err, &ee) {
			code = ee.ExitCode()
		} else {
			return string(out), -1, err
		}
	}
	return string(out), code, nil
}

// genKeyArgs — آرگومان‌های تولید کلید (PKCS12 / RSA 2048)
func genKeyArgs(storePath, alias, password string, validity int) []string {
	return []string{
		"-genkeypair", "-v",
		"-keystore", storePath,
		"-alias", alias,
		"-keyalg", "RSA",
		"-keysize", "2048",
		"-validity", strconv.Itoa(validity),
		"-storetype", "PKCS12",
		"-storepass", password,
		"-keypass", password,
		"-dname", dName,
	}
}

var reSHA256 = regexp.MustCompile(`(?m)^\s*SHA256:\s*([0-9A-Fa-f]{2}(?::[0-9A-Fa-f]{2})+)\s*$`)

// parseCertSHA256 — استخراج اثر انگشت SHA-256 از خروجی keytool -list -v
// خروجی: hex کوچک بدون دونقطه (همان قالب Secret ANDROID_SIGNING_CERT_SHA256)
func parseCertSHA256(output string) string {
	m := reSHA256.FindStringSubmatch(output)
	if m == nil {
		return ""
	}
	return strings.ToLower(strings.ReplaceAll(m[1], ":", ""))
}

func rawSHA256Line(output string) string {
	m := reSHA256.FindStringSubmatch(output)
	if m == nil {
		return ""
	}
	return "SHA256: " + m[1]
}

// ─────────── متن خروجی‌ها (قابل تست) ───────────

func utf8BOM(s string) []byte {
	return []byte("\xef\xbb\xbf" + s)
}

func jalaliTodayStr() string {
	return formatJalali(toJalali(todayLocalDate()))
}

// toSlash — مسیر سازگار با Gradle (روی ویندوز هم اسلش رو به جلو)
func toSlash(p string) string { return filepath.ToSlash(p) }

// keystorePropertiesText — الگوی امضای محلی برای android/keystore.properties
func keystorePropertiesText(storeFile, storePassword, keyAlias, keyPassword string) string {
	return strings.Join([]string{
		"# الگوی امضای محلی — این فایل را با نام keystore.properties در پوشهٔ android/ پروژه کپی کنید",
		"# (فایل کلید هم باید در همان مسیر storeFile موجود باشد — CI نسخهٔ خودش را می‌سازد)",
		"storeFile=" + storeFile,
		"storePassword=" + storePassword,
		"keyAlias=" + keyAlias,
		"keyPassword=" + keyPassword,
		"",
	}, "\n")
}

// infoSheetText — برگهٔ محرمانهٔ کامل با ۵ مقدار GitHub Secrets
func infoSheetText(storePath, alias, password string, validity int, fpRaw, fpNorm, dateLine string) string {
	sep := "============================================"
	var b strings.Builder
	b.WriteString(sep + "\n")
	b.WriteString(" JSH — برگهٔ اطلاعات کلید امضا (محرمانه!)\n")
	b.WriteString(" تاریخ: " + dateLine + "\n")
	b.WriteString(sep + "\n")
	b.WriteString("مسیر کلید:        " + storePath + "\n")
	b.WriteString("Alias:            " + alias + "\n")
	b.WriteString("Store Password:   " + password + "\n")
	b.WriteString("Key Password:     " + password + " (همان)\n")
	b.WriteString("اعتبار:           " + strconv.Itoa(validity) + " روز (~۲۷ سال)\n")
	if fpRaw != "" {
		b.WriteString("SHA-256 (خام):    " + fpRaw + "\n")
	}
	b.WriteString("SHA-256 (Secret): " + fpNorm + "\n")
	b.WriteString("\n--------------------------------------------\n")
	b.WriteString("۵ مقدار برای GitHub Secrets:\n")
	b.WriteString("(مخزن → Settings → Secrets and variables → Actions → New repository secret)\n\n")
	b.WriteString("ANDROID_KEYSTORE_BASE64       = کل متن فایل jsh-keystore-base64.txt\n")
	b.WriteString("ANDROID_KEYSTORE_PASSWORD     = " + password + "\n")
	b.WriteString("ANDROID_KEY_ALIAS             = " + alias + "\n")
	b.WriteString("ANDROID_KEY_PASSWORD          = " + password + "\n")
	b.WriteString("ANDROID_SIGNING_CERT_SHA256   = " + fpNorm + "\n")
	b.WriteString("\n--------------------------------------------\n")
	b.WriteString("قوانین طلایی نگهداری:\n")
	b.WriteString("۱) هرگز این کلید/برگه را در ایمیل، تلگرام یا مخزن گیت نگذارید.\n")
	b.WriteString("۲) همین امروز دو نسخهٔ پشتیبان آفلاین بسازید (فلش + هارد خارجی) و رمز را در مدیریت رمزها ذخیره کنید.\n")
	b.WriteString("۳) از دست دادن کلید یا رمز = انتشار به‌روزرسانی روی نصب‌های فعلی دیگر ممکن نیست!\n")
	b.WriteString("۴) کلید را روی حافظهٔ محلی نگه دارید؛ همگام‌سازی ابری توصیه نمی‌شود.\n")
	return b.String()
}

// secretsGuideText — راهنمای گام‌به‌گام ثبت Secretها و فعال‌سازی امضا
func secretsGuideText(alias, password, fpNorm string) string {
	var b strings.Builder
	b.WriteString("راهنمای گام‌به‌گام — ثبت ۵ Secret امضا در GitHub و فعال‌سازی انتشار\n")
	b.WriteString("================================================================\n\n")
	b.WriteString("گام ۱ — ورود به GitHub\n")
	b.WriteString("مرورگر → https://github.com/kyanoosh27993/J.S.H/settings/secrets/actions\n")
	b.WriteString("(با حساب مالک مخزن وارد شده باشید)\n\n")
	b.WriteString("گام ۲ — ثبت ۵ Secret\n")
	b.WriteString("برای هر ردیف: دکمهٔ «New repository secret» → نام در Name، مقدار در Value → Add secret.\n\n")
	b.WriteString("۱) ANDROID_KEYSTORE_BASE64\n")
	b.WriteString("   فایل jsh-keystore-base64.txt را با Notepad باز کنید → Ctrl+A → Ctrl+C → کامل در Value بچسبانید.\n")
	b.WriteString("   (طولانی بودن متن طبیعی است — همین را کامل بچسبانید)\n\n")
	b.WriteString("۲) ANDROID_KEYSTORE_PASSWORD\n   مقدار: " + password + "\n\n")
	b.WriteString("۳) ANDROID_KEY_ALIAS\n   مقدار: " + alias + "\n\n")
	b.WriteString("۴) ANDROID_KEY_PASSWORD\n   مقدار: " + password + " (همان رمز)\n\n")
	b.WriteString("۵) ANDROID_SIGNING_CERT_SHA256\n   مقدار: " + fpNorm + "\n")
	b.WriteString("   (همین مقدار کوتاه ۶۴ نویسه‌ای در برگهٔ محرمانه هم هست)\n\n")
	b.WriteString("گام ۳ — فعال‌سازی انتشار\n")
	b.WriteString("بعد از ثبت هر ۵ مقدار، به ایجنت سازنده بگویید «تگ v4.2.1 بزن» تا اولین APK با\n")
	b.WriteString("امضای Production منتشر شود؛ CI خودش اثر انگشت APK را با Secret پنجم تطبیق می‌دهد\n")
	b.WriteString("و پیام «Production signing verified» می‌دهد.\n\n")
	b.WriteString("گام ۴ — امضای محلی (اختیاری — برای بیلد روی کامپیوتر خودتان)\n")
	b.WriteString("۱) فایل android-keystore.properties کنار همین راهنما را به پوشهٔ android/ پروژه کپی کنید\n")
	b.WriteString("   و نامش را keystore.properties بگذارید.\n")
	b.WriteString("۲) مسیر storeFile در همان فایل مطلق است؛ اگر فایل کلید را کنارش کپی می‌کنید،\n")
	b.WriteString("   مقدار storeFile را فقط نام فایل بگذارید (مثال: storeFile=jsh-release.keystore).\n")
	b.WriteString("۳) بعد از آن flutter build apk --release روی سیستم شما هم امضای Production دارد.\n\n")
	b.WriteString("قوانین طلایی:\n")
	b.WriteString("- کلید و برگهٔ محرمانه هرگز وارد ایمیل/تلگرام/مخزن نشوند.\n")
	b.WriteString("- دو نسخهٔ پشتیبان آفلاین همین امروز؛ رمز در مدیریت رمزها (Bitwarden/KeePass).\n")
	b.WriteString("- از دست دادن کلید = امکان انتشار به‌روزرسانی روی نصب‌های فعلی نیست.\n")
	return b.String()
}

// keytoolHelpText — راهنمای یافتن keytool برای فایل‌خروجی/Notepad
func keytoolHelpText() string {
	var b strings.Builder
	b.WriteString("راهنمای یافتن keytool.exe\n")
	b.WriteString("=========================\n\n")
	b.WriteString("keytool جزئی از Java JDK است و همراه این‌ها نصب می‌شود:\n\n")
	b.WriteString("۱) Android Studio (رایج‌ترین حالت):\n")
	b.WriteString("   C:\\Program Files\\Android\\Android Studio\\jbr\\bin\\keytool.exe\n\n")
	b.WriteString("۲) JDK مستقل (Oracle / OpenJDK / Adoptium / Corretto / Zulu):\n")
	b.WriteString("   C:\\Program Files\\Java\\jdk-17\\bin\\keytool.exe\n")
	b.WriteString("   C:\\Program Files\\Eclipse Adoptium\\jdk-17.x.x-hotspot\\bin\\keytool.exe\n\n")
	b.WriteString("۳) JDKهایی که IntelliJ یا Android Studio خودشان دانلود کرده‌اند:\n")
	b.WriteString("   C:\\Users\\<نام‌کاربری>\\.jdks\\jdk-17.x.x\\bin\\keytool.exe\n\n")
	b.WriteString("۴) اگر در PATH باشد — در cmd این دستور مسیر را نشان می‌دهد:\n")
	b.WriteString("   where keytool\n\n")
	b.WriteString("اگر هیچ‌کدام وجود نداشت: JDK 17 را از این‌جا نصب کنید (رایگان):\n")
	b.WriteString("   https://adoptium.net/temurin/releases?version=17\n")
	b.WriteString("یا Android Studio را نصب کنید:\n")
	b.WriteString("   https://developer.android.com/studio\n\n")
	b.WriteString("سپس در ابزار، مسیر را دستی وارد کنید — می‌توانید فایل keytool.exe را با ماوس\n")
	b.WriteString("کشیده و داخل پنجرهٔ برنامه رها کنید (Drag & Drop). حتی رها کردن پوشهٔ\n")
	b.WriteString("«bin»، پوشهٔ «jbr» یا پوشهٔ خود Android Studio هم کار می‌کند.\n")
	b.WriteString("مسیر معتبر در فایل JSH-Keystore-Tool.json کنار برنامه ذخیره می‌شود تا\n")
	b.WriteString("دفعات بعد دوباره پرسیده نشود.\n")
	return b.String()
}

// ─────────── پوشهٔ پیش‌فرض خروجی ───────────

func defaultOutDir() string {
	home, err := os.UserHomeDir()
	if err != nil || home == "" {
		return "JSH-keystore"
	}
	docs := filepath.Join(home, "Documents")
	if st, err := os.Stat(docs); err == nil && st.IsDir() {
		return filepath.Join(docs, "JSH-keystore")
	}
	return filepath.Join(home, "JSH-keystore")
}

// ─────────── خودآزمایی ───────────

func runSelfTest() int {
	fails, total := 0, 0
	check := func(name string, ok bool) {
		total++
		if ok {
			printf("[PASS] %s\n", name)
		} else {
			fails++
			printf("[FAIL] %s\n", name)
		}
	}

	// رمز — قالب/کلاس‌ها/تنوع
	set := map[string]bool{}
	okAll := true
	for i := 0; i < 300 && okAll; i++ {
		p, err := genPassword()
		if err != nil || len(p) != 30 || !strings.HasPrefix(p, "Jk7") || !strings.HasSuffix(p, "!9x") {
			okAll = false
			break
		}
		body := p[3:27]
		if !strings.ContainsAny(body, pwUpper) || !strings.ContainsAny(body, pwLower) ||
			!strings.ContainsAny(body, pwDigits) || !strings.ContainsAny(body, pwSpecial) {
			okAll = false
			break
		}
		for _, r := range body {
			if !strings.ContainsRune(pwUpper+pwLower+pwDigits+pwSpecial, r) {
				okAll = false
			}
		}
		set[p] = true
	}
	check("genPassword: قالب ۳۰ نویسه + چهار کلاس + تنوع", okAll && len(set) >= 280)

	// پارس اثر انگشت — نمونهٔ واقعی keytool (SHA1 قبل از SHA256 + کلمات SHA256withRSA)
	sample := "Alias name: jsh_release\n" +
		"Signature algorithm name: SHA256withRSA\n" +
		"Subject Public Key Algorithm: 2048-bit RSA key\n" +
		"Certificate fingerprints:\n" +
		"         SHA1: 12:34:56:78:9A:BC:DE:F0:11:22:33:44:55:66:77:88:99:AA:BB:CC\n" +
		"         SHA256: 8C:B2:D6:92:F3:1C:0A:02:94:B4:8C:BA:EB:2D:3B:E3:67:2F:2E:AE:A0:9B:0C:FB:4B:C5:8F:70:A9:B8:39:0B\n"
	check("parseCertSHA256: نمونهٔ کامل keytool",
		parseCertSHA256(sample) == "8cb2d692f31c0a0294b48cbaeb2d3be3672f2eaea09b0cfb4bc58f70a9b8390b")
	check("parseCertSHA256: بدون الگو = خالی", parseCertSHA256("no fingerprint here\nSHA1: AA:BB\n") == "")
	check("rawSHA256Line: حفظ قالب خام",
		strings.HasPrefix(rawSHA256Line(sample), "SHA256: 8C:B2:"))

	// base64 رفت‌وبرگشت
	raw := []byte{0, 1, 2, 250, 251, 252, 253, 254, 255}
	enc := base64.StdEncoding.EncodeToString(raw)
	dec, err := base64.StdEncoding.DecodeString(enc)
	check("base64 رفت‌وبرگشت", err == nil && string(dec) == string(raw))

	// BOM
	check("utf8BOM شروع درست", strings.HasPrefix(string(utf8BOM("سلام")), "\xef\xbb\xbf"))

	// آرگومان‌های keytool
	args := genKeyArgs("C:\\x\\jsh-release.keystore", "jsh_release", "pw", 10000)
	argsJoined := strings.Join(args, " ")
	check("genKeyArgs: PKCS12/RSA2048/validity/dname",
		strings.Contains(argsJoined, "-storetype PKCS12") &&
			strings.Contains(argsJoined, "-keyalg RSA -keysize 2048") &&
			strings.Contains(argsJoined, "-validity 10000") &&
			strings.Contains(argsJoined, "-dname "+dName))

	// keystore.properties
	props := keystorePropertiesText("C:/k/x.keystore", "pw", "alias", "pw")
	check("keystorePropertiesText: کلیدها",
		strings.Contains(props, "storeFile=C:/k/x.keystore") &&
			strings.Contains(props, "storePassword=pw") &&
			strings.Contains(props, "keyAlias=alias") &&
			strings.Contains(props, "keyPassword=pw"))

	// برگه و راهنما — هر ۵ نام Secret
	sheet := infoSheetText("C:\\k\\jsh-release.keystore", "jsh_release", "pw", 10000,
		"SHA256: AA:BB", "aabb", "1405/09/24")
	guide := secretsGuideText("jsh_release", "pw", "aabb")
	allNames := true
	for _, n := range secretNames {
		if !strings.Contains(sheet, n) || !strings.Contains(guide, n) {
			allNames = false
		}
	}
	check("برگه/راهنما: هر ۵ Secret + اثر انگشت",
		allNames && strings.Contains(sheet, "ANDROID_SIGNING_CERT_SHA256   = aabb"))

	// راهنمای keytool
	check("keytoolHelpText: مسیرهای معمول + Drag&Drop",
		strings.Contains(keytoolHelpText(), "Android Studio") &&
			strings.Contains(keytoolHelpText(), "Drag & Drop") &&
			strings.Contains(keytoolHelpText(), "JSH-Keystore-Tool.json"))

	// شمسی — نقطهٔ لنگر (تحویل نوروز) + رفت‌وبرگشت
	jNowruz := toJalali(epochDate{y: 2026, m: 3, d: 21})
	check("toJalali: نوروز ۱۴۰۵ = 2026-03-21", jNowruz == epochDate{y: 1405, m: 1, d: 1})
	jDec := toJalali(epochDate{y: 2026, m: 12, d: 15})
	check("toJalali: 2026-12-15 = 1405/09/24", jDec == epochDate{y: 1405, m: 9, d: 24})
	okRT := true
	for dd := 0; dd < 730; dd++ {
		g := timeNowLocal().AddDate(0, 0, -dd)
		gd := epochDate{y: g.Year(), m: int(g.Month()), d: g.Day()}
		if toGregorian(toJalali(gd)) != gd {
			okRT = false
			break
		}
	}
	check("شمسی رفت‌وبرگشت ۷۳۰ روز", okRT)

	printf("\nنتیجه خودآزمایی: %d/%d PASS\n", total-fails, total)
	if fails > 0 {
		return 1
	}
	return 0
}

// ─────────── جریان اصلی ───────────

func run(interactive bool) int {
	line("")
	line("================================================")
	printf("  JSH Keystore Tool v%s — مولد کلید امضای اندروید + فعالساز امضا\n", toolVersion)
	line("  جایگزین مستقل generate_keystore.ps1 — همه‌چیز روی همین دستگاه")
	line("================================================")
	line("")
	line("  [i] اگر فارسی به‌هم‌ریخته است: این ابزار را در Windows Terminal باز کنید")
	line("      یا اجرا با:  JSH-Keystore-Tool.exe --bidi=off")
	line("")

	// ۱) keytool
	printf("جستجوی keytool... ")
	kt, err := locateKeytool(interactive)
	if err != nil {
		line("")
		line("[خطا] " + err.Error())
		// راهنمای یافتن keytool در Notepad باز شود — چون کنسول فارسی را درست نشان نمی‌دهد
		if dir := defaultOutDir(); os.MkdirAll(dir, 0o700) == nil {
			if p := filepath.Join(dir, "راهنمای-keytool.txt"); os.WriteFile(p, utf8BOM(keytoolHelpText()), 0o600) == nil {
				_ = openTextFile(p)
				printf("راهنمای یافتن keytool در Notepad باز شد: %s\n", p)
			}
		}
		return 1
	}
	line("یافت شد")
	printf("  keytool: %s\n", kt)

	// ۲) پوشهٔ خروجی
	outDir := defaultOutDir()
	if _flagOutDir != "" {
		outDir = _flagOutDir
	}
	if interactive {
		outDir = ask("پوشهٔ خروجی", outDir)
	}
	outDir = strings.Trim(strings.TrimSpace(outDir), "\"")
	if err := os.MkdirAll(outDir, 0o700); err != nil {
		line("[خطا] ساخت پوشهٔ خروجی ناموفق: " + err.Error())
		return 1
	}

	// ۳) alias / اعتبار / رمز
	alias := _flagAlias
	validity := _flagValidity
	if interactive {
		if a := ask("نام alias", alias); a != "" {
			alias = a
		}
		if v, err := strconv.Atoi(ask("اعتبار (روز)", strconv.Itoa(validity))); err == nil && v > 0 {
			validity = v
		}
	}

	password := _flagPassword
	if password == "" {
		password, err = genPassword()
		if err != nil {
			line("[خطا] تولید رمز ناموفق: " + err.Error())
			return 1
		}
	}

	storePath := filepath.Join(outDir, "jsh-release.keystore")
	if fileExists(storePath) {
		line("")
		line("[!] کلید قبلی وجود دارد: " + storePath)
		line("    اگر ادامه دهید، کلید قدیمی بازنویسی می‌شود و نسخه‌های منتشرشده با آن دیگر قابل ارتقا نیستند!")
		if !interactive {
			line("[خطا] بازنویسی فقط به‌صورت تعاملی مجاز است (بدون فلگ --yes).")
			return 1
		}
		if !askYesNo("بازنویسی شود؟", "N") {
			line("لغو شد — کلید موجود حفظ شد.")
			return 0
		}
		if err := os.Remove(storePath); err != nil {
			line("[خطا] حذف کلید قدیمی ناموفق: " + err.Error())
			return 1
		}
	}

	// ۴) خلاصه و تأیید
	line("")
	line("--------------------------------------------")
	line("پیکربندی تولید کلید:")
	printf("  مقصد:       %s\n", storePath)
	printf("  alias:      %s\n", alias)
	line("  الگوریتم:   RSA 2048 / PKCS12")
	printf("  اعتبار:     %d روز (~۲۷ سال)\n", validity)
	printf("  هویت:       %s\n", dName)
	line("--------------------------------------------")
	if interactive && !askYesNo("تولید کلید شروع شود؟", "Y") {
		line("لغو شد.")
		return 0
	}

	// ۵) تولید
	printf("\nدر حال تولید کلید (RSA 2048 / PKCS12)... ")
	out, code, err := runCapture(kt, genKeyArgs(storePath, alias, password, validity)...)
	if code != 0 {
		line("")
		line("[خطا] keytool شکست خورد (کد " + strconv.Itoa(code) + ") — خروجی:")
		lines := strings.Split(strings.TrimSpace(out), "\n")
		start := 0
		if len(lines) > 20 {
			start = len(lines) - 20
		}
		for _, l := range lines[start:] {
			line("  " + l)
		}
		return 1
	}
	line("انجام شد")

	// ۶) اثر انگشت
	printf("استخراج اثر انگشت SHA-256... ")
	listOut, code, err := runCapture(kt, "-list", "-v", "-keystore", storePath, "-storepass", password, "-alias", alias)
	fpNorm := ""
	fpRaw := ""
	if err == nil && code == 0 {
		fpNorm = parseCertSHA256(listOut)
		fpRaw = rawSHA256Line(listOut)
	}
	if fpNorm == "" {
		line("نامشخص")
		line("[!] اثر انگشت خودکار استخراج نشد — بعداً با این دستور بگیرید:")
		printf("    keytool -list -v -keystore \"%s\" -storepass \"...\" -alias \"%s\"\n", storePath, alias)
	} else {
		line("انجام شد")
	}

	// ۷) خروجی‌ها
	ksBytes, err := os.ReadFile(storePath)
	if err != nil || len(ksBytes) == 0 {
		line("[خطا] خواندن کلید تولیدشده ناموفق: " + err.Error())
		return 1
	}
	b64Path := filepath.Join(outDir, "jsh-keystore-base64.txt")
	if err := os.WriteFile(b64Path, []byte(base64.StdEncoding.EncodeToString(ksBytes)), 0o600); err != nil {
		line("[خطا] نوشتن Base64 ناموفق: " + err.Error())
		return 1
	}
	dateLine := jalaliTodayStr() + " / " + timeNowLocal().Format("2006-01-02 15:04")
	infoPath := filepath.Join(outDir, "اطلاعات-کلید-محرمانه.txt")
	if err := os.WriteFile(infoPath, utf8BOM(infoSheetText(storePath, alias, password, validity, fpRaw, fpNorm, dateLine)), 0o600); err != nil {
		line("[خطا] نوشتن برگهٔ محرمانه ناموفق: " + err.Error())
		return 1
	}
	propsPath := filepath.Join(outDir, "android-keystore.properties")
	// بدون BOM — Properties.load جاوا با BOM خط اول را خراب می‌کند
	if err := os.WriteFile(propsPath, []byte(keystorePropertiesText(toSlash(storePath), password, alias, password)), 0o600); err != nil {
		line("[خطا] نوشتن keystore.properties ناموفق: " + err.Error())
		return 1
	}
	guidePath := filepath.Join(outDir, "راهنمای-گام‌به‌گام-GitHub-Secrets.txt")
	if err := os.WriteFile(guidePath, utf8BOM(secretsGuideText(alias, password, fpNorm)), 0o600); err != nil {
		line("[خطا] نوشتن راهنما ناموفق: " + err.Error())
		return 1
	}
	// راهنمای keytool هم در همان پوشه ذخیره شود (برای دفعهٔ بعد)
	ktHelpPath := filepath.Join(outDir, "راهنمای-keytool.txt")
	_ = os.WriteFile(ktHelpPath, utf8BOM(keytoolHelpText()), 0o600)

	// ۸) خلاصهٔ نهایی
	line("")
	line("================================================")
	line("  کلید ساخته شد — خلاصه")
	line("================================================")
	printf("کلید:              %s\n", storePath)
	printf("برگهٔ محرمانه:     %s\n", infoPath)
	printf("Base64:            %s\n", b64Path)
	printf("امضای محلی:        %s\n", propsPath)
	printf("راهنمای Secrets:   %s\n", guidePath)
	if fpNorm != "" {
		printf("SHA-256 (Secret):  %s\n", fpNorm)
	}
	line("")
	line("۵ Secret لازم (مقادیر در برگهٔ محرمانه و راهنما):")
	for _, n := range secretNames {
		printf("  - %s\n", n)
	}
	line("")
	line("مرحلهٔ بعد: راهنمای-گام‌به‌گام-GitHub-Secrets.txt را باز کنید — پس از ثبت هر ۵ مقدار،")
	line("به ایجنت سازنده بگویید «تگ v4.2.1 بزن» تا اولین ریلیز با امضای Production منتشر شود.")
	line("")
	line("[!] یادآوری: برگهٔ محرمانه است — همین حالا پشتیبان آفلاین بگیرید و رمز را در مدیریت رمز ذخیره کنید.")
	line("")

	if interactive {
		// Notepad فارسی را بی‌نقص نشان می‌دهد — راهنما مستقیم باز شود
		if askYesNo("باز کردن راهنمای Secrets در Notepad؟", "Y") {
			_ = openTextFile(guidePath)
		}
		if askYesNo("پوشهٔ خروجی باز شود؟", "Y") {
			_ = openFolder(outDir)
		}
	}
	return 0
}

func main() {
	setConsoleUTF8()

	var (
		flagOut      = flag.String("out", "", "پوشهٔ خروجی (پیش‌فرض: Documents\\JSH-keystore)")
		flagPassword = flag.String("password", "", "رمز دستی (پیش‌فرض: تولید خودکار ۳۰ نویسه‌ای)")
		flagAlias    = flag.String("alias", defaultAlias, "نام alias")
		flagValidity = flag.Int("validity", defaultValidity, "اعتبار بر حسب روز")
		flagKeytool  = flag.String("keytool", "", "مسیر کامل keytool.exe (وقتی خودکار پیدا نشود)")
		flagBidi     = flag.String("bidi", "auto", "نمایش فارسی در کنسول: auto | on | off")
		flagYes      = flag.Bool("yes", false, "بدون پرسش — همهٔ مقادیر پیش‌فرض (بازنویسی کلید موجود ممنوع)")
		flagSelftest = flag.Bool("selftest", false, "خودآزمایی داخلی بدون keytool")
		flagVersion  = flag.Bool("version", false, "نمایش نسخه")
	)
	flag.Parse()

	setBidiMode(*flagBidi)

	if *flagVersion {
		line("JSH-Keystore-Tool " + toolVersion)
		return
	}
	if *flagSelftest {
		os.Exit(runSelfTest())
	}

	interactive := !*flagYes

	// پوشهٔ خروجی فلگ‌شده در run استفاده می‌شود — اینجا فقط مقادیر را منتقل می‌کنیم
	code := runWithFlags(interactive, *flagOut, *flagAlias, *flagValidity, *flagPassword, *flagKeytool)
	if interactive {
		pressEnter()
	}
	os.Exit(code)
}

// runWithFlags — تنظیم متغیرهای فلگ روی جریان اصلی
func runWithFlags(interactive bool, outDir, alias string, validity int, password, keytool string) int {
	if outDir != "" {
		_flagOutDir = outDir
	}
	if alias != defaultAlias {
		_flagAlias = alias
	}
	if validity != defaultValidity {
		_flagValidity = validity
	}
	_flagPassword = password
	_flagKeytool = keytool
	return run(interactive)
}

// متغیرهای فلگ که run مستقیماً می‌خواند
var (
	_flagOutDir   = ""
	_flagAlias    = defaultAlias
	_flagValidity = defaultValidity
	_flagPassword = ""
	_flagKeytool  = ""
)
