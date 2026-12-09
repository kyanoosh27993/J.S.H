#!/usr/bin/env python3
"""v3.8 (فاز ۵) — بازسازی ICO مرجع با فرمت حداکثری-سازگار با تسک‌بار ویندوز.

ریشه مشکل «آیکن در تسک‌بار دیده نمی‌شود»: همه ۶ تصویر ICO فعلی PNG-compressed
هستند؛ برخی مسیرهای رندر ویندوز (به‌ویژه تسک‌بار در DPI خاص و ویندوز‌های قدیمی
روی سخت‌افزار ضعیف) PNG را در سایزهای کوچک به‌خوبی هندل نمی‌کنند.

فرمت جدید (استاندارد طلایی آیکن‌های ویندوز):
  16/32/48/64/128 → بلاک BMP داخلی (BITMAPINFOHEADER + pixel data BGRA + AND-mask)
  256             → PNG-compressed (سایز بزرگ، PNG امن و استاندارد است)
ترتیب صعودی در directory (قرارداد ویندوز) حفظ می‌شود.

منبع: assets/logo/Hotel_ERP_Logo_2048.png (مرجع برند — قانون ۱۷).
خروجی: assets/logo/app_icon.ico + کپی هم‌بایت در همه مقاصد (runner و اندروید).
"""
import struct
from PIL import Image

SRC = 'assets/logo/Hotel_ERP_Logo_2048.png'
OUT = 'assets/logo/app_icon.ico'
SIZES_BMP = (16, 32, 48, 64, 128)   # بلاک BMP با آلفا
SIZE_PNG = 256                        # PNG

def png_block(img: Image.Image) -> bytes:
    import io
    b = io.BytesIO()
    img.save(b, 'PNG', optimize=True)
    return b.getvalue()

def bmp_block(img: Image.Image) -> bytes:
    """ICONDIR entry payload به‌صورت BMP: BITMAPINFOHEADER(40) + BGRA pixels + AND-mask."""
    img = img.convert('RGBA')
    w, h = img.size
    # پیکسل‌ها: BGRA از بالا به پایین (ICOها وارونه ذخیره نمی‌شوند مثل BMP فایل؛
    # در ICO، ارتفاع در header دوبرابر written می‌شود و ردیف‌ها از پایین به بالا)
    header = struct.pack(
        '<IiiHHIIiiII',
        40,           # biSize
        w,            # biWidth
        h * 2,        # biHeight — در ICO دوبل (نصف بالا: رنگ، نصف پایین: mask)
        1,            # biPlanes
        32,           # biBitCount — با آلفا
        0,            # biCompression = BI_RGB
        0,            # biSizeImage (0 برای BI_RGB مجاز)
        0, 0,         # biXPelsPerMeter, biYPelsPerMeter
        0, 0,         # biClrUsed, biClrImportant
    )
    # Pillow pixels: RGBA ردیف‌ها از بالا؛ BMP می‌خواهد از پایین → reverse rows
    rows = list(img.getdata())
    stride = w
    pixels = bytearray()
    for y in range(h - 1, -1, -1):
        for x in range(w):
            r, g, b, a = rows[y * stride + x]
            pixels += bytes((b, g, r, a))  # BGRA
    # AND-mask: 1bpp، هر ردیف به DWORD گرد می‌شود؛ 1 = شفاف (آلفا از pixel data می‌آید
    # ولی سازگاری حداکثری: mask را از آلفا می‌سازیم)
    mask_stride = ((w + 31) // 32) * 4
    mask = bytearray(h * mask_stride)
    for y in range(h):
        row_bits = []
        for x in range(w):
            a = rows[(h - 1 - y) * stride + x][3]
            row_bits.append(0 if a >= 128 else 1)
        for i, bit in enumerate(row_bits):
            if bit:
                mask[y * mask_stride + i // 8] |= 0x80 >> (i % 8)
    return header + bytes(pixels) + bytes(mask)

def build():
    src = Image.open(SRC).convert('RGBA')
    entries = []
    for s in SIZES_BMP:
        img = src.resize((s, s), Image.LANCZOS)
        entries.append((s, bmp_block(img)))
    img256 = src.resize((SIZE_PNG, SIZE_PNG), Image.LANCZOS)
    entries.append((SIZE_PNG, png_block(img256)))

    # ICONDIR: reserved=0, type=1, count=6 — ترتیب صعودی
    out = bytearray(struct.pack('<HHH', 0, 1, len(entries)))
    offset = 6 + 16 * len(entries)
    for s, payload in entries:
        b = 0 if s == 256 else s   # 256 در directory با بایت 0 ثبت می‌شود
        out += struct.pack('<BBBBHHII', b, b, 0, 0, 1, 32, len(payload), offset)
        offset += len(payload)
    for _, payload in entries:
        out += payload

    with open(OUT, 'wb') as f:
        f.write(out)
    print(f'OK: {OUT} — {len(out)} bytes؛ {len(SIZES_BMP)} بلاک BMP (16..128) + 1 PNG (256)')

if __name__ == '__main__':
    build()
