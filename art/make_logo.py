"""SpamReporter's CurseForge logo, drawn here (original art: no game art, logo or trademark).
A chat bubble with lines of text, a red report flag planted in front of it, on a navy tile with a gold rim (the same
family as Endless Map's icon). Writes art/logo_512.png. Run: python art/make_logo.py"""
import os
from PIL import Image, ImageDraw, ImageFilter

S = 4                      # drawn at 4x, then scaled down: smooth edges
N = 512 * S
HERE = os.path.dirname(os.path.abspath(__file__))


def p(*v):
    return tuple(int(x * S) for x in v)


img = Image.new("RGBA", (N, N), (0, 0, 0, 0))
d = ImageDraw.Draw(img)

# the tile: navy, lighter toward the top, with a gold rim
tile = Image.new("RGBA", (N, N), (0, 0, 0, 0))
td = ImageDraw.Draw(tile)
for y in range(N):
    t = y / N
    c = (int(30 - 12 * t), int(58 - 22 * t), int(92 - 30 * t), 255)
    td.line([(0, y), (N, y)], fill=c)
mask = Image.new("L", (N, N), 0)
ImageDraw.Draw(mask).rounded_rectangle(p(8, 8, 504, 504), radius=96 * S, fill=255)
img.paste(tile, (0, 0), mask)
d.rounded_rectangle(p(8, 8, 504, 504), radius=96 * S, outline=(196, 156, 74, 255), width=10 * S)
d.rounded_rectangle(p(22, 22, 490, 490), radius=84 * S, outline=(120, 92, 40, 255), width=3 * S)

# the bubble's shadow
shadow = Image.new("RGBA", (N, N), (0, 0, 0, 0))
sd = ImageDraw.Draw(shadow)
sd.rounded_rectangle(p(86, 116, 410, 330), radius=48 * S, fill=(0, 0, 0, 120))
sd.polygon([p(150, 320), p(140, 400), p(222, 324)], fill=(0, 0, 0, 120))
shadow = shadow.filter(ImageFilter.GaussianBlur(10 * S))
img.alpha_composite(shadow)

# the chat bubble: parchment, with a tail at the lower left
PARCH, EDGE = (238, 224, 188, 255), (150, 120, 70, 255)
d.rounded_rectangle(p(78, 104, 402, 318), radius=48 * S, fill=PARCH, outline=EDGE, width=5 * S)
d.polygon([p(140, 306), p(128, 392), p(214, 312)], fill=PARCH)
d.line([p(140, 312), p(128, 392), p(214, 314)], fill=EDGE, width=5 * S, joint="curve")
d.line([p(146, 309), p(208, 309)], fill=PARCH, width=8 * S)

# lines of text in the bubble: the last one red (the spam)
INK = (70, 62, 52, 255)
for y, x2 in ((152, 352), (196, 318), (240, 288)):
    d.rounded_rectangle(p(116, y - 9, x2, y + 9), radius=9 * S, fill=INK)
d.rounded_rectangle(p(104, 231, 300, 249), radius=9 * S, fill=(200, 40, 36, 255))

# the report flag, planted in front of the bubble's lower right corner
POLE, RED, DARK = (120, 86, 48, 255), (214, 48, 40, 255), (150, 26, 22, 255)
d.ellipse(p(330, 418, 418, 444), fill=(0, 0, 0, 90))
d.rounded_rectangle(p(366, 196, 380, 434), radius=7 * S, fill=POLE)
d.ellipse(p(360, 184, 386, 210), fill=(222, 182, 92, 255))
d.polygon([p(380, 214), p(470, 240), p(380, 300)], fill=RED)
d.polygon([p(380, 268), p(470, 240), p(440, 262)], fill=DARK)
d.line([p(380, 214), p(470, 240), p(380, 300)], fill=DARK, width=3 * S)

out = img.resize((512, 512), Image.LANCZOS)
out.save(os.path.join(HERE, "logo_512.png"))
print("wrote", os.path.join(HERE, "logo_512.png"))
