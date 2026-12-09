#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""REL-005 (v3.6.1) — ساخت SBOM ساده برای ریلیز J.S.H

منابع: همه pubspec.lock های مخزن (apps/dashboard، packages/*، apps/license_gen)
خروجی: JSON استاندارد ساده (نام/نسخه/منبع/دامنه هر وابستگی + نسخه برنامه)
هیچ وابستگی بیرونی و هیچ دسترسی شبکه — کاملاً آفلاین و قطعی.
"""

import argparse
import glob
import json
import os
import re
import sys


def parse_pubspec_name_version(path):
    """نسخه برنامه از pubspec.yaml — name و version در دو خط نخست."""
    name, version = '', ''
    try:
        with open(path, encoding='utf-8') as f:
            for line in f:
                m = re.match(r'^name:\s*(.+?)\s*$', line)
                if m and not name:
                    name = m.group(1)
                m = re.match(r'^version:\s*(.+?)\s*$', line)
                if m and not version:
                    version = m.group(1)
                if name and version:
                    break
    except OSError:
        pass
    return name, version


def parse_lock(path):
    """پارسر سبک pubspec.lock — بلوک هر بسته: name / version / source."""
    comps = []
    cur = None
    try:
        with open(path, encoding='utf-8') as f:
            lines = f.read().splitlines()
    except OSError:
        return comps
    for line in lines:
        # بلوک بسته — دو فاصله تورفتگی + کلید بدون ":" داخلی
        m = re.match(r'^  ([A-Za-z0-9_]+):\s*$', line)
        if m:
            if cur:
                comps.append(cur)
            cur = {'name': m.group(1), 'version': '', 'source': '', 'scope': ''}
            continue
        if cur is None:
            continue
        m = re.match(r'^\s+version:\s*"?(.+?)"?\s*$', line)
        if m and not cur['version']:
            cur['version'] = m.group(1)
        m = re.match(r'^\s+source:\s*(.+?)\s*$', line)
        if m and not cur['source']:
            cur['source'] = m.group(1)
        m = re.match(r'^\s+dependency:\s*"?(.+?)"?\s*$', line)
        if m and not cur['scope']:
            cur['scope'] = m.group(1)
    if cur:
        comps.append(cur)
    return comps


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--tag', required=True, help='تگ ریلیز (مثل v3.6.1)')
    ap.add_argument('--out', required=True, help='مسیر خروجی JSON')
    args = ap.parse_args()

    repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    locks = sorted(
        glob.glob(os.path.join(repo_root, 'apps', '*', 'pubspec.lock'))
        + glob.glob(os.path.join(repo_root, 'packages', '*', 'pubspec.lock'))
        + glob.glob(os.path.join(repo_root, 'apps', '*', 'apps', '*', 'pubspec.lock'))
    )

    components = []
    app_version = ''
    for lock in locks:
        rel = os.path.relpath(lock, repo_root)
        pkg_dir = os.path.dirname(lock)
        name, version = parse_pubspec_name_version(
            os.path.join(pkg_dir, 'pubspec.yaml'))
        if name and version:
            app_version = version if 'dashboard' in rel else app_version
            components.append({
                'name': name,
                'version': version,
                'type': 'application' if 'dashboard' in rel else 'library-project',
                'path': rel.replace(os.sep, '/'),
            })
        for c in parse_lock(lock):
            components.append({
                'name': c['name'],
                'version': c['version'],
                'type': 'library',
                'source': c['source'] or 'unknown',
                'scope': c['scope'] or 'transitive',
                'path': rel.replace(os.sep, '/'),
            })

    bom = {
        'bomFormat': 'JSH-SBOM',
        'specVersion': '1',
        'releaseTag': args.tag,
        'appVersion': app_version,
        'generator': 'scripts/gen_sbom.py (آفلاین — pubspec.lock ها)',
        'componentCount': len(components),
        'components': components,
    }
    with open(args.out, 'w', encoding='utf-8') as f:
        json.dump(bom, f, ensure_ascii=False, indent=2)
    print(f'SBOM نوشته شد: {args.out} — {len(components)} کامپوننت')


if __name__ == '__main__':
    sys.exit(main())
