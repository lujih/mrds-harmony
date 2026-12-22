# -*- coding: utf-8 -*-
"""Generate app icon assets (foreground/background/startIcon) with Pillow."""
import sys

sys.path.insert(0, r"C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\Lib\site-packages")
from PIL import Image, ImageDraw, ImageFont, ImageFilter

MEDIA = r"E:\workspace\mrds\MrdsApp\entry\src\main\resources\base\media"
FONT = r"C:\Windows\Fonts\msyhbd.ttc"


def vertical_gradient(size, top, bottom):
    w, h = size
    base = Image.new("RGB", (1, h))
    px = base.load()
    for y in range(h):
        t = y / max(h - 1, 1)
        px[0, y] = (
            int(top[0] + (bottom[0] - top[0]) * t),
            int(top[1] + (bottom[1] - top[1]) * t),
            int(top[2] + (bottom[2] - top[2]) * t),
        )
    return base.resize((w, h), Image.BILINEAR)


def glyph(size, text, font_path, fill, offset_y=0):
    img = Image.new("RGBA", size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    fs = int(size[1] * 0.56)
    font = ImageFont.truetype(font_path, fs)
    box = draw.textbbox((0, 0), text, font=font)
    tw, th = box[2] - box[0], box[3] - box[1]
    x = (size[0] - tw) // 2 - box[0]
    y = (size[1] - th) // 2 - box[1] + offset_y
    draw.text((x, y), text, font=font, fill=fill)
    return img


# background: deep black to brand rose
bg = vertical_gradient((1024, 1024), (10, 8, 14), (120, 16, 48))
# subtle glow
glow = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
gd = ImageDraw.Draw(glow)
gd.ellipse((180, 120, 844, 784), fill=(255, 61, 110, 90))
glow = glow.filter(ImageFilter.GaussianBlur(120))
bg = Image.alpha_composite(bg.convert("RGBA"), glow)
bg.convert("RGB").save(MEDIA + r"\background.png")

# foreground: white glyph inside safe area
fg = glyph((1024, 1024), "赛", FONT, (255, 255, 255, 255))
fg.save(MEDIA + r"\foreground.png")

# start icon: rounded square with gradient + glyph
icon_bg = vertical_gradient((512, 512), (18, 12, 22), (200, 30, 74)).convert("RGBA")
mask = Image.new("L", (512, 512), 0)
ImageDraw.Draw(mask).rounded_rectangle((0, 0, 511, 511), radius=112, fill=255)
icon = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
icon.paste(icon_bg, (0, 0), mask)
icon = Image.alpha_composite(icon, glyph((512, 512), "赛", FONT, (255, 255, 255, 255), 4))
icon.save(MEDIA + r"\startIcon.png")

print("icons generated")
