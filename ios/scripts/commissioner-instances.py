"""Gera as faces estáticas da Commissioner 1.012.5 (variante do Orvya, a mesma fonte do web) para o app iOS.

A fonte variável do web começa no peso 100 (Thin) e o SwiftUI não aplica o eixo de peso com segurança em fontes
customizadas; por isso o app embute as faces Regular (400), Medium (500), SemiBold (600) e Bold (700), com os nomes
PostScript que `OrvyaFont` usa (Commissioner-Regular...). Uso, com o fontTools e o brotli instalados:

    python3 ios/scripts/commissioner-instances.py \
        frontend/apps/web/public/assets/fonts/commissioner/commissioner-1.012.5-variable.woff2 ios/Orvya/Resources/Fonts
"""
import sys
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

src, outdir = sys.argv[1], sys.argv[2]
FACES = [(400, "Regular"), (500, "Medium"), (600, "SemiBold"), (700, "Bold")]
for weight, style in FACES:
    font = TTFont(src)
    inst = instancer.instantiateVariableFont(font, {"wght": weight}, inplace=False, updateFontNames=False)
    inst.flavor = None
    for tag in ("STAT",):
        if tag in inst:
            del inst[tag]
    ribbi = style in ("Regular", "Bold")
    ps = f"Commissioner-{style}"
    names = {
        1: "Commissioner" if ribbi else f"Commissioner {style}",
        2: style if ribbi else "Regular",
        3: f"1.012;ORVY;{ps}",
        4: f"Commissioner {style}",
        6: ps,
        16: "Commissioner",
        17: style,
    }
    name = inst["name"]
    name.names = [r for r in name.names if r.nameID not in (1, 2, 3, 4, 6, 16, 17, 25) and r.nameID < 256]
    for nid, value in names.items():
        name.setName(value, nid, 3, 1, 0x409)
        name.setName(value, nid, 1, 0, 0)
    os2 = inst["OS/2"]
    os2.usWeightClass = weight
    sel = os2.fsSelection & ~(0x01 | 0x20 | 0x40)  # tira itálico, negrito e regular
    sel |= 0x20 if style == "Bold" else 0x40
    sel |= 0x80  # USE_TYPO_METRICS
    os2.fsSelection = sel
    inst["head"].macStyle = 0x01 if style == "Bold" else 0x00
    inst["post"].italicAngle = 0
    out = f"{outdir}/{ps}.ttf"
    inst.save(out)
    print(out)
