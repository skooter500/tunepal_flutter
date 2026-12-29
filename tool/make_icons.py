#!/usr/bin/env python3
"""Makes every platform's app icon from assets/icon.png, the Tunepal logo.

Usage: python3 tool/make_icons.py (needs Pillow)
"""
import glob
import os

from PIL import Image

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
LOGO = Image.open("assets/icon.png").convert("RGBA")
LOGO = LOGO.crop(LOGO.getbbox())


def icon(size, scale=1.0, background=(0, 0, 0, 0)):
    """The logo at [scale] of a square of [size] pixels."""
    image = Image.new("RGBA", (size, size), background)
    side = round(size * scale)
    logo = LOGO.resize((side, side), Image.LANCZOS)
    image.alpha_composite(logo, ((size - side) // 2, (size - side) // 2))
    return image


for density, scale in {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}.items():
    folder = f"android/app/src/main/res/mipmap-{density}"
    icon(round(48 * scale)).save(f"{folder}/ic_launcher.png")
    # Launchers show the middle 72 of these 108 units, in their own shape
    icon(round(108 * scale), 0.6).save(f"{folder}/ic_launcher_foreground.png")

# Apple's own shape goes on top, and it doesn't allow transparency
for path in glob.glob("ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png"):
    size = Image.open(path).width
    icon(size, 0.88, (0, 0, 0, 255)).convert("RGB").save(path)

for path in glob.glob("macos/Runner/Assets.xcassets/AppIcon.appiconset/*.png"):
    icon(Image.open(path).width, 0.88).save(path)

icon(256).save("windows/runner/resources/app_icon.ico", sizes=[(s, s) for s in (16, 24, 32, 48, 64, 128, 256)])
