//go:build !windows

// پلتفرم‌های غیر ویندوز — بدون تنظیم کدپیج کنسول
package main

func setConsoleUTF8() {}

func openFolder(path string) error {
	_ = path
	return nil
}

func openTextFile(path string) error {
	_ = path
	return nil
}
