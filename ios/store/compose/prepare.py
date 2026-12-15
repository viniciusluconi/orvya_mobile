#!/usr/bin/env python3
"""Separa as telas da loja do iPad exportadas do .xcresult (artefato `store-ipad/` do CI, com o manifest.json) e apaga
o puxador de redimensionar janela do iPadOS no canto de baixo à direita, pintando-o com a cor do fundo ao lado.
Uso: python3 prepare.py <pasta-exportada> <pasta-das-telas>"""
import json
import os
import shutil
import sys

from PIL import Image, ImageDraw

src, dst = sys.argv[1], sys.argv[2]
os.makedirs(dst, exist_ok=True)
for test in json.load(open(os.path.join(src, "manifest.json"))):
    for a in test.get("attachments", []):
        name = a.get("suggestedHumanReadableName", "").split("_0_")[0]
        if not name.startswith("loja-"):
            continue
        im = Image.open(os.path.join(src, a["exportedFileName"])).convert("RGB")
        w, h = im.size
        ImageDraw.Draw(im).rectangle((w - 80, h - 80, w - 1, h - 1), fill=im.getpixel((w - 90, h - 12)))
        im.save(os.path.join(dst, name + ".png"))
        print(name)
