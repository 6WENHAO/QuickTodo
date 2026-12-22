from PIL import Image, ImageDraw, ImageFilter
from pathlib import Path

ROOT = Path(__file__).resolve().parent
S = 1024
im = Image.new("RGB", (S, S), (12, 33, 42))
pix = im.load()
for y in range(S):
    t = y / (S - 1)
    for x in range(S):
        g = max(0.0, 1.0 - (((x - 420) / 850) ** 2 + ((y - 300) / 740) ** 2) ** 0.5)
        pix[x, y] = (int(12 + 5*t + 8*g), int(35 + 34*t + 60*g), int(43 + 28*t + 48*g))
clip = Image.new("L", (S, S), 0)
ImageDraw.Draw(clip).rounded_rectangle((18, 18, 1005, 1005), radius=228, fill=255)
im.putalpha(clip)
shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
sd = ImageDraw.Draw(shadow)
sd.rounded_rectangle((174, 171, 866, 887), radius=152, fill=(3, 15, 20, 120))
shadow = shadow.filter(ImageFilter.GaussianBlur(28))
im = Image.alpha_composite(im, shadow)
d = ImageDraw.Draw(im)
d.rounded_rectangle((170, 145, 854, 850), radius=145, fill=(239, 248, 245, 255))
d.rounded_rectangle((170, 145, 854, 850), radius=145, outline=(255, 255, 255, 190), width=5)
d.rounded_rectangle((237, 210, 581, 234), radius=12, fill=(18, 104, 101, 255))
d.ellipse((626, 203, 687, 264), fill=(255, 162, 93, 255))
rows = [(345, "done"), (510, "open"), (675, "open")]
for idx, (cy, state) in enumerate(rows):
    if idx: d.line((232, cy-82, 792, cy-82), fill=(204, 222, 218, 255), width=3)
    if state == "done":
        d.ellipse((238, cy-37, 312, cy+37), fill=(8, 120, 105, 255))
        d.line([(256, cy+1), (274, cy+19), (298, cy-16)], fill=(249, 255, 252, 255), width=11, joint="curve")
    else:
        d.ellipse((238, cy-36, 310, cy+36), fill=(255, 255, 255, 255), outline=(15, 113, 104, 255), width=9)
        if idx == 1: d.ellipse((260, cy-14, 288, cy+14), fill=(255, 169, 93, 255))
    line_y = cy - (18 if idx == 2 else 10)
    line_w = (384, 460, 326)[idx]
    d.rounded_rectangle((356, line_y, 356+line_w, line_y+20), radius=10, fill=(28, 52, 56, 255))
    if idx == 1: d.rounded_rectangle((356, cy+17, 598, cy+31), radius=7, fill=(130, 151, 146, 255))
im.save(ROOT / "QuickTodo-1024.png")
sizes = [16, 32, 64, 128, 256, 512]
for n in sizes:
    out = ROOT / "QuickTodo.iconset"
    out.mkdir(exist_ok=True)
    base = im.resize((n, n), Image.Resampling.LANCZOS)
    base.save(out / f"icon_{n}x{n}.png")
    if n <= 512:
        base2 = im.resize((2*n, 2*n), Image.Resampling.LANCZOS)
        base2.save(out / f"icon_{n}x{n}@2x.png")
print("Generated icon artwork and macOS iconset")