"""Icône et bannière des magasins, et captures en JPEG sans transparence.

Le logo original est agrandi en gardant ses proportions, jamais redessiné.
Usage : python3 tool/store/graphics.py DOSSIER   (celui d'ALLURE_STORE)
"""
import pathlib
import sys

from PIL import Image, ImageDraw, ImageFont

root = pathlib.Path(__file__).resolve().parents[2]
out = pathlib.Path(sys.argv[1])
NAVY, AMBER, WHITE = (0x16, 0x28, 0x3B), (0xFF, 0xB3, 0x47), (255, 255, 255)
EDGE = (0x17, 0x2B, 0x40)  # bleu relevé au bord du logo
logo = Image.open(root / "assets/branding/logo-original.png").convert("RGBA")


def icon(size, name):
    big = logo.resize((size, size), Image.LANCZOS)
    img = Image.new("RGBA", big.size, EDGE + (255,))
    img.alpha_composite(big)
    img.convert("RGB").save(out / name)


def font(size, bold=True):
    return ImageFont.truetype(
        str(root / f"assets/fonts/Roboto-{'Bold' if bold else 'Regular'}.ttf"), size
    )


def banner(lang, slogan):
    img = Image.new("RGB", (1024, 500), NAVY)
    shot = out / f"ipad-{lang}" / "1_maison.png"
    if shot.exists():
        # La maison seule, sans les commandes de l'écran.
        s = Image.open(shot).convert("RGB")
        w, h = s.size
        view = s.crop((0, int(h * .22), int(w * .93), int(h * .80)))
        k = max(560 / view.width, 500 / view.height)
        view = view.resize((round(view.width * k), round(view.height * k)), Image.LANCZOS)
        x = (view.width - 560) // 2
        img.paste(view.crop((x, 0, x + 560, 500)), (464, 0))
    d = ImageDraw.Draw(img)
    img.paste(logo.resize((150, 150), Image.LANCZOS), (48, 62), logo.resize((150, 150), Image.LANCZOS))
    d.text((48, 236), "Allure", font=font(60), fill=WHITE)
    d.text((48, 302), "Construction", font=font(60), fill=WHITE)
    d.rectangle((50, 384, 130, 389), fill=AMBER)
    d.text((48, 404), slogan, font=font(27, False), fill=WHITE)
    img.save(out / f"banniere-{lang}.png")


icon(512, "icone-google-512.png")
banner("fr", "Planifier. Calculer. Construire.")
banner("en", "Plan. Calculate. Build.")
for png in out.glob("*-*/*.png"):
    Image.open(png).convert("RGB").save(png.with_suffix(".jpg"), quality=90, subsampling=0)
