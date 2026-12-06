#!/usr/bin/env python3
"""همگام‌سازی خودکار بلوک «وضعیت پروژه» در README.md — اجرا توسط status-sync.yml

منابع داده:
  - apps/dashboard/pubspec.yaml            → نسخه برنامه
  - docs/dashboard/CHANGELOG.md            → عنوان آخرین بخش نسخه + شمار تست رگرسیون
  - docs/dashboard/STATE.md                → آخرین آیتم‌های تیک‌خورده (کارهای تکمیل‌شده)
بلوک بین نشانگرهای JSH-STATUS:BEGIN/END بازنویسی می‌شود؛ بقیه README دست‌نخورده می‌ماند.
"""
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
README = ROOT / 'README.md'

BEGIN = '<!-- JSH-STATUS:BEGIN (این بلوک خودکار به‌روز می‌شود — دستی ویرایش نکنید) -->'
END = '<!-- JSH-STATUS:END -->'

FA_DIGITS = str.maketrans('0123456789', '۰۱۲۳۴۵۶۷۸۹')


def fa(n) -> str:
    return str(n).translate(FA_DIGITS)


def version() -> str:
    pub = (ROOT / 'apps' / 'dashboard' / 'pubspec.yaml').read_text(encoding='utf-8')
    m = re.search(r'^version:\s*([0-9.+\-A-Za-z]+)', pub, re.M)
    return m.group(1).strip() if m else '?'


def last_commit() -> tuple[str, str]:
    sha = subprocess.run(['git', 'rev-parse', '--short', 'HEAD'],
                         capture_output=True, text=True).stdout.strip() or '?'
    date = subprocess.run(['git', 'log', '-1', '--format=%ad', '--date=format:%Y/%m/%d'],
                          capture_output=True, text=True).stdout.strip() or '?'
    return sha, date


def changelog_head() -> tuple[str, str]:
    """(عنوان آخرین نسخه، شمار تست رگرسیون اگر ذکر شده باشد)"""
    ch = (ROOT / 'docs' / 'dashboard' / 'CHANGELOG.md').read_text(encoding='utf-8')
    sec = re.search(r'^# (?:\[(.+?)\] — )?(.+)$', ch, re.M) or re.search(r'^## (.+)$', ch, re.M)
    title = (sec.group(2) or sec.group(1)).strip() if sec else ''
    # اولین ذکر رگرسیون با شمار تست — ارقام فارسی و انگلیسی هر دو پشتیبانی می‌شود
    tm = re.search(r'رگرسیون کامل[^\d۰-۹]*([\d۰-۹]+)[^\d۰-۹]*(?:سبز|تست)', ch)
    tests = '—'
    if tm:
        n = int(tm.group(1).translate(str.maketrans('۰۱۲۳۴۵۶۷۸۹', '0123456789')))
        tests = fa(n)
    return title, tests


def state_done(limit: int = 5) -> list[str]:
    st = (ROOT / 'docs' / 'dashboard' / 'STATE.md').read_text(encoding='utf-8')
    items = []
    for line in st.splitlines():
        if line.lstrip().startswith('- [x] '):
            t = line.split('- [x] ', 1)[1].strip()
            # عنوان کوتاه: همه چیز پیش از نخستین پرانتز (که کلید فاز/تاریخ را می‌گیرد)
            p = t.find('(')
            if p > 0:
                t = t[:p]
            t = re.sub(r'\*\*', '', t).strip().rstrip(':—-، ')
            items.append(t)
    # STATE.md جدیدترین بخش را در صدر می‌گذارد؛ «آخرین کارها» یعنی نخستین آیتم‌های تیک‌خورده فایل
    return items[:limit]


def build_block() -> str:
    ver = version()
    sha, date = last_commit()
    title, tests = changelog_head()
    done = state_done()
    lines = [
        BEGIN,
        '## وضعیت پروژه — به‌روزرسانی خودکار پس از هر push',
        '',
        '| آیتم | وضعیت |',
        '|---|---|',
        f'| **نسخه فعلی** | v{ver} — {title} |',
        '| **دانلود آخرین ریلیز** | [صفحه Releases — همیشه آخرین نسخه]'
        '(https://github.com/kyanoosh27993/J.S.H/releases/latest) — نصاب ویندوز (exe)'
        ' + APK اندروید + سورس کامل زیپ‌شده (JSH-source-*.zip — قانون ۲۱)؛'
        ' مولد فعال‌سازی خصوصی نزد سازنده است |',
        f'| **رگرسیون** | {tests} تست — سبز |',
        f'| **آخرین کامیت** | `{sha}` — {date} |',
        '| **قوانین حاکم** | `docs/RULES.md` (قانون ۲۰: چاپ پویا + قانون ۲۱:'
        ' تکمیل انتشار + قانون ۲۲: هم‌گامی مستندات ریلیز) +'
        ' `docs/dashboard/MEMORY.md` (قاعده ۱۵) |',
        '| **لنگر ادامه‌کار** | `docs/dashboard/STATE.md` — اولین آیتم تیک‌نخورده |',
        '',
        '**آخرین کارهای تکمیل‌شده:**',
        '',
    ]
    lines += [f'- {t}' for t in done]
    lines += ['', END]
    return '\n'.join(lines)


def main() -> None:
    text = README.read_text(encoding='utf-8')
    block = build_block()
    if BEGIN in text and END in text:
        pre = text.split(BEGIN, 1)[0]
        post = text.split(END, 1)[1]
        new = pre + block + post
    else:
        marker = '## برنامه در یک نگاه'
        if marker in text:
            new = text.replace(marker, block + '\n\n' + marker, 1)
        else:
            new = text.rstrip() + '\n\n' + block + '\n'
    if new != text:
        README.write_text(new, encoding='utf-8')
        print('README status block updated.')
    else:
        print('README status block unchanged.')


if __name__ == '__main__':
    main()
