//go:build windows

// کنسول ویندوز — UTF-8 برای نمایش صحیح فارسی
package main

import (
	"os/exec"
	"syscall"
)

var (
	kernel32            = syscall.NewLazyDLL("kernel32.dll")
	procSetConsoleOutCP = kernel32.NewProc("SetConsoleOutputCP")
	procSetConsoleInCP  = kernel32.NewProc("SetConsoleCP")
)

func setConsoleUTF8() {
	_, _, _ = procSetConsoleOutCP.Call(65001)
	_, _, _ = procSetConsoleInCP.Call(65001)
}

// openFolder — بازکردن پوشهٔ خروجی در اکسپلورر (اختیاری)
func openFolder(path string) error {
	return exec.Command("explorer", path).Start()
}
