#!/usr/bin/env python3
"""هم‌گام‌سازی «About» گیت‌هاب (توضیح مخزن + توپیک‌ها) با آخرین ریلیز — قانون ۲۲

توضیح مخزن نباید نسخه‌دار و عقب‌مانده باشد؛ از همان ورودی‌های بلوک وضعیت README
(pubspec → نسخه، سرتیتر صدر CHANGELOG → عنوان + شمار تست) ساخته می‌شود و با هر
push توسط status-sync.yml به‌روز می‌شود. ویرایش دستی متن نسخه‌دار توضیح مخزن ممنوع.
شکست به‌دلیل مجوز (administration) فقط هشدار می‌دهد تا هم‌گامی README متوقف نشود.
"""
import json
import os
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'scripts'))
from update_readme_status import version, changelog_head  # noqa: E402

REPO = 'kyanoosh27993/J.S.H'
TOPICS = ['flutter', 'dart', 'sqlite', 'persian', 'rtl', 'invoice',
          'inventory-management', 'repair-shop', 'pos', 'windows', 'android',
          'offline']


def api(method: str, path: str, payload: dict) -> tuple[int, str]:
    req = urllib.request.Request(
        f'https://api.github.com/{path}',
        data=json.dumps(payload).encode(),
        method=method,
        headers={
            'Authorization': f"Bearer {os.environ.get('GITHUB_TOKEN', '')}",  # secret توکن-دار یا خالی
            'Accept': 'application/vnd.github+json',
            'Content-Type': 'application/json',
        })
    try:
        with urllib.request.urlopen(req) as r:
            return r.status, r.read().decode()
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode()


def main() -> None:
    ver = version()
    title, tests = changelog_head()
    desc = (f'نرم‌افزار تجاری مدیریت فروشگاه تعمیرات موبایل — ویندوز + اندروید، '
            f'آفلاین با SQLite، فارسی RTL — نسخه فعلی v{ver} — {title} — '
            f'{tests} تست سبز')
    # v3.6.6 — گارد سقف ۳۵۰ گیت‌هاب: عنوان بلند CHANGELOG با «…» کوتاه می‌شود
    # تا هم‌گامی About هرگز کل ورک‌فلو را قرمز نکند (هرگز دستی نسخه‌دار نمی‌ماند)
    if len(desc) > 350:
        desc = desc[:348].rstrip() + '…'
        if len(desc) > 350:
            desc = desc[:350]
        print(f'ℹ توضیح مخزن برای سقف گیت‌هاب کوتاه شد: {len(desc)} نویسه')

    code, _ = api('PATCH', f'repos/{REPO}', {'description': desc})
    if code in (200, 204):
        print(f'✓ توضیح مخزن هم‌گام نسخه {ver} شد — قانون ۲۲')
    else:
        print(f'⚠ به‌روزرسانی توضیح مخزن انجام نشد (HTTP {code}) — '
              'secret JSH_ABOUT_TOKEN تنظیم نشده یا مجوز ندارد؛ هم‌گامی README ادامه می‌یابد')

    code, _ = api('PUT', f'repos/{REPO}/topics', {'names': TOPICS})
    if code in (200, 204):
        print('✓ توپیک‌های مخزن ثبت شد')
    else:
        print(f'⚠ ثبت توپیک‌ها انجام نشد (HTTP {code})')


if __name__ == '__main__':
    main()
