#!/usr/bin/env python3
"""Parse a .glb, dump its glTF material/texture/image tables so we can see
whether 'flat' materials actually reference textures that Godot dropped."""
import json, struct, sys

path = sys.argv[1] if len(sys.argv) > 1 else "assets/models/porsche_992_gt3_r.glb"

with open(path, "rb") as f:
    magic, version, length = struct.unpack("<III", f.read(12))
    assert magic == 0x46546C67, "not a GLB"
    # first chunk = JSON
    clen, ctype = struct.unpack("<II", f.read(8))
    assert ctype == 0x4E4F534A, "first chunk not JSON"
    gltf = json.loads(f.read(clen))

images = gltf.get("images", [])
textures = gltf.get("textures", [])
materials = gltf.get("materials", [])

print(f"images={len(images)} textures={len(textures)} materials={len(materials)}")
print("\n=== IMAGES ===")
for i, im in enumerate(images):
    print(f"[{i}] name={im.get('name','?')!r} uri={im.get('uri','<embedded>')!r} mime={im.get('mimeType','?')} bv={im.get('bufferView','-')}")

def tex_img(ti):
    if ti is None: return None
    src = textures[ti].get("source")
    return f"tex{ti}->img{src}({images[src].get('name','?') if src is not None and src < len(images) else '?'})"

print("\n=== MATERIALS ===")
for i, m in enumerate(materials):
    name = m.get("name", "?")
    pbr = m.get("pbrMetallicRoughness", {})
    bct = pbr.get("baseColorTexture", {})
    bcf = pbr.get("baseColorFactor")
    mrt = pbr.get("metallicRoughnessTexture", {})
    nrm = m.get("normalTexture", {})
    ext = list(m.get("extensions", {}).keys())
    print(f"[{i}] {name!r}")
    print(f"      baseColorTexture = {tex_img(bct.get('index'))}  factor={bcf}")
    print(f"      metalRoughTex    = {tex_img(mrt.get('index'))}  normalTex={tex_img(nrm.get('index'))}")
    if ext:
        print(f"      extensions       = {ext}")

print("\n=== glTF extensions used ===")
print("used:", gltf.get("extensionsUsed"))
print("required:", gltf.get("extensionsRequired"))
