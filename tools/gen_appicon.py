"""Generate the MRDS launcher layers and startup artwork with Pillow."""

from pathlib import Path

from PIL import Image, ImageChops, ImageColor, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
APP_MEDIA = ROOT / "MrdsApp/AppScope/resources/base/media"
ENTRY_MEDIA = ROOT / "MrdsApp/entry/src/main/resources/base/media"
SIZE = 1024
CANVAS = (SIZE, SIZE)
SCALE = 4


def gradient(*stops):
    """Interpolate vertical (y, hex color) stops on the 1024 px design grid."""
    strip = Image.new("RGB", (1, SIZE))
    rows = []
    for (top, first), (bottom, last) in zip(stops, stops[1:]):
        start = ImageColor.getrgb(first)
        end = ImageColor.getrgb(last)
        for y in range(top, bottom):
            t = (y - top) / (bottom - top)
            rows.append(tuple(round(a + (b - a) * t) for a, b in zip(start, end)))
    strip.putdata(rows)
    return strip.resize(CANVAS, Image.Resampling.NEAREST)


def mask(start, *segments):
    """Rasterize a closed contour of straight lines and cubic Bézier segments."""
    points = [start]
    for segment in segments:
        if len(segment) == 2:
            points.append(segment)
            continue

        x, y = points[-1]
        x1, y1, x2, y2, x3, y3 = segment
        for step in range(1, 65):
            t = step / 64
            u = 1 - t
            points.append((
                u**3 * x + 3 * u**2 * t * x1 + 3 * u * t**2 * x2 + t**3 * x3,
                u**3 * y + 3 * u**2 * t * y1 + 3 * u * t**2 * y2 + t**3 * y3,
            ))

    large = Image.new("L", (SIZE * SCALE, SIZE * SCALE))
    scaled = [(round(x * SCALE), round(y * SCALE)) for x, y in points]
    ImageDraw.Draw(large).polygon(scaled, fill=255)
    return large.resize(CANVAS, Image.Resampling.LANCZOS)


def foreground():
    # The right shoulder curves around the play button, which forms the last leg of M.
    ribbon = mask(
        (141, 697),
        (226, 351),
        (243, 280, 281, 244, 344, 244),
        (362, 244),
        (415, 244, 445, 269, 466, 322),
        (508, 432),
        (512, 444, 521, 445, 528, 434),
        (613, 302),
        (639, 262, 671, 244, 715, 244),
        (742, 244),
        (814, 244, 858, 290, 844, 365),
        (834, 418),
        (830, 441, 811, 449, 791, 436),
        (748, 407),
        (713, 384, 681, 392, 659, 428),
        (547, 621),
        (510, 684, 440, 683, 413, 618),
        (376, 525),
        (371, 511, 358, 511, 354, 527),
        (305, 720),
        (294, 764, 264, 788, 222, 788),
        (208, 788),
        (153, 788, 128, 750, 141, 697),
    )
    play = mask(
        (677, 496),
        (685, 459, 717, 448, 747, 469),
        (882, 560),
        (919, 585, 918, 627, 879, 652),
        (671, 779),
        (634, 802, 598, 777, 608, 734),
    )

    # Shade the reverse of the folded strip inside one continuous silhouette.
    fold = mask(
        (331, 243),
        (411, 244, 407, 316, 388, 392),
        (355, 522),
        (367, 576),
        (392, 641),
        (413, 618),
        (444, 695, 463, 536, 528, 434),
        (458, 207),
        (331, 207),
    )
    face = gradient(
        (0, "#FFB26E"), (244, "#FF905C"), (525, "#FF5F32"), (788, "#F4502F"), (SIZE, "#EA3C20")
    )
    reverse = gradient(
        (0, "#FF9769"), (244, "#FF7746"), (440, "#F74925"), (630, "#DB3B20"), (SIZE, "#BF301D")
    )
    shade = ImageChops.invert(fold.filter(ImageFilter.GaussianBlur(24)))
    reverse.paste("#A82318", mask=shade.point(lambda a: a * 0.49))
    face.paste(reverse, mask=fold)

    highlight = ImageChops.subtract(ribbon, ImageChops.offset(ribbon, 0, 5))
    highlight = highlight.filter(ImageFilter.GaussianBlur(2))
    face.paste("#FFF5DA", mask=highlight.point(lambda a: a * 0.48))
    face.putalpha(ribbon)

    ivory = gradient((0, "#FFFFFF"), (458, "#FFFDF7"), (788, "#F4E8D6"), (SIZE, "#EBDDC9"))
    ivory.putalpha(play)
    mark = Image.alpha_composite(face, ivory)
    mark.paste((0, 0, 0, 0), mask=mark.getchannel("A").point(lambda a: 255 if a == 0 else 0))
    return mark


def main():
    background = gradient((0, "#302F37"), (5, "#2C2B33"), (SIZE, "#0E0E11"))
    mark = foreground()
    for folder in (APP_MEDIA, ENTRY_MEDIA):
        folder.mkdir(parents=True, exist_ok=True)
        background.save(folder / "background.png", optimize=True)
        mark.save(folder / "foreground.png", optimize=True)

    # Round only the standalone bitmap for the startup screen and in-app cards.
    composite = Image.alpha_composite(background.convert("RGBA"), mark)
    startup = composite.resize((256, 256), Image.Resampling.LANCZOS)
    rounded = Image.new("L", CANVAS)
    ImageDraw.Draw(rounded).rounded_rectangle((0, 0, SIZE - 1, SIZE - 1), radius=244, fill=255)
    startup.putalpha(rounded.resize(startup.size, Image.Resampling.LANCZOS))
    startup.save(ENTRY_MEDIA / "startIcon.png", optimize=True)

    preview = ROOT / "tmp/app_icon_preview.png"
    preview.parent.mkdir(exist_ok=True)
    composite.convert("RGB").save(preview, optimize=True)


if __name__ == "__main__":
    main()
