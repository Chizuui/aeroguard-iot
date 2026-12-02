"""Bangkitkan semua ikon AeroGuard dari satu geometri logo (perisai + api).

Jalankan dari folder mobile_flutter:  python tool/generate_icons.py
Butuh ImageMagick (`magick`) di PATH. Geometri yang sama dipakai di
lib/shared/widgets/aeroguard_logo.dart dan res/drawable/ic_launcher_*.xml;
kalau bentuknya diubah, ubah ketiganya.
"""
import os
import subprocess
import tempfile

# Koordinat dalam kanvas 24x24.
SHIELD = "M12 2L20 5V11C20 16.5 16.6 20.7 12 22C7.4 20.7 4 16.5 4 11V5Z"
FLAME = ("M12 7.5C12.6 9.6 15.5 11 15.5 14C15.5 16.2 13.9 17.8 12 17.8"
         "C10.1 17.8 8.5 16.2 8.5 14.2C8.5 12.6 9.4 11.6 10.3 10.9"
         "C10.3 12.1 10.8 12.9 11.6 13.2C11.2 11.3 11.4 9.2 12 7.5Z")

BLUE = "#1B6EF3"    # = seed tema (AeroGuardTheme._seed)
WHITE = "#FFFFFF"
ORANGE = "#FF8A00"


def svg(size, bg_shape, art_scale):
    """bg_shape: 'circle' | 'rounded' | 'full' | None (transparan)."""
    s = size / 24
    bg = {
        "circle": f'<circle cx="12" cy="12" r="12" fill="{BLUE}"/>',
        "rounded": f'<rect width="24" height="24" rx="5.5" fill="{BLUE}"/>',
        "full": f'<rect width="24" height="24" fill="{BLUE}"/>',
        None: "",
    }[bg_shape]
    off = 12 - 12 * art_scale
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" viewBox="0 0 24 24">'
        f'{bg}<g transform="translate({off} {off}) scale({art_scale})">'
        f'<path d="{SHIELD}" fill="{WHITE}"/><path d="{FLAME}" fill="{ORANGE}"/></g></svg>'
    ), s


def render(out, size, bg_shape, art_scale):
    text, _ = svg(size, bg_shape, art_scale)
    with tempfile.NamedTemporaryFile("w", suffix=".svg", delete=False) as f:
        f.write(text)
        tmp = f.name
    os.makedirs(os.path.dirname(out), exist_ok=True)
    subprocess.run(["magick", "-background", "none", "-density", "600", tmp,
                    "-resize", f"{size}x{size}", out], check=True)
    os.remove(tmp)
    print("ok", out)


if __name__ == "__main__":
    res = "android/app/src/main/res"
    # Ikon lama (Android 7.x, sebelum adaptive icon): lingkaran.
    for d, px in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
        render(f"{res}/mipmap-{d}/ic_launcher.png", px, "circle", 0.72)
    # Web / PWA.
    render("web/favicon.png", 32, "rounded", 0.8)
    render("web/icons/Icon-192.png", 192, "rounded", 0.74)
    render("web/icons/Icon-512.png", 512, "rounded", 0.74)
    # Maskable: latar penuh, gambar di zona aman 80%.
    render("web/icons/Icon-maskable-192.png", 192, "full", 0.6)
    render("web/icons/Icon-maskable-512.png", 512, "full", 0.6)
    # Aset sumber untuk dokumen/poster.
    render("assets/branding/aeroguard_logo_1024.png", 1024, "rounded", 0.74)
