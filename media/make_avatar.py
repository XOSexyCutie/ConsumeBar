"""Draws the ConsumeBar CurseForge avatar (400x400 PNG, original art).

The addon's bar: four slots with hand-drawn potion bottles, the way ConsumeBar shows them -
two bright with timers under them, one half faded (missing, in your bags), one nearly gone.
"ConsumeBar" underneath. Rendered at 4x and scaled down for smooth edges.

    python3 media/make_avatar.py      (needs Pillow)
"""
import pathlib
from PIL import Image, ImageDraw, ImageFilter, ImageFont

OUT = pathlib.Path(__file__).resolve().parent / "avatar.png"
S = 4
W = 400 * S

INK = (12, 10, 16)
GOLD = (255, 205, 90)
TEAL = (90, 220, 200)


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


# background: dark tavern purple fading to near black
bg = Image.new("RGB", (W, W))
px = bg.load()
for y in range(W):
    row = lerp((44, 26, 58), (12, 10, 18), (y / W) ** 0.9)
    for x in range(W):
        px[x, y] = row
img = bg.convert("RGBA")


def bottle(layer, cx, cy, size, liquid, kind):
    """A potion bottle centred on (cx, cy): kind 'flask' (round), 'vial' (tall) or 'jug' (wide)."""
    d = ImageDraw.Draw(layer)
    u = size / 100
    glass = (215, 230, 245, 255)
    if kind == "flask":
        body = (cx - 34 * u, cy - 14 * u, cx + 34 * u, cy + 54 * u)
        neck = (cx - 11 * u, cy - 46 * u, cx + 11 * u, cy - 8 * u)
        d.rectangle(neck, fill=glass, outline=INK, width=int(4 * u))
        d.ellipse(body, fill=glass, outline=INK, width=int(4 * u))
        d.chord((body[0] + 5 * u, body[1] + 5 * u, body[2] - 5 * u, body[3] - 5 * u), 200, 340, fill=liquid)
        d.ellipse((body[0] + 5 * u, cy + 4 * u, body[2] - 5 * u, body[3] - 5 * u), fill=liquid)
        cork_y = cy - 46 * u
    elif kind == "vial":
        body = (cx - 20 * u, cy - 34 * u, cx + 20 * u, cy + 54 * u)
        d.rounded_rectangle(body, radius=int(18 * u), fill=glass, outline=INK, width=int(4 * u))
        d.rounded_rectangle((body[0] + 5 * u, cy - 2 * u, body[2] - 5 * u, body[3] - 5 * u),
                            radius=int(13 * u), fill=liquid)
        cork_y = cy - 34 * u
    else:
        body = (cx - 40 * u, cy - 4 * u, cx + 40 * u, cy + 54 * u)
        neck = (cx - 14 * u, cy - 34 * u, cx + 14 * u, cy + 2 * u)
        d.rectangle(neck, fill=glass, outline=INK, width=int(4 * u))
        d.rounded_rectangle(body, radius=int(22 * u), fill=glass, outline=INK, width=int(4 * u))
        d.rounded_rectangle((body[0] + 5 * u, cy + 16 * u, body[2] - 5 * u, body[3] - 5 * u),
                            radius=int(17 * u), fill=liquid)
        cork_y = cy - 34 * u
    d.rounded_rectangle((cx - 15 * u, cork_y - 16 * u, cx + 15 * u, cork_y + 2 * u), radius=int(4 * u),
                        fill=(150, 95, 50, 255), outline=INK, width=int(3 * u))
    # shine
    d.line((cx - 18 * u, cy + 10 * u, cx - 18 * u, cy + 30 * u), fill=(255, 255, 255, 200), width=int(5 * u))


# the bar
slots = [((230, 50, 60, 255), "flask", 1.0, "1h"),
         ((70, 140, 255, 255), "vial", 1.0, "24m"),
         ((70, 210, 90, 255), "jug", 0.5, None),
         ((240, 170, 40, 255), "vial", 0.15, None)]
size, gap = 80 * S, 10 * S
total = len(slots) * size + (len(slots) - 1) * gap
x0, y0 = (W - total) / 2, W * 0.20

d = ImageDraw.Draw(img)
d.rounded_rectangle((x0 - 14 * S, y0 - 14 * S, x0 + total + 14 * S, y0 + size + 14 * S), radius=14 * S,
                    fill=(0, 0, 0, 170))
timer_font = ImageFont.truetype(r"C:\Windows\Fonts\seguibl.ttf", 26 * S)
for i, (color, kind, alpha, timer) in enumerate(slots):
    sx = x0 + i * (size + gap)
    slot = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    sd = ImageDraw.Draw(slot)
    sd.rounded_rectangle((sx, y0, sx + size, y0 + size), radius=8 * S,
                         fill=(58, 48, 74, 255), outline=(150, 130, 90, 255), width=3 * S)
    bottle(slot, sx + size / 2, y0 + size * 0.42, size * 0.62, color, kind)
    if alpha < 1:
        a = slot.getchannel("A").point(lambda v: int(v * alpha))
        slot.putalpha(a)
    else:
        glow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
        ImageDraw.Draw(glow).rounded_rectangle((sx - 4 * S, y0 - 4 * S, sx + size + 4 * S, y0 + size + 4 * S),
                                               radius=10 * S, fill=color[:3] + (150,))
        img = Image.alpha_composite(img, glow.filter(ImageFilter.GaussianBlur(10 * S)))
    img = Image.alpha_composite(img, slot)
    d = ImageDraw.Draw(img)
    if timer:
        tw = d.textlength(timer, font=timer_font)
        d.text((sx + (size - tw) / 2, y0 + size + 22 * S), timer, font=timer_font, fill=(255, 255, 255, 255),
               stroke_width=2 * S, stroke_fill=INK)

# a pointer clicking the half-faded slot
cx, cy = x0 + 2 * (size + gap) + size * 0.62, y0 + size * 0.62
arrow = [(cx, cy), (cx, cy + 46 * S), (cx + 12 * S, cy + 35 * S), (cx + 22 * S, cy + 56 * S),
         (cx + 30 * S, cy + 52 * S), (cx + 20 * S, cy + 31 * S), (cx + 36 * S, cy + 31 * S)]
d.polygon(arrow, fill=(255, 255, 255, 255), outline=INK, width=3 * S)

# title
font = ImageFont.truetype(r"C:\Windows\Fonts\seguibl.ttf", 64 * S)
text = "ConsumeBar"
tw = d.textlength(text, font=font)
tx, ty = (W - tw) / 2, W * 0.70
shadow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
ImageDraw.Draw(shadow).text((tx + 3 * S, ty + 5 * S), text, font=font, fill=(0, 0, 0, 190))
img = Image.alpha_composite(img, shadow.filter(ImageFilter.GaussianBlur(4 * S)))
d = ImageDraw.Draw(img)
cw = d.textlength("Consume", font=font)
d.text((tx, ty), "Consume", font=font, fill=TEAL, stroke_width=3 * S, stroke_fill=INK)
d.text((tx + cw, ty), "Bar", font=font, fill=GOLD, stroke_width=3 * S, stroke_fill=INK)

img.convert("RGB").resize((400, 400), Image.LANCZOS).save(OUT)
print(OUT)
