"""Draws the launcher icon (a stack of gold coins on a dark medallion with a gold ring) at every size
Windows uses, into src/Launcher.App/Assets/icon.ico and icon256.png. Run: python make_icon.py"""
import os
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.join(HERE, "..", "src", "Launcher.App", "Assets")
S = 1024  # drawn large, then scaled down with a good filter


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(len(a)))


def draw():
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = S / 2
    # black outer ring, gold ring, dark radial disc
    d.ellipse([c - 500, c - 500, c + 500, c + 500], fill=(0, 0, 0, 255))
    d.ellipse([c - 486, c - 486, c + 486, c + 486], fill=(160, 125, 50, 255))
    d.ellipse([c - 446, c - 446, c + 446, c + 446], fill=(0, 0, 0, 255))
    for r in range(436, 0, -4):
        t = r / 436
        col = lerp((40, 36, 29), (16, 15, 13), t)
        d.ellipse([c - r, c - r - 30 * (1 - t), c + r, c + r - 30 * (1 - t)], fill=col + (255,))
    # the coins, bottom to top
    coins = [(170, (154, 116, 40)), (60, (184, 140, 51)), (-50, (212, 168, 69)), (-160, (233, 196, 106))]
    rx, ry, edge = 270, 98, 14
    for dy, col in coins:
        y = c + dy
        d.ellipse([c - rx - edge, y - ry - edge, c + rx + edge, y + ry + edge], fill=(59, 44, 16, 255))
        d.ellipse([c - rx, y - ry, c + rx, y + ry], fill=col + (255,))
    y = c - 160
    d.ellipse([c - 150, y - 52, c + 150, y + 52], outline=(251, 227, 154, 255), width=14)
    return img


def main():
    os.makedirs(ASSETS, exist_ok=True)
    big = draw()
    big.resize((256, 256), Image.LANCZOS).save(os.path.join(ASSETS, "icon256.png"))
    sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256]
    big.resize((256, 256), Image.LANCZOS).save(os.path.join(ASSETS, "icon.ico"), sizes=[(s, s) for s in sizes])
    print("icon written:", os.path.join(ASSETS, "icon.ico"))


if __name__ == "__main__":
    main()
