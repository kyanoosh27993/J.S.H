# ============================================================
# J.S.H — مولد کلید امضای اندروید (REL-001 / v3.6.1)
# اجرا روی ویندوز: راست‌کلیک روی این فایل → Run with PowerShell
# یا در PowerShell:  powershell -ExecutionPolicy Bypass -File generate_keystore.ps1
# ============================================================
param(
    [string]$Alias = "jsh_release",
    [string]$OutDir = "",
    [string]$Password = "",
    [int]$ValidityDays = 10000
)

$ErrorActionPreference = "Stop"

Write-Host ""
Write-Host "================================================" -ForegroundColor Cyan
Write-Host "  مولد کلید امضای اندروید — J.S.H v3.6.1" -ForegroundColor Cyan
Write-Host "================================================" -ForegroundColor Cyan
Write-Host ""

# ---------- ۱) یافتن keytool ----------
$keytool = $null
$candidates = @()
if ($env:JAVA_HOME) { $candidates += (Join-Path $env:JAVA_HOME "bin\keytool.exe") }
$studioJbr = "$env:ProgramFiles\Android\Android Studio\jbr\bin\keytool.exe"
if (Test-Path $studioJbr) { $candidates += $studioJbr }
try {
    $cmd = Get-Command keytool -ErrorAction SilentlyContinue
    if ($cmd) { $candidates += $cmd.Source }
} catch {}
foreach ($c in $candidates) {
    if ($c -and (Test-Path $c)) { $keytool = $c; break }
}
if (-not $keytool) {
    Write-Host "خطا: keytool پیدا نشد." -ForegroundColor Red
    Write-Host "Android Studio را نصب کنید یا JAVA_HOME را تنظیم کنید." -ForegroundColor Red
    Write-Host "راهنما: فایل راهنمای-کلید-امضای-اندروید.md کنار همین اسکریپت."
    exit 1
}
Write-Host "keytool: $keytool" -ForegroundColor DarkGray

# ---------- ۲) مقصد خروجی ----------
if (-not $OutDir) {
    $OutDir = Join-Path ([Environment]::GetFolderPath("MyDocuments")) "JSH-keystore"
}
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$storePath = Join-Path $OutDir "jsh-release.keystore"

if (Test-Path $storePath) {
    Write-Host "هشدار: کلید قبلی وجود دارد: $storePath" -ForegroundColor Yellow
    $ans = Read-Host "بازنویسی شود؟ (y/N)"
    if ($ans -ne "y") { Write-Host "لغو شد — کلید موجود حفظ شد."; exit 0 }
    Remove-Item $storePath -Force
}

# ---------- ۳) رمز قوی (تضمین: بزرگ+کوچک+رقم+نماد) ----------
if (-not $Password) {
    $upper = "ABCDEFGHJKLMNPQRSTUVWXYZ"; $lower = "abcdefghijkmnpqrstuvwxyz"
    $digits = "23456789"; $special = "!@#%^*_-+=?"
    $all = $upper + $lower + $digits + $special
    $bytes = New-Object byte[] 30
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    $body = -join ($bytes | ForEach-Object { $all[$_ % $all.Length] })
    $Password = "Jk7" + $body.Substring(0, 24) + "!9x"
}

# ---------- ۴) تولید کلید ----------
$dname = "CN=JSH Service Dashboard, OU=AvrinSegal, O=AvrinSegalBiHamta, L=Rafsanjan, ST=Kerman, C=IR"
Write-Host ""
Write-Host "در حال تولید کلید (RSA 2048 / PKCS12 / اعتبار $ValidityDays روز)... " -NoNewline
& $keytool -genkeypair -v `
    -keystore $storePath `
    -alias $Alias `
    -keyalg RSA -keysize 2048 `
    -validity $ValidityDays `
    -storetype PKCS12 `
    -storepass $Password `
    -keypass $Password `
    -dname $dname 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) { Write-Host "شکست" -ForegroundColor Red; exit 1 }
Write-Host "انجام شد" -ForegroundColor Green

# ---------- ۵) اثر انگشت ----------
$fp = & $keytool -list -v -keystore $storePath -storepass $Password -alias $Alias 2>$null | Select-String "SHA256:"
$sha256 = if ($fp) { ($fp | Select-Object -First 1).ToString().Trim() } else { "(نامشخص)" }

# ---------- ۶) فایل اطلاعات + Base64 ----------
$base64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($storePath))
$infoPath = Join-Path $OutDir "اطلاعات-کلید-محرمانه.txt"
@"
============================================
 JSH — برگهٔ اطلاعات کلید امضا (محرمانه!)
 تاریخ: $(Get-Date -Format "yyyy-MM-dd HH:mm")
============================================
مسیر کلید:       $storePath
Alias:           $Alias
Store Password:  $Password
Key Password:    $Password (همان)
اعتبار:          $ValidityDays روز (~۲۷ سال)
$sha256

--------------------------------------------
۴ مقدار برای GitHub Secrets (مخزن → Settings → Secrets and variables → Actions → New repository secret):

ANDROID_KEYSTORE_BASE64   = متن کامل فایل jsh-keystore-base64.txt
ANDROID_KEYSTORE_PASSWORD = $Password
ANDROID_KEY_ALIAS         = $Alias
ANDROID_KEY_PASSWORD      = $Password

--------------------------------------------
قوانین طلایی نگهداری:
۱) هرگز این کلید را در ایمیل/تلگرام/مخزن نگذارید.
۲) دو نسخهٔ پشتیبان آفلاین (فلش + هارد خارجی) + رمز در مدیریت رمزها.
۳) از دست دادن کلید = امکان انتشار به‌روزرسانی روی نصب‌های فعلی نیست!
"@ | Out-File -FilePath $infoPath -Encoding UTF8

$B64Path = Join-Path $OutDir "jsh-keystore-base64.txt"
$base64 | Out-File -FilePath $B64Path -Encoding ASCII

Write-Host ""
Write-Host "================================================" -ForegroundColor Green
Write-Host "  کلید ساخته شد" -ForegroundColor Green
Write-Host "================================================" -ForegroundColor Green
Write-Host "کلید:          $storePath"
Write-Host "برگه محرمانه:  $infoPath"
Write-Host "Base64:        $B64Path"
Write-Host ""
Write-Host "مرحلهٔ بعد: فایل راهنمای-کلید-امضای-اندروید.md را باز کنید —"
Write-Host "۴ مقدار برگه را در GitHub Secrets ثبت کنید تا ریلیز بعدی خودکار امضا شود."
Write-Host ""
Write-Host "یادآوری: برگه محرمانه است — همین حالا در مدیریت رمز ذخیره و پشتیبان آفلاین بگیرید." -ForegroundColor Yellow
