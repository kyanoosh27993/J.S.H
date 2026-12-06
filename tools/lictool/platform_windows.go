//go:build windows

// کنسول ویندوز — UTF-8 برای نمایش فارسی
package main

import (
	"encoding/json"
	"encoding/hex"
	"fmt"
	"os"
	"syscall"
	"time"
	"unsafe"
)

var (
	kernel32           = syscall.NewLazyDLL("kernel32.dll")
	procSetConsoleCP   = kernel32.NewProc("SetConsoleOutputCP")
	procSetConsoleCPIO = kernel32.NewProc("SetConsoleCP")
)

func newLazyKernel32() func(codepage uint32) error {
	return func(cp uint32) error {
		r1, _, _ := procSetConsoleCP.Call(uintptr(cp))
		if r1 == 0 {
			return fmt.Errorf("SetConsoleOutputCP failed")
		}
		_, _, _ = procSetConsoleCPIO.Call(uintptr(cp))
		return nil
	}
}

func nowLocal() time.Time { return time.Now() }

var _ = unsafe.Pointer(nil)
var _ = os.Stdout

// ── کمکی‌های مشترک ──
func osStderr() *os.File      { return os.Stderr }
func osExit(code int)         { os.Exit(code) }
func hexDecodeString(s string) ([]byte, error) { return hex.DecodeString(s) }
func jsonUnmarshal(data []byte, v interface{}) error { return json.Unmarshal(data, v) }
