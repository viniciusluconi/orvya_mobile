import re, json, os, sys
src = open(sys.argv[1]).read()
out = sys.argv[2]; swift = sys.argv[3]
body = src[src.index('export const ICON_PATHS = {'):]
starts = list(re.finditer(r"^  ('?)([a-zA-Z0-9-]+)\1: \{", body, re.M))
icons = {}
for i, m in enumerate(starts):
    end = starts[i+1].start() if i+1 < len(starts) else len(body)
    name, inner = m.group(2), body[m.end():end]
    vb = re.search(r"viewBox:\s*'([^']*)'", inner).group(1)
    d = re.search(r"d:\s*'([^']*)'", inner, re.S).group(1)
    stroke = 'stroke: true' in inner
    icons[name] = (vb, d, stroke)
print(len(icons))
os.makedirs(out, exist_ok=True)
json.dump({"info":{"author":"xcode","version":1},"properties":{"provides-namespace":True}}, open(f"{out}/Contents.json","w"))
for name,(vb,d,stroke) in icons.items():
    vbs = vb.split(); w = float(vbs[2])
    sw = 1.6 * w / 22 if stroke else 0
    if stroke:
        path = f'<path d="{d}" fill="none" stroke="#000000" stroke-width="{sw:g}" stroke-linecap="round" stroke-linejoin="round"/>'
    else:
        path = f'<path d="{d}" fill="#000000"/>'
    svg = f'<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="{vb}">{path}</svg>\n'
    d_ = f"{out}/{name}.imageset"; os.makedirs(d_, exist_ok=True)
    open(f"{d_}/{name}.svg","w").write(svg)
    json.dump({"images":[{"filename":f"{name}.svg","idiom":"universal"}],"info":{"author":"xcode","version":1},
               "properties":{"preserves-vector-representation":True,"template-rendering-intent":"template"}}, open(f"{d_}/Contents.json","w"), indent=1)
reserved = {"repeat","case","default","import","return","in","is","as","class","struct","enum","func","let","var","if","else","for","while","switch","where","do","try","catch","throw","true","false","nil","self","super","init","inout","operator","protocol","static","subscript","typealias","extension","break","continue","fallthrough","guard","defer","internal","private","public","open","fileprivate","associatedtype","deinit","any","some","print","table","filter","sort","list","link","key","lock","info","tag","copy","search","circle","square","minus","plus","check","user","users"}
real_reserved = {"repeat","case","default","import","return","in","is","as","class","struct","enum","func","let","var","if","else","for","while","switch","where","do","try","catch","throw","true","false","nil","self","super","init","inout","operator","protocol","static","subscript","typealias","extension","break","continue","fallthrough","guard","defer","internal","private","public","open","fileprivate","associatedtype","deinit"}
lines = ["// Gerado por ios/scripts/icons.py a partir de frontend/packages/ui/src/icon-paths.ts do web (Lucide, ISC; marcas).",
         "// Os desenhos ficam em Assets.xcassets/Icons como SVG (modelo, na cor do texto).", "", "enum OIcon: String, CaseIterable, Sendable {"]
for name in sorted(icons):
    parts = name.split('-')
    case = parts[0] + ''.join(p[:1].upper()+p[1:] for p in parts[1:])
    if case[0].isdigit(): case = "i" + case
    if case in real_reserved: case = f"`{case}`"
    lines.append(f'    case {case} = "{name}"')
lines.append("}")
open(swift,"w").write("\n".join(lines)+"\n")
