// بازسازی هسته لایسنس نسخه ۲ J.S.H از packages/license_v2_core
// توکن: JSHLIC2.<b64url(payload JSON کانونی)>.<b64url(sig)>.<keyId>
package main

import (
        "crypto/ed25519"
        "crypto/sha256"
        "encoding/base64"
        "encoding/hex"
        "encoding/json"
        "errors"
        "fmt"
        "sort"
        "strings"
)

const LicenseV2FormatVersion = 2
const JshLicenseKeyId = "jsh-2026-01"

// کلید عمومی Ed25519 برنامه مشتری — جفتِ seed خصوصی سازنده
const JshLicensePublicKeyV2Hex = "3987ca73f855b52dbd5736745e10cf267265913c4ecdca93b79fe14d152e02ab"

var licenseV2Editions = map[string][]string{
        "trial":        {"core", "pos", "customers", "inventory"},
        "basic":        {"core", "pos", "customers", "inventory", "reports"},
        "professional": {"core", "pos", "customers", "inventory", "reports", "accounting", "thermal_print", "manager_stats"},
        "advanced":     {"core", "pos", "customers", "inventory", "reports", "accounting", "thermal_print", "manager_stats", "assistant_pro", "mobile_sync", "sensitive_pin"},
        "enterprise":   {"core", "pos", "customers", "inventory", "reports", "accounting", "thermal_print", "manager_stats", "assistant_pro", "mobile_sync", "sensitive_pin", "multi_branch", "api_access"},
}

type LicenseV2Payload struct {
        LicenseID        string
        CustomerID       string
        ProductID        string
        DeviceFingerprint string
        Platform         string // windows | android | both
        Edition          string
        Features         []string
        IssuedAt         string // ISO UTC
        Expiry           string // ISO UTC
        MaxDevices       int
        Version          int
        KeyID            string
}

// toMap — کلیدهای JSON دقیقاً مطابق LicenseV2Payload.toMap در Dart
func (p *LicenseV2Payload) toMap() map[string]interface{} {
        return map[string]interface{}{
                "cust":   p.CustomerID,
                "edition": p.Edition,
                "exp":    p.Expiry,
                "feat":   p.Features,
                "fp":     p.DeviceFingerprint,
                "iss":    p.IssuedAt,
                "lid":    p.LicenseID,
                "maxDev": p.MaxDevices,
                "plat":   p.Platform,
                "prod":   p.ProductID,
                "ver":    p.Version,
                "keyId":  p.KeyID,
        }
}

// canonicalJson — کلیدها مرتب، بدون فاصله؛ رشته‌ها با escape \" (همان Dart)
func (p *LicenseV2Payload) canonicalJSON() string {
        m := p.toMap()
        keys := make([]string, 0, len(m))
        for k := range m {
                keys = append(keys, k)
        }
        sort.Strings(keys)
        var sb strings.Builder
        sb.WriteByte('{')
        for i, k := range keys {
                sb.WriteString("\"" + k + "\":")
                sb.WriteString(jsonCanonValue(m[k]))
                if i < len(keys)-1 {
                        sb.WriteByte(',')
                }
        }
        sb.WriteByte('}')
        return sb.String()
}

func jsonCanonValue(v interface{}) string {
        switch t := v.(type) {
        case nil:
                return "null"
        case string:
                return "\"" + strings.ReplaceAll(t, "\"", "\\\"") + "\""
        case int:
                return fmt.Sprintf("%d", t)
        case int64:
                return fmt.Sprintf("%d", t)
        case float64:
                // Dart برای عدد صحیح بدون اعشار $v چاپ می‌کند
                if t == float64(int64(t)) {
                        return fmt.Sprintf("%d", int64(t))
                }
                return fmt.Sprintf("%v", t)
        case bool:
                if t {
                        return "true"
                }
                return "false"
        case []interface{}:
                parts := make([]string, len(t))
                for i, x := range t {
                        parts[i] = jsonCanonValue(x)
                }
                return "[" + strings.Join(parts, ",") + "]"
        case []string:
                parts := make([]string, len(t))
                for i, x := range t {
                        parts[i] = jsonCanonValue(x)
                }
                return "[" + strings.Join(parts, ",") + "]"
        default:
                return fmt.Sprintf("\"%v\"", t)
        }
}

// b64url بدون padding — همان Dart base64Url.replaceAll('=', '')
func b64url(data []byte) string {
        return strings.TrimRight(base64.URLEncoding.EncodeToString(data), "=")
}

func b64urlDecode(s string) ([]byte, error) {
        return base64.URLEncoding.DecodeString(s + strings.Repeat("=", (4-len(s)%4)%4))
}

// signLicenseV2Token — امضای payload با seed خصوصی؛ خروجی توکن کامل
func signLicenseV2Token(p *LicenseV2Payload, seed []byte) (string, error) {
        priv := ed25519.NewKeyFromSeed(seed)
        cj := p.canonicalJSON()
        sig := ed25519.Sign(priv, []byte(cj))
        return "JSHLIC2." + b64url([]byte(cj)) + "." + b64url(sig) + "." + p.KeyID, nil
}

// VerifyResult نتیجه راستی‌آزمایی توکن
type VerifyResult struct {
        Payload  *LicenseV2Payload
        Err      string
}

// verifyLicenseV2Token — همان LicenseV2Verifier.verify (امضا با کلید عمومی ثابت)
func verifyLicenseV2Token(token string, expectedFingerprint string, publicKeyHex string) VerifyResult {
        t := strings.TrimSpace(token)
        if !strings.HasPrefix(t, "JSHLIC2.") {
                return VerifyResult{Err: "فرمت توکن نسخه ۲ نیست"}
        }
        parts := strings.Split(t[len("JSHLIC2."):], ".")
        if len(parts) != 3 {
                return VerifyResult{Err: "ساختار توکن نامعتبر است"}
        }
        payloadB64, sigB64, keyID := parts[0], parts[1], parts[2]
        if keyID != JshLicenseKeyId {
                return VerifyResult{Err: fmt.Sprintf("کلید امضای توکن شناخته‌شده نیست (keyId: %s)", keyID)}
        }
        payloadJSON, err := b64urlDecode(payloadB64)
        if err != nil {
                return VerifyResult{Err: "بارِ توکن قابل خواندن نیست"}
        }
        var raw map[string]interface{}
        if err := json.Unmarshal(payloadJSON, &raw); err != nil {
                return VerifyResult{Err: "بارِ توکن قابل خواندن نیست"}
        }
        payload := payloadFromMap(raw)
        if payload.Version != LicenseV2FormatVersion {
                return VerifyResult{Err: "نسخه فرمت لایسنس پشتیبانی نمی‌شود"}
        }
        if _, ok := licenseV2Editions[payload.Edition]; !ok {
                return VerifyResult{Err: "نسخه محصول نامعتبر است"}
        }
        // امضا — راستی‌آزمایی با کلید عمومی ثابت روی JSON کانونی بازسازی‌شده
        sig, err := b64urlDecode(sigB64)
        if err != nil {
                return VerifyResult{Err: "بررسی امضا ناموفق بود"}
        }
        pubBytes, err := hex.DecodeString(publicKeyHex)
        if err != nil || len(pubBytes) != ed25519.PublicKeySize {
                return VerifyResult{Err: "بررسی امضا ناموفق بود"}
        }
        var ok bool
        if len(pubBytes) == ed25519.PublicKeySize {
                ok = ed25519.Verify(ed25519.PublicKey(pubBytes), []byte(payload.canonicalJSON()), sig)
        }
        if !ok {
                return VerifyResult{Err: "امضای لایسنس معتبر نیست"}
        }
        if payloadExpired(payload.Expiry) {
                return VerifyResult{Err: "لایسنس منقضی شده است (" + payload.Expiry + ")"}
        }
        if expectedFingerprint != "" && payload.DeviceFingerprint != expectedFingerprint {
                return VerifyResult{Err: "لایسنس برای این دستگاه صادر نشده است"}
        }
        return VerifyResult{Payload: payload}
}

func payloadFromMap(m map[string]interface{}) *LicenseV2Payload {
        getStr := func(k string) string {
                if v, ok := m[k].(string); ok {
                        return v
                }
                return ""
        }
        getInt := func(k string, def int) int {
                if v, ok := m[k].(float64); ok {
                        return int(v)
                }
                return def
        }
        feat := []string{}
        if arr, ok := m["feat"].([]interface{}); ok {
                for _, x := range arr {
                        if s, ok := x.(string); ok {
                                feat = append(feat, s)
                        }
                }
        }
        return &LicenseV2Payload{
                LicenseID:         getStr("lid"),
                CustomerID:        getStr("cust"),
                ProductID:         getStr("prod"),
                DeviceFingerprint: getStr("fp"),
                Platform:          getStr("plat"),
                Edition:           getStr("edition"),
                Features:          feat,
                IssuedAt:          getStr("iss"),
                Expiry:            getStr("exp"),
                MaxDevices:        getInt("maxDev", 1),
                Version:           getInt("ver", 1),
                KeyID:             getStr("keyId"),
        }
}

// payloadExpired — مقایسه با زمان UTC فعلی
func payloadExpired(expISO string) bool {
        t, err := parseISOUTC(expISO)
        if err != nil {
                return true
        }
        return nowUTC().After(t)
}

// SeedFile فایل کلید خصوصی سازنده — هرگز در مخزن نمی‌رود
type SeedFile struct {
        SeedHex   string `json:"seed_hex"`
        PublicHex string `json:"public_hex"`
        KeyID     string `json:"key_id"`
        Note      string `json:"note,omitempty"`
}

func loadSeedFile(path string) (*SeedFile, error) {
        data, err := readFileSync(path)
        if err != nil {
                return nil, err
        }
        var sf SeedFile
        if err := json.Unmarshal(data, &sf); err != nil {
                return nil, errors.New("فایل کلید JSON معتبر نیست")
        }
        sf.SeedHex = strings.ToLower(strings.TrimSpace(sf.SeedHex))
        if len(sf.SeedHex) != 64 {
                return nil, errors.New("seed باید ۶۴ کاراکتر hex باشد")
        }
        return &sf, nil
}

func (sf *SeedFile) seedBytes() ([]byte, error) {
        return hex.DecodeString(sf.SeedHex)
}

// publicKeyOfSeed — مشتق از seed (Ed25519)
func publicKeyOfSeed(seed []byte) string {
        priv := ed25519.NewKeyFromSeed(seed)
        pub := priv.Public().(ed25519.PublicKey)
        return hex.EncodeToString(pub)
}

// sha256hex برای گارد تطبیق
func sha256hex(data []byte) string {
        h := sha256.Sum256(data)
        return hex.EncodeToString(h[:])
}
