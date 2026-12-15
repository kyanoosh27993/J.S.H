// keytool.go — یافتن keytool (خودکار + دستی)، پوشش گستردهٔ مسیرها و ذخیره در پیکربندی
package main

import (
	"encoding/json"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

// ─────────── پیکربندی ابزار (کنار خود exe) ───────────

type toolConfig struct {
	KeytoolPath string `json:"keytoolPath"`
}

// configFilePathOverride — فقط برای تست‌ها (در تولید خالی است)
var configFilePathOverride = ""

func configFilePath() string {
	if configFilePathOverride != "" {
		return configFilePathOverride
	}
	exe, err := os.Executable()
	if err != nil || exe == "" {
		return "JSH-Keystore-Tool.json"
	}
	return filepath.Join(filepath.Dir(exe), "JSH-Keystore-Tool.json")
}

func loadKeytoolConfig() string {
	b, err := os.ReadFile(configFilePath())
	if err != nil {
		return ""
	}
	var c toolConfig
	if err := json.Unmarshal(b, &c); err != nil {
		return ""
	}
	return strings.TrimSpace(c.KeytoolPath)
}

func saveKeytoolConfig(path string) {
	b, err := json.MarshalIndent(toolConfig{KeytoolPath: path}, "", "  ")
	if err != nil {
		return
	}
	// اگر کنار exe نوشتن ممکن نبود (مثلاً Program Files) — بی‌صدا رد می‌شود
	_ = os.WriteFile(configFilePath(), append(b, '\n'), 0o600)
}

// ─────────── جستجوی خودکار ───────────

func fileExists(p string) bool {
	st, err := os.Stat(p)
	return err == nil && !st.IsDir()
}

func verifyKeytool(path string) error {
	out, err := exec.Command(path, "-help").CombinedOutput()
	if err != nil {
		if errors.Is(err, exec.ErrNotFound) {
			return err
		}
		// برخی JDKها با کد خروج غیرصفر پاسخ می‌دهند؛ اگر usage دارد قبول است
		s := strings.ToLower(string(out))
		if strings.Contains(s, "keytool") || strings.Contains(s, "usage") || strings.Contains(s, "option") {
			return nil
		}
		return err
	}
	return nil
}

// globTools — همهٔ keytool.exeهای منطبق با الگو
func globTools(patterns ...string) []string {
	var out []string
	for _, p := range patterns {
		if p == "" {
			continue
		}
		if g, err := filepath.Glob(p); err == nil {
			out = append(out, g...)
		}
	}
	return out
}

// keytoolCandidates — فهرست گستردهٔ مسیرهای محتمل، به ترتیب احتمال
func keytoolCandidates() []string {
	var c []string

	if jh := os.Getenv("JAVA_HOME"); jh != "" {
		c = append(c, filepath.Join(jh, "bin", "keytool.exe"), filepath.Join(jh, "bin", "keytool"))
	}

	pf := os.Getenv("ProgramFiles")
	pf86 := os.Getenv("ProgramFiles(x86)")
	la := os.Getenv("LOCALAPPDATA")
	home, _ := os.UserHomeDir()
	pd := os.Getenv("ProgramData")

	// Android Studio (JDK همراه خودش — jbr)
	if pf != "" {
		c = append(c, filepath.Join(pf, "Android", "Android Studio", "jbr", "bin", "keytool.exe"))
	}
	if pf86 != "" {
		c = append(c, filepath.Join(pf86, "Android", "Android Studio", "jbr", "bin", "keytool.exe"))
	}
	if la != "" {
		c = append(c, filepath.Join(la, "Programs", "Android Studio", "jbr", "bin", "keytool.exe"))
	}

	// JDKهای نصب‌شده (Oracle/OpenJDK/Adoptium/Corretto/Zulu/Liberica/...)
	c = append(c,
		globTools(
			filepath.Join(pf, "Java", "*", "bin", "keytool.exe"),
			filepath.Join(pf86, "Java", "*", "bin", "keytool.exe"),
			filepath.Join(pf, "Eclipse Adoptium", "*", "bin", "keytool.exe"),
			filepath.Join(pf, "Microsoft", "jdk*", "bin", "keytool.exe"),
			filepath.Join(pf, "Amazon Corretto", "*", "bin", "keytool.exe"),
			filepath.Join(pf, "Zulu", "*", "bin", "keytool.exe"),
			filepath.Join(pf, "BellSoft", "*", "bin", "keytool.exe"),
		)...)

	// JDKهایی که IntelliJ / Android Studio دانلود کرده‌اند (.jdks در پوشهٔ کاربر)
	if home != "" {
		c = append(c, globTools(
			filepath.Join(home, ".jdks", "*", "bin", "keytool.exe"),
			filepath.Join(home, "scoop", "apps", "*", "current", "bin", "keytool.exe"),
		)...)
	}

	// chocolatey
	if pd != "" {
		c = append(c, globTools(
			filepath.Join(pd, "chocolatey", "lib", "*", "tools", "*", "bin", "keytool.exe"),
		)...)
	}

	// PATH
	if lp, err := exec.LookPath("keytool"); err == nil {
		c = append(c, lp)
	}
	if lp, err := exec.LookPath("keytool.exe"); err == nil {
		c = append(c, lp)
	}

	var out []string
	seen := map[string]bool{}
	for _, p := range c {
		p = strings.TrimSpace(p)
		if p == "" || seen[p] {
			continue
		}
		seen[p] = true
		if fileExists(p) {
			out = append(out, p)
		}
	}
	return out
}

// ─────────── ورودی دستی مسیر ───────────

// keytoolPathCandidates — ورودی کاربر را هوشمندانه تفسیر می‌کند:
//
//	فایل keytool.exe          → همان
//	پوشهٔ bin                  → bin\keytool.exe
//	پوشهٔ jbr                  → jbr\bin\keytool.exe
//	پوشهٔ Android Studio       → jbr\bin\keytool.exe
//	هر فایل دیگر              → keytool.exe در همان پوشه + زیرپوشهٔ bin
//
// کوتیشن‌ها و فاصله‌های اضافی (ناشی از Drag & Drop) پاک می‌شوند.
func keytoolPathCandidates(in string) []string {
	p := strings.TrimSpace(in)
	p = strings.Trim(p, `"'`)
	p = strings.TrimSpace(p)
	if p == "" {
		return nil
	}
	p = strings.TrimSuffix(p, ".exe.exe")

	var out []string
	lower := strings.ToLower(p)

	if strings.HasSuffix(lower, "keytool.exe") || strings.HasSuffix(lower, "keytool") {
		out = append(out, p)
		return out
	}

	st, err := os.Stat(p)
	if err == nil && st.IsDir() {
		out = append(out,
			filepath.Join(p, "bin", "keytool.exe"),        // پوشهٔ bin
			filepath.Join(p, "jbr", "bin", "keytool.exe"), // ریشهٔ Android Studio یا jbr
			filepath.Join(p, "keytool.exe"),               // حالت نادر
		)
		return out
	}

	// فایلی غیر از keytool.exe — هم‌پوشه‌ها را امتحان کن
	dir := filepath.Dir(p)
	out = append(out,
		filepath.Join(dir, "bin", "keytool.exe"),
		filepath.Join(dir, "keytool.exe"),
	)
	return out
}

// pickKeytool — اولین نامزدِ قابل‌اجرا از ورودی کاربر
func pickKeytool(input string) (string, error) {
	for _, c := range keytoolPathCandidates(input) {
		if fileExists(c) && verifyKeytool(c) == nil {
			return c, nil
		}
	}
	return "", errors.New("not a working keytool path")
}
