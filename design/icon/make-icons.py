"""Builds every app and Safari icon from design/icon/mull-icon.svg.

Run from the repo root:  uv run --with pillow python design/icon/make-icons.py
macOS renders the SVG (Quick Look); Pillow does the rest:
- iPhone: the full square, no alpha (iOS rounds the corners).
- Mac: the artwork in the macOS rounded square (824 pt in 1024, soft shadow), all sizes.
- Safari: extension icons from the Mac icon; toolbar icons as a black nib (Safari tints them).
"""
import json, math, pathlib, subprocess, tempfile
from PIL import Image, ImageDraw, ImageFilter

ROOT = pathlib.Path(__file__).resolve().parents[2]
SVG = ROOT / "design/icon/mull-icon.svg"
APPICON = ROOT / "Sources/App/Assets.xcassets/AppIcon.appiconset"
SAFARI = ROOT / "Sources/SafariExtension/Resources/images"


def render_svg() -> Image.Image:
    with tempfile.TemporaryDirectory() as out:
        subprocess.run(["qlmanage", "-t", "-s", "1024", "-o", out, str(SVG)], check=True,
                       capture_output=True)
        return Image.open(pathlib.Path(out) / (SVG.name + ".png")).convert("RGB")


def rounded_mask(size: int, radius: int, scale: int = 4) -> Image.Image:
    big = Image.new("L", (size * scale, size * scale), 0)
    ImageDraw.Draw(big).rounded_rectangle(
        [0, 0, size * scale - 1, size * scale - 1], radius=radius * scale, fill=255)
    return big.resize((size, size), Image.LANCZOS)


def mac_icon(square: Image.Image) -> Image.Image:
    canvas = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    shadow = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    shadow.paste((0, 0, 0, 110), (100, 112), rounded_mask(824, 185))
    canvas = Image.alpha_composite(canvas, shadow.filter(ImageFilter.GaussianBlur(14)))
    art = square.resize((824, 824), Image.LANCZOS).convert("RGBA")
    art.putalpha(rounded_mask(824, 185))
    canvas.alpha_composite(art, (100, 100))
    return canvas


def nib_points(cx: float, cy: float, scale: float, angle: float) -> list[tuple[float, float]]:
    """The nib outline from the SVG path, sampled, rotated and placed."""
    segments = [
        ((0, 330), (-22, 250), (-78, 140), (-118, 40)),
        ((-118, 40), (-146, -30), (-150, -120), (-140, -210)),
        ((-140, -210), None, None, (-128, -320)),
        ((-128, -320), (-60, -340), (60, -340), (128, -320)),
        ((128, -320), None, None, (140, -210)),
        ((140, -210), (150, -120), (146, -30), (118, 40)),
        ((118, 40), (78, 140), (22, 250), (0, 330)),
    ]
    points = []
    for p0, p1, p2, p3 in segments:
        for i in range(24):
            t = i / 24
            if p1 is None:
                x, y = p0[0] + (p3[0] - p0[0]) * t, p0[1] + (p3[1] - p0[1]) * t
            else:
                a, b, c, d = (1 - t) ** 3, 3 * (1 - t) ** 2 * t, 3 * (1 - t) * t**2, t**3
                x = a * p0[0] + b * p1[0] + c * p2[0] + d * p3[0]
                y = a * p0[1] + b * p1[1] + c * p2[1] + d * p3[1]
            r = math.radians(angle)
            points.append((cx + scale * (x * math.cos(r) - y * math.sin(r)),
                           cy + scale * (x * math.sin(r) + y * math.cos(r))))
    return points


def toolbar_icon(size: int) -> Image.Image:
    s = 8
    big = Image.new("RGBA", (size * s, size * s), (0, 0, 0, 0))
    draw = ImageDraw.Draw(big)
    c, scale = size * s / 2, size * s / 760
    draw.polygon(nib_points(c, c, scale, 18), fill=(0, 0, 0, 255))
    r = math.radians(18)
    def place(x, y):
        return (c + scale * (x * math.cos(r) - y * math.sin(r)), c + scale * (x * math.sin(r) + y * math.cos(r)))
    hole = place(0, 22)
    draw.line([place(0, 40), place(0, 330)], fill=(0, 0, 0, 0), width=max(1, int(scale * 22)))
    rad = scale * 40
    draw.ellipse([hole[0] - rad, hole[1] - rad, hole[0] + rad, hole[1] + rad], fill=(0, 0, 0, 0))
    return big.resize((size, size), Image.LANCZOS)


def main() -> None:
    square = render_svg()
    mac = mac_icon(square)
    APPICON.mkdir(parents=True, exist_ok=True)
    images = []
    square.save(APPICON / "ios-1024.png")
    images.append({"filename": "ios-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"})
    for points in (16, 32, 128, 256, 512):
        for factor in (1, 2):
            name = f"mac-{points}@{factor}x.png"
            mac.resize((points * factor,) * 2, Image.LANCZOS).save(APPICON / name)
            images.append({"filename": name, "idiom": "mac", "scale": f"{factor}x", "size": f"{points}x{points}"})
    info = {"author": "xcode", "version": 1}
    (APPICON / "Contents.json").write_text(json.dumps({"images": images, "info": info}, indent=2) + "\n")
    (APPICON.parent / "Contents.json").write_text(json.dumps({"info": info}, indent=2) + "\n")
    for size in (48, 96, 128, 256, 512):
        mac.resize((size, size), Image.LANCZOS).save(SAFARI / f"icon-{size}.png")
    for size in (16, 19, 32, 38):
        toolbar_icon(size).save(SAFARI / f"toolbar-{size}.png")
    print("icons written")


if __name__ == "__main__":
    main()
