#!/usr/bin/env python3
"""گیت CI «قانون ۲۲» — هم‌گامی مستندات ریلیز (docs/RULES.md بند ۲۲)

بلوک «وضعیت پروژه» README از سه ورودی ساخته می‌شود: pubspec (عدد نسخه)،
سرتیتر نخست CHANGELOG.md (عنوان نسخه + شمار تست) و STATE.md (کارهای تکمیل‌شده).
این اسکریپت پیش از هر بیلد/هم‌گامی بررسی می‌کند ورودی‌ها عقب نیفتاده باشند؛
اگر نسخه pubspec بالا رفته ولی CHANGELOG/STATE هم‌گام نشده‌اند → خروج ۱ و CI قرمز.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

FA = str.maketrans('۰۱۲۳۴۵۶۷۸۹', '0123456789')


def version() -> str:
    pub = (ROOT / 'apps/dashboard/pubspec.yaml').read_text(encoding='utf-8')
    m = re.search(r'^version:\s*(\d+\.\d+\.\d+)\s*$', pub, re.M)
    if not m:
        print('✗ نسخه در pubspec.yaml یافت نشد')
        sys.exit(1)
    return m.group(1)


def main() -> None:
    ver = version()
    ok = True

    ch_path = ROOT / 'docs/dashboard/CHANGELOG.md'
    ch = ch_path.read_text(encoding='utf-8') if ch_path.exists() else ''
    m = re.search(r'^# \[(\d+\.\d+\.\d+)\]', ch, re.M)
    if not m:
        print(f'✗ سرتیتر «# [X.Y.Z]» در صدر docs/dashboard/CHANGELOG.md یافت نشد — قانون ۲۲')
        ok = False
    elif m.group(1) != ver:
        print(f'✗ قانون ۲۲ — نسخه pubspec.yaml ({ver}) با سرتیتر صدر CHANGELOG.md '
              f'([{m.group(1)}]) هم‌گام نیست؛ ورودی ریلیز را در همان کامیت اضافه کنید')
        ok = False
    if m and not re.search(r'رگرسیون کامل[^\d۰-۹]*([\d۰-۹]+)[^\d۰-۹]*(?:سبز|تست)', ch[:2000]):
        print('✗ قانون ۲۲ — ورودی صدر CHANGELOG.md عبارت «رگرسیون کامل … N … سبز» ندارد؛ '
              'شمار تست رگرسیون در بلوک README درست نشان داده نمی‌شود')
        ok = False

    st_path = ROOT / 'docs/dashboard/STATE.md'
    st = st_path.read_text(encoding='utf-8') if st_path.exists() else ''
    if not re.search(rf'نسخه جاری:\s*{re.escape(ver)}', st):
        print(f'✗ قانون ۲۲ — docs/dashboard/STATE.md خط «نسخه جاری: {ver}» را ندارد؛ '
              'بلوک README از STATE.md تغذیه می‌شود')
        ok = False

    if not ok:
        sys.exit(1)
    print(f'✓ قانون ۲۲ — ورودی‌های مستندات ریلیز هم‌گام نسخه {ver} هستند (CHANGELOG/STATE)')


if __name__ == '__main__':
    main()
