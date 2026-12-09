//go:build !windows

// ابزارهای پلتفرمی — نسخه غیر ویندوز (لینوکس/تست)
package main

import (
        "encoding/json"
        "encoding/hex"
        "os"
        "time"
)

// newLazyKernel32 — روی غیر ویندوز لازم نیست
func newLazyKernel32() func(codepage uint32) error {
        // در بیلد غیر ویندوز nil برمی‌گردد (stub پایین)
        return nil
}

func nowLocal() time.Time { return time.Now() }

func hexDecodeString(s string) ([]byte, error) { return hex.DecodeString(s) }

var _ = os.Stdout

// osStderr / osExit — برای keygen (بدون تغییر پلتفرمی)
func osStderr() *os.File { return os.Stderr }
func osExit(code int)    { os.Exit(code) }

// jsonUnmarshal — برای تست
func jsonUnmarshal(data []byte, v interface{}) error { return json.Unmarshal(data, v) }
