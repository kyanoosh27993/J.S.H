; =============================================================================
; فاز ۸ — بند ۰: نصب‌کننده Inno Setup برای داشبورد تعمیرات و خدمات (J.S.H)
; سازنده: آورین سگال بی همتا — نسخه هم‌گام با apps/dashboard/pubspec.yaml
;
; رفتار:
;   • مقصد نصب را خود کاربر انتخاب می‌کند (DefaultDirName + DisableDirPage=no)
;     پیش‌فرض: {autopf}\JSHDashboard — با PrivilegesRequired=lowest در حالت
;     بدون مجوز مدیر، {autopf} به %LOCALAPPDATA%\Programs اشاره می‌کند،
;     پس کاربر بدون UAC هم می‌تواند در هر پوشه دلخواه نصب کند.
;     v0.14.2: اگر کاربر پوشه‌ای بدون دسترسی نوشتن (مثل Program Files با نصب
;     «همه کاربران») انتخاب کند، برنامه به‌طور خودکار داده‌ها را در AppData
;     ذخیره می‌کند و خطای SQLite کد ۱۴ دیگر رخ نمی‌دهد — نصاب هم هشدار می‌دهد.
;     v0.14.3: فرم‌های پیش‌فرض چاپ مطابق فایل ورد صاحب برنامه (رسید سپردن،
;     رسید تعهد، رسید تحویل، فرم تست) + رفع جابجایی منوی «فرم‌ها و چاپ» و
;     «اتصال موبایل» + حذف کامل نام سازنده از همه گزارش‌ها.
;   • بند ۰: دیتابیس در همان پوشه نصب — پس از کپی فایل‌ها، فایل خالی
;     portable.marker کنار exe نوشته می‌شود؛ برنامه
;     (lib/core/services/install_paths.dart) با دیدن این نشانگر، بانک
;     jsh_dashboard.db (و -wal/-shm) را در همین پوشه می‌سازد.
;   • بند ۰.۲: هنگام حذف برنامه، کاربر پرسیده می‌شود که آیا دیتابیس و
;     داده‌ها هم کامل حذف شوند یا حفظ شوند (پیش‌فرض: حفظ).
;   • AllowNoIcons — امکان نصب بدون شورتکات در منوی استارت.
;
; ساخت در CI:  iscc installer\jsh_dashboard.iss
; خروجی:      installer/output/jsh-dashboard-setup-<نسخه>.exe
; =============================================================================

#define MyAppName "J.S.H Service Dashboard"
#define MyAppNameFa "داشبورد تعمیرات و خدمات"
; هم‌گام با version در apps/dashboard/pubspec.yaml و AppInfo.version
#define MyAppVersion "4.2.1"
#define MyAppPublisher "آورین سگال بی همتا"
#define MyAppExeName "jsh_service_dashboard.exe"
#define MyAppDbName "jsh_dashboard.db"

[Setup]
AppId={{8E4A2C1F-6B3D-4E9A-9F58-1C2D3A4B5C6D}
AppName={#MyAppName} ({#MyAppNameFa})
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppSupportPhone=09130356250
DefaultDirName={autopf}\JSHDashboard
DisableDirPage=no
DefaultGroupName={#MyAppNameFa}
AllowNoIcons=yes
; آیکن برند — همان منبعی که در Runner.rc ویندوز استفاده می‌شود (بند ۲)
SetupIconFile="..\apps\dashboard\windows\runner\resources\app_icon.ico"
UninstallDisplayIcon="{app}\{#MyAppExeName}"
; نصب بدون نیاز به مجوز مدیر — کاربر پوشه دلخواه خودش را انتخاب می‌کند
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
OutputDir=output
OutputBaseFilename=jsh-dashboard-setup-{#MyAppVersion}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
UninstallDisplayName={#MyAppNameFa}
ArchitecturesInstallIn64BitMode=x64

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; \
    GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
; خروجی flutter build windows --release — کل محتویات پوشه Release
Source: "..\apps\dashboard\build\windows\x64\runner\Release\*"; \
    DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion
; نسخه ۳ — فاز ۱ (بند ۲ گزارش کاربر): کپی فایل آیکن به‌صورت مستقل در پوشه نصب —
; شورتکات‌ها به این فایل اشاره می‌کنند تا پس از ارتقا، آیکن جدید بلافاصله
; بدون باگ کش آیکن ویندوز روی شورتکات دیده شود.
Source: "..\apps\dashboard\windows\runner\resources\app_icon.ico"; \
    DestDir: "{app}"; DestName: "jsh.ico"; Flags: ignoreversion

[Icons]
; نسخه ۳ — فاز ۱: IconFilename صریح روی jsh.ico نصب‌شده (نه کش آیکن exe)
; v3.8 (فاز ۵) — AppUserModelID یکسان با SetCurrentProcessExplicitAppUserModelID
; در main.cpp روی همه شورتکات‌ها: تسک‌بار ویندوز گروه‌بندی/آیکن را از AUMID
; می‌سازد؛ بدون آن، شورتکات‌ها هر کدام آیکن کش‌شده جدا می‌گیرند و روی
; ارتقا، آیکن قدیمی در تسک‌بار می‌ماند (ریشه‌یابی بند ج).
Name: "{group}\{#MyAppNameFa}"; Filename: "{app}\{#MyAppExeName}"; \
    IconFilename: "{app}\jsh.ico"; AppUserModelID: "Kyanoosh.JSH.ServiceDashboard"
Name: "{group}\{cm:UninstallProgram,{#MyAppNameFa}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppNameFa}"; Filename: "{app}\{#MyAppExeName}"; \
    IconFilename: "{app}\jsh.ico"; Tasks: desktopicon; \
    AppUserModelID: "Kyanoosh.JSH.ServiceDashboard"

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#MyAppNameFa}}"; \
    Flags: nowait postinstall skipifsilent

[Code]
// نسخه ۳ — فاز ۱ (بند ۲ گزارش کاربر): فراخوانی پاک‌سازی کش آیکن ویندوز —
// SHChangeNotify در اسکریپت پاسکال اینونو داخلی نیست و از shell32.dll صدا زده می‌شود.
const
  SHCNE_ASSOCCHANGED = $08000000;
  SHCNF_IDLIST = $0000;

procedure SHChangeNotify(wEventId: Longint; uFlags: cardinal;
  dwItem1, dwItem2: cardinal);
  external 'SHChangeNotify@shell32.dll stdcall setuponly';

// فاز ۸ — بند ۰: پس از کپی فایل‌ها، نشانگر «حالت پرتابل» کنار exe نوشته می‌شود.
// برنامه با دیدن این فایل، پایگاه‌داده را در همین پوشه نصب می‌سازد.
// v0.14.2 — اگر پوشه نصب برای کاربر عادی قابل نوشتن نباشد (مثلاً Program Files
// در نصب «همه کاربران»)، نصاب هشدار می‌دهد که برنامه داده‌ها را خودکار در
// AppData ذخیره می‌کند تا خطای SQLite کد ۱۴ رخ ندهد.
procedure CurStepChanged(CurStep: TSetupStep);
var
  Probe: string;
begin
  if CurStep = ssPostInstall then
  begin
    Probe := ExpandConstant('{app}\.jsh_install_probe');
    if SaveStringToFile(Probe, 'probe', False) then
      DeleteFile(Probe)
    else
      MsgBox('پوشه نصب انتخاب‌شده برای کاربر عادی قابل نوشتن نیست.' #13#10 #13#10 +
             'برنامه به‌طور خودکار داده‌ها (دیتابیس) را در مسیر امن کاربر (AppData) ذخیره می‌کند و بدون مشکل اجرا می‌شود.' #13#10 +
             'اگر می‌خواهید داده‌ها کنار برنامه در همین پوشه بمانند، نصب را در مسیری دیگر (مثل %LOCALAPPDATA%\Programs) دوباره انجام دهید.',
             mbInformation, MB_OK);
    SaveStringToFile(ExpandConstant('{app}\portable.marker'),
      'JSH portable install — database stays in this folder', False);
    // نسخه ۳ — فاز ۱ (بند ۲ گزارش کاربر): پاک‌سازی کش آیکن ویندوز پس از نصب —
    // SHChangeNotify با SHCNE_ASSOCCHANGED کش آیکن شورتکات/منوی استارت/تسک‌بار
    // را فوراً رفرش می‌کند تا پس از ارتقا آیکن قدیمی روی شورتکات نماند.
    try
      SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, 0, 0);
    except
      // رفرش کش حیاتی نیست — خطا بسته می‌شود
    end;
  end;
end;

// فاز ۸ — بند ۰.۲: هنگام حذف برنامه از کاربر پرسیده می‌شود که داده‌ها
// (بانک SQLite + wal/shm + نشانگر پرتابل) نیز کامل حذف شوند یا حفظ شوند.
// اگر کاربر «خیر» بگوید، داده‌ها در پوشه نصب باقی می‌مانند تا در نصب دوباره
// همان پوشه به‌صورت خودکار دوباره استفاده شوند.
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  DbPath: string;
  Msg: string;
begin
  if CurUninstallStep = usUninstall then
  begin
    DbPath := ExpandConstant('{app}\{#MyAppDbName}');
    if FileExists(DbPath) then
    begin
      Msg := 'آیا می‌خواهید دیتابیس و داده‌ها نیز کامل حذف شوند؟' #13#10 #13#10 +
             'در صورت انتخاب «No»، داده‌های شما (سفارش‌ها، مشتریان و فاکتورها) ' +
             'در پوشه نصب باقی می‌مانند و در نصب دوباره بازیابی می‌شوند.' #13#10 +
             'مسیر داده‌ها:' #13#10 + DbPath;
      if MsgBox(Msg, mbConfirmation, MB_YESNO) = IDYES then
      begin
        // بانک SQLite و فایل‌های ترجمه آن
        DeleteFile(ExpandConstant('{app}\{#MyAppDbName}'));
        DeleteFile(ExpandConstant('{app}\{#MyAppDbName}-wal'));
        DeleteFile(ExpandConstant('{app}\{#MyAppDbName}-shm'));
        // نشانگر پرتابل هم حذف می‌شود تا نصب بعدی تازه شروع شود
        DeleteFile(ExpandConstant('{app}\portable.marker'));
      end;
    end;
  end;
  // v3.8 (فاز ۵) — بند ج: پاک‌سازی کش آیکن ویندوز هنگام حذف کامل —
  // بدون این، آیکن برنامه در تسک‌بار/استارت پس از uninstall می‌ماند و
  // نصب مجدد آیکن کهنه کش‌شده را نشان می‌داد.
  if CurUninstallStep = usPostUninstall then
  begin
    try
      SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, 0, 0);
    except
    end;
  end;
end;
