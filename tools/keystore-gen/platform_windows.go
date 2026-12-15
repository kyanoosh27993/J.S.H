//go:build windows

// کنسول ویندوز — UTF-8 + فونت دارای گلیف فارسی + باز کردن فایل در Notepad
package main

import (
	"os/exec"
	"syscall"
	"unsafe"
)

var (
	kernel32             = syscall.NewLazyDLL("kernel32.dll")
	procSetConsoleOutCP  = kernel32.NewProc("SetConsoleOutputCP")
	procSetConsoleInCP   = kernel32.NewProc("SetConsoleCP")
	procGetStdHandle     = kernel32.NewProc("GetStdHandle")
	procGetCurConsoleFnt = kernel32.NewProc("GetCurrentConsoleFontEx")
	procSetCurConsoleFnt = kernel32.NewProc("SetCurrentConsoleFontEx")
)

const (
	consoleFaceNameSize = 32         // LF_FACESIZE
	stdOutputHandle     = 0xFFFFFFF5 // (DWORD)-11 = STD_OUTPUT_HANDLE
)

// consoleFontInfoEx — CONSOLE_FONT_INFO_EX (بایت‌به‌بایت مطابق wincon.h)
type consoleFontInfoEx struct {
	cbSize      uint32
	nFont       uint32
	dwFontSize  uint16 // COORD: X
	dwFontSizeY uint16 // COORD: Y
	fontFamily  uint32
	fontWeight  uint32
	faceName    [consoleFaceNameSize]uint16
}

// setConsoleUTF8 — کدپیج UTF-8 + انتخاب فونت با گلیف عربی/فارسی (فقط conhost)
func setConsoleUTF8() {
	// ۱) کدپیج — لازم برای نمایش درست نویسه‌های UTF-8
	_, _, _ = procSetConsoleOutCP.Call(65001)
	_, _, _ = procSetConsoleInCP.Call(65001)

	// ۲) فونت — در Windows Terminal (WT_SESSION) دست نمی‌زنیم؛ فقط conhost کلاسیک
	if wtSession, _ := syscall.Getenv("WT_SESSION"); wtSession != "" {
		return
	}
	h, _, _ := procGetStdHandle.Call(stdOutputHandle)
	if h == 0 || h == uintptr(0xFFFFFFFFFFFFFFFF) {
		return
	}
	var info consoleFontInfoEx
	info.cbSize = uint32(unsafe.Sizeof(info))
	r1, _, _ := procGetCurConsoleFnt.Call(h, 0, uintptr(unsafe.Pointer(&info)))
	if r1 == 0 {
		return // پرس‌وجوی فونت ممکن نشد — بی‌صدا رد
	}
	// فقط نام فونت را به Tahoma عوض کن (اندازه/وزن فعلی حفظ می‌شود)؛ Tahoma گلیف عربی دارد
	setFaceName(&info.faceName, "Tahoma")
	_, _, _ = procSetCurConsoleFnt.Call(h, 0, uintptr(unsafe.Pointer(&info)))
}

func setFaceName(dst *[consoleFaceNameSize]uint16, s string) {
	for i := range *dst {
		dst[i] = 0
	}
	for i, r := range s {
		if i >= consoleFaceNameSize-1 {
			break
		}
		dst[i] = uint16(r)
	}
}

// openFolder — بازکردن پوشهٔ خروجی در اکسپلورر
func openFolder(path string) error {
	return exec.Command("explorer", path).Start()
}

// openTextFile — باز کردن فایل متنی UTF-8 در Notepad (نمایش بی‌نقص فارسی)
func openTextFile(path string) error {
	if path == "" {
		return nil
	}
	return exec.Command("notepad", path).Start()
}
