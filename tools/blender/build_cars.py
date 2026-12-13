# Slipstream cars, modelled in Blender (free, headless bpy):   python3 tools/blender/build_cars.py
# One clean subdivision-surface shell per car: the glasshouse is part of the same surface (windows are faces of
# it, so they sit flush), the bonnet and bumpers are cut out of that shell (so they meet it exactly), wheel
# arches are cut and their lips rounded, and the lamps, mirrors and wing are modelled pieces placed on the
# surface. Race numbers and the screen banner are shrink-wrapped onto the paint. Panel lines are drawn by the
# car shader (on the surface, never floating).
# Output per car id in native/models/car_<id>/: body.bin, <part>.bin, lamp_<key>.bin, decal.bin, banner.bin,
# meta.json (pivots and the lines the shader draws). Format SLM2: positions, normals, colours, UV (roughness,
# metalness), UV2 (kind: 0 generic, 1 paint, 2 glass, 3 windscreen), indices; Godot axes (Y up, Z = -Blender Y).
import bpy, bmesh, json, math, os, struct
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

SUBLV = 1
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "native", "models")

CARS = [  # id, length, width, wheelbase (from data.gd)
    ("kestrel", 4.1, 1.72, 2.56), ("vale", 4.3, 1.80, 2.6), ("strata", 4.6, 1.85, 2.75),
    ("halcyon", 4.6, 1.88, 2.7), ("apex", 4.5, 1.95, 2.65)]

def lin(h):
    h = h.lstrip("#"); c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple((v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4) for v in c) + (1.0,)

# material channels per kind tag (as Geo.TAG_RM): roughness, metalness, kind
TAG = {"p": (0.2, 0.1, 1), "t": (0.55, 0.0, 0), "g": (0.04, 0.35, 2), "w": (0.04, 0.35, 3), "c": (0.16, 1.0, 0), "r": (0.88, 0.0, 0)}
WHITE = (1, 1, 1, 1); GLASS = (0.106, 0.149, 0.192, 1); TRIM = (0.2, 0.19, 0.23, 1); LENS_F = (1, 1, 1, 1)
TAIL = lin("d8121c")

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)

def active(o):
    bpy.ops.object.select_all(action="DESELECT"); o.select_set(True); bpy.context.view_layer.objects.active = o

def apply_all(o):
    active(o)
    for m in list(o.modifiers): bpy.ops.object.modifier_apply(modifier=m.name)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

def smooth(o, ang=180):
    for p in o.data.polygons: p.use_smooth = True
    try: o.data.set_sharp_from_angle(angle=math.radians(ang))
    except Exception: pass

def set_tag(o, tag, col):
    """per-face tag and colour, stored in face attributes (survive modifiers)"""
    me = o.data
    if "tag" not in me.attributes: me.attributes.new("tag", "INT", "FACE")
    if "col" not in me.color_attributes: me.color_attributes.new("col", "FLOAT_COLOR", "CORNER")
    t = me.attributes["tag"]; c = me.color_attributes["col"]
    for p in me.polygons:
        t.data[p.index].value = "ptgwcr".index(tag)
        for li in p.loop_indices: c.data[li].color = col

def export(o, path, pivot=(0, 0, 0), uv_from=None):
    """write SLM2; pivot in Godot coords is subtracted"""
    apply_all(o)
    me = o.data; me.calc_loop_triangles()
    tg = me.attributes.get("tag"); cl = me.color_attributes.get("col"); uvl = me.uv_layers.active if uv_from else None
    P = []; N = []; C = []; U = []; U2 = []; I = []; seen = {}
    for tri in me.loop_triangles:
        ids = []
        fi = tri.polygon_index
        tag = "ptgwcr"[tg.data[fi].value] if tg else "p"
        rm = TAG[tag]
        for k, li in enumerate(tri.loops):
            col = tuple(cl.data[li].color) if cl else WHITE
            v = me.vertices[me.loops[li].vertex_index].co
            n = tri.split_normals[k] if tri.use_smooth else tri.normal
            gp = (round(v.x - pivot[0], 5), round(v.z - pivot[1], 5), round(-v.y - pivot[2], 5))
            gn = (round(n[0], 3), round(n[2], 3), round(-n[1], 3))
            uv = (rm[0], rm[1]) if not uvl else tuple(uvl.data[li].uv)
            if uvl: uv = (round(uv[0], 4), round(1.0 - uv[1], 4))
            key = gp + gn + tuple(round(x, 3) for x in col[:3]) + uv + (rm[2],)
            if key not in seen:
                seen[key] = len(P); P.append(gp); N.append(gn); C.append(col); U.append(uv); U2.append((float(rm[2]), 0.0))
            ids.append(seen[key])
        I += [ids[0], ids[2], ids[1]]
    with open(path, "wb") as f:
        f.write(struct.pack("<iii", 0x534C4D32, len(P), len(I)))
        for a in P: f.write(struct.pack("<3f", *a))
        for a in N: f.write(struct.pack("<3f", *a))
        for a in C: f.write(struct.pack("<4f", *a))
        for a in U: f.write(struct.pack("<2f", *a))
        for a in U2: f.write(struct.pack("<2f", *a))
        f.write(struct.pack("<%di" % len(I), *I))
    return len(I) // 3

def g2b(x, y, z):   # Godot -> Blender
    return Vector((x, -z, y))

# ------------------------------------------------------------------------------------------------ the shell
def build(cid, length, width, wb):
    reset()
    L2 = length / 2; W2 = width / 2; a = wb * 0.53; b = wb * 0.47; r = 0.34; rA = r + 0.06
    xws = a - 0.6; xA = xws - 0.58; xC = -b + 0.5; xrw = -b - 0.05; xB = (xA + xC) / 2 + 0.21
    yb = 0.22; yS = 0.74; yRoof = 1.37; yBelt = 0.93; yWt = 1.29
    def deck(x):   # top line: bonnet (a touch lower at the nose), boot
        if x > xws: return 0.9 - 0.11 * ((x - xws) / (L2 - xws)) ** 1.6
        if x < xrw: return 0.89 - 0.07 * ((xrw - x) / (xrw + L2)) ** 1.4
        return 0.9
    def cabin(x):  # 0 off the cabin, 1 under the roof, ramps over the screens
        if x >= xws or x <= xrw: return 0.0
        if x > xA: return (xws - x) / (xws - xA)
        if x < xC: return (x - xrw) / (xC - xrw)
        return 1.0
    def tuck(x):   # plan view: the corners roll in
        e = 0.0
        if x > L2 - 0.45: e = (x - (L2 - 0.45)) / 0.45
        if x < -L2 + 0.5: e = (-L2 + 0.5 - x) / 0.5
        return 0.16 * e * e
    def ring(x, endk=1.0):
        w = W2 - tuck(x); yt = deck(x); c = cabin(x); cr = 0.03
        lerp = lambda p, q: (p[0] + (q[0] - p[0]) * c, p[1] + (q[1] - p[1]) * c)
        pts = [(0.0, yb), (w - 0.25, yb), (w - 0.05, yb + 0.05), (w + 0.01, 0.38), (w + 0.03, 0.56), (w + 0.01, yS), (w - 0.08, yt + 0.01)]
        cab = [(W2 - 0.11, yBelt), (W2 - 0.2, yWt), (W2 - 0.27, yRoof - 0.02), (0.0, yRoof + 0.035)]
        dk = [(w - 0.26, yt + cr * 0.4), (w * 0.56, yt + cr * 0.7), (w * 0.28, yt + cr * 0.92), (0.0, yt + cr)]
        pts += [lerp(dk[i], cab[i]) for i in range(4)]
        if endk != 1.0:  # the end ring: drawn in toward the middle, so the nose/tail rolls round
            pts = [(p[0] * endk, 0.55 + (p[1] - 0.55) * (0.35 + 0.65 * endk)) for p in pts]
        return pts
    keyx = [L2 - 0.05, L2 - 0.16, L2 - 0.36, xws, xA, xB + 0.055, xB - 0.055, xC, xrw, -L2 + 0.36, -L2 + 0.16, -L2 + 0.05]
    extra = []
    ks = sorted(keyx, reverse=True)
    for p, q in zip(ks, ks[1:]):   # fill long gaps so the subdivision keeps the shape (about every 0.3 m)
        n = int((p - q) / 0.3)
        for k in range(1, n + 1): extra.append(p - (p - q) * k / (n + 1))
    st = sorted(set(round(v, 3) for v in keyx + extra), reverse=True)
    rings = [[(L2 + 0.015, p) for p in ring(L2, 0.55)]] + [[(x, p) for p in ring(x)] for x in st] + [[(-L2 - 0.015, p) for p in ring(-L2, 0.55)]]
    xs = [L2 + 0.015] + st + [-L2 - 0.015]
    NP = len(rings[0])
    bm = bmesh.new(); V = []
    for rg in rings:
        row = []
        for x, (lat, h) in rg: row.append(bm.verts.new((x, lat, h)))
        for x, (lat, h) in reversed(rg[1:-1]): row.append(bm.verts.new((x, -lat, h)))
        V.append(row)
    M = len(V[0])   # verts per ring (closed loop: 0 .. NP-1 one side, then back down the other)
    # which group each face belongs to: 0 body, 1 side glass, 2 windscreen, 3 rear screen, 4 bonnet, 5 bumperF, 6 bumperR
    def seg_of(j):  # ring segment index on the half (0 = bottom .. NP-2 = top)
        return j if j < NP - 1 else (M - 1 - j) - 1 + 1 - 1 if False else None
    faces = []
    for i in range(len(V) - 1):
        x0, x1 = xs[i], xs[i + 1]; xm = (x0 + x1) / 2
        for j in range(M):
            k = (j + 1) % M
            f = bm.faces.new((V[i][j], V[i][k], V[i + 1][k], V[i + 1][j]))
            # half-ring segment (mirror: the far half runs back down)
            sj = j if j < NP - 1 else (2 * (NP - 1) - j - 1)
            g = 0
            if 6 <= sj <= 9 and x0 <= L2 - 0.2 + 1e-3 and xm > xws: g = 4                       # bonnet: the top in front of the screen
            if sj <= 4 and xm > L2 - 0.36: g = 5                                                  # front bumper
            if sj <= 4 and xm < -L2 + 0.36: g = 6                                                 # rear bumper
            if sj == 7 and cabin(xm) > 0.4 and not (xB - 0.055 < xm < xB + 0.055): g = 1          # side windows (into the screens' quarters)
            if sj >= 8 and xws > xm > xA: g = 2                                                   # windscreen
            if sj >= 8 and xC > xm > xrw: g = 3                                                   # rear screen
            f.material_index = g
    # close the ends
    for row, g in ((V[0], 5), (V[-1], 6)):
        f = bm.faces.new(row if g == 6 else list(reversed(row))); f.material_index = g
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    # creases keep the character lines through the subdivision: shoulder, belt, roof edge, the end faces and the
    # screens' edges - so it stays a car, not a bar of soap
    cl = bm.edges.layers.float.get("crease_edge") or bm.edges.layers.float.new("crease_edge")
    hj = {5: 0.35, 6: 0.55, 7: 0.75, 9: 0.7}
    for i in range(len(V) - 1):
        for j in range(M):
            sj = j if j < NP else 2 * (NP - 1) - j
            if sj in hj:
                e = bm.edges.get((V[i][j], V[i + 1][j]))
                if e: e[cl] = hj[sj]
    for i, x in enumerate(xs):
        if i in (1, len(xs) - 2) or abs(x - xws) < 1e-3 or abs(x - xrw) < 1e-3:
            for j in range(M):
                sj = j if j < NP else 2 * (NP - 1) - j
                if i in (1, len(xs) - 2) or sj >= 7:
                    e = bm.edges.get((V[i][j], V[i][(j + 1) % M]))
                    if e: e[cl] = 0.6 if i in (1, len(xs) - 2) else 0.5
    me = bpy.data.meshes.new(cid); bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new(cid, me); bpy.context.collection.objects.link(o)
    for i in range(7): me.materials.append(bpy.data.materials.new("m%d" % i))
    # a crisp belt line along the cabin: crease the edges between glass and paint a little
    sub = o.modifiers.new("sub", "SUBSURF"); sub.levels = SUBLV; sub.render_levels = SUBLV
    apply_all(o)
    # wheel arches: cut from the shell, lips rounded
    for ax in (a, -b):
        for s in (1, -1):
            bpy.ops.mesh.primitive_cylinder_add(vertices=40, radius=rA, depth=0.62, location=(ax, s * (W2 + 0.05), r), rotation=(math.pi / 2, 0, 0))
            cy = bpy.context.view_layer.objects.active
            bo = o.modifiers.new("arch", "BOOLEAN"); bo.object = cy; bo.operation = "DIFFERENCE"; bo.solver = "EXACT"
            apply_all(o); bpy.data.objects.remove(cy)
    bev = o.modifiers.new("bev", "BEVEL"); bev.width = 0.018; bev.segments = 3; bev.limit_method = "ANGLE"; bev.angle_limit = math.radians(50)
    apply_all(o)
    smooth(o, 180)
    # grille: a dark soft panel in the middle of the nose, and the rear valance below the tail lamps
    grille = lambda p: False
    # tags and colours from the face groups
    tagd = {0: ("p", WHITE), 1: ("g", GLASS), 2: ("w", GLASS), 3: ("g", GLASS), 4: ("p", WHITE), 5: ("p", WHITE), 6: ("p", WHITE)}
    me = o.data
    me.attributes.new("tag", "INT", "FACE"); me.color_attributes.new("col", "FLOAT_COLOR", "CORNER")
    for p in me.polygons:
        t, c = tagd.get(p.material_index, ("p", WHITE))
        # the arch cut faces (inner wheel wells) read as dark liner
        if grille(p): t, c = "t", TRIM
        if p.material_index == 0 and abs(p.normal.y) < 0.2 and p.center.z < r + rA + 0.02 and min(abs(p.center.x - a), abs(p.center.x + b)) < rA + 0.02 and abs(p.center.y) > W2 - 0.4 and p.center.z > 0.25 and abs(p.normal.z) + abs(p.normal.x) > 0.6:
            t, c = "r", (0.06, 0.06, 0.07, 1)
        me.attributes["tag"].data[p.index].value = "ptgwcr".index(t)
        for li in p.loop_indices: me.color_attributes["col"].data[li].color = c
    bvh = BVHTree.FromObject(o, bpy.context.evaluated_depsgraph_get())
    def surf(org, d):   # hit point on the shell along a ray
        h = bvh.ray_cast(Vector(org), Vector(d).normalized(), 5.0)
        return h[0], h[1]
    out = os.path.join(ROOT, "car_" + cid); os.makedirs(out, exist_ok=True)
    meta = {"pivots": {}, "lines": {}}
    # separate the cut parts
    active(o); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="DESELECT"); bpy.ops.object.mode_set(mode="OBJECT")
    parts = {}
    for g, key in ((4, "bonnet"), (5, "bumperF"), (6, "bumperR")):
        active(o); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="DESELECT")
        o.active_material_index = g; bpy.ops.object.material_slot_select(); bpy.ops.mesh.separate(type="SELECTED"); bpy.ops.object.mode_set(mode="OBJECT")
        parts[key] = [x for x in bpy.context.selected_objects if x != o][0]
    hit, nrm = surf((L2 + 1.0, 0, 0.5), (-1, 0, 0))
    if hit is not None:
        bpy.ops.mesh.primitive_cube_add(size=1, location=hit - Vector((0.012, 0, 0))); gr = bpy.context.view_layer.objects.active
        gr.scale = (0.05, W2 * 0.8, 0.11); bv = gr.modifiers.new("b", "BEVEL"); bv.width = 0.04; bv.segments = 4; apply_all(gr)
        set_tag(gr, "t", TRIM); smooth(gr, 40)
        bf = parts["bumperF"]; active(bf); gr.select_set(True); bpy.ops.object.join(); parts["bumperF"] = bpy.context.view_layer.objects.active
    piv = {"bonnet": (xws + 0.03, deck(xws + 0.03) + 0.01, 0.0), "bumperF": (L2, 0.34, 0.0), "bumperR": (-L2, 0.34, 0.0)}
    # ---- wing
    wy = deck(-L2 + 0.25) + 0.24
    bpy.ops.mesh.primitive_cube_add(size=1, location=(-L2 + 0.2, 0, wy)); w = bpy.context.view_layer.objects.active
    w.scale = (0.34, W2 * 1.86, 0.05); w.rotation_euler = (0, math.radians(9), 0)
    bv = w.modifiers.new("b", "BEVEL"); bv.width = 0.022; bv.segments = 3
    ss = w.modifiers.new("s", "SUBSURF"); ss.levels = 1; apply_all(w)
    stands = [w]
    for s in (1, -1):
        bpy.ops.mesh.primitive_cube_add(size=1, location=(-L2 + 0.24, s * W2 * 0.55, (wy + deck(-L2 + 0.24)) / 2)); sd = bpy.context.view_layer.objects.active
        sd.scale = (0.12, 0.035, wy - deck(-L2 + 0.24)); bv = sd.modifiers.new("b", "BEVEL"); bv.width = 0.012; bv.segments = 2; apply_all(sd); stands.append(sd)
        bpy.ops.mesh.primitive_cube_add(size=1, location=(-L2 + 0.2, s * W2 * 0.93, wy + 0.03)); ep = bpy.context.view_layer.objects.active
        ep.scale = (0.38, 0.025, 0.17); bv = ep.modifiers.new("b", "BEVEL"); bv.width = 0.01; bv.segments = 2; apply_all(ep); stands.append(ep)
    for x in stands: set_tag(x, "p", WHITE); smooth(x, 40)
    active(stands[0])
    for x in stands: x.select_set(True)
    bpy.ops.object.join(); parts["spoiler"] = bpy.context.view_layer.objects.active
    piv["spoiler"] = (-L2 + 0.21, wy - 0.12, 0.0)
    # ---- mirrors: a rounded housing on a short arm at the front corner of the door glass
    for s, key in ((1, "mirrorR"), (-1, "mirrorL")):   # Blender +y is Godot -z: mirrorL sits at Godot -z = Blender +y
        sy = -s
        mx = xA - 0.1; mh = yBelt + 0.06
        hit, _ = surf((mx, sy * (W2 + 0.5), mh), (0, -sy, 0))
        my = hit.y if hit else sy * (W2 - 0.11)
        bpy.ops.mesh.primitive_cube_add(size=1, location=(mx, my + sy * 0.1, mh + 0.01)); hs = bpy.context.view_layer.objects.active
        hs.scale = (0.16, 0.13, 0.1); bv = hs.modifiers.new("b", "BEVEL"); bv.width = 0.035; bv.segments = 3; apply_all(hs)
        bpy.ops.mesh.primitive_cube_add(size=1, location=(mx + 0.01, my + sy * 0.03, mh - 0.01)); arm = bpy.context.view_layer.objects.active
        arm.scale = (0.08, 0.07, 0.035); bv = arm.modifiers.new("b", "BEVEL"); bv.width = 0.012; bv.segments = 2; apply_all(arm)
        set_tag(hs, "p", WHITE); set_tag(arm, "t", TRIM); smooth(hs, 40); smooth(arm, 40)
        bpy.ops.mesh.primitive_cube_add(size=1, location=(mx - 0.081, my + sy * 0.1, mh + 0.01)); gl = bpy.context.view_layer.objects.active
        gl.scale = (0.01, 0.1, 0.065); bv = gl.modifiers.new("b", "BEVEL"); bv.width = 0.02; bv.segments = 2; apply_all(gl); set_tag(gl, "c", lin("8fa2b4"))
        active(hs); arm.select_set(True); gl.select_set(True); bpy.ops.object.join(); parts[key] = bpy.context.view_layer.objects.active
        piv[key] = (mx, mh, -(my))
    # ---- headlamps: one big round lamp each side, set into the nose with a soft bezel (part) and a domed lens (lamp)
    lamps = {}
    for s, key in ((-1, "lightFL"), (1, "lightFR")):   # Godot z
        lz = s * W2 * 0.6; lh = 0.63
        hit, nrm = surf((L2 + 1.0, -lz, lh), (-1, 0, 0))
        if hit is None: hit, nrm = Vector((L2, -lz, lh)), Vector((1, 0, 0))
        rot = nrm.to_track_quat("Z", "Y").to_euler()
        bpy.ops.mesh.primitive_torus_add(major_radius=0.12, minor_radius=0.024, major_segments=24, minor_segments=8, location=hit + nrm * 0.004, rotation=rot)
        bz = bpy.context.view_layer.objects.active; apply_all(bz); set_tag(bz, "t", TRIM); smooth(bz)
        bpy.ops.mesh.primitive_cylinder_add(vertices=24, radius=0.115, depth=0.03, location=hit - nrm * 0.004, rotation=rot)
        bowl = bpy.context.view_layer.objects.active; apply_all(bowl); set_tag(bowl, "c", lin("c9c6cf")); smooth(bowl, 40)
        active(bz); bowl.select_set(True); bpy.ops.object.join(); parts[key] = bpy.context.view_layer.objects.active
        bpy.ops.mesh.primitive_uv_sphere_add(segments=20, ring_count=8, radius=0.108, location=hit + nrm * 0.0, rotation=rot)
        ln = bpy.context.view_layer.objects.active; ln.scale = (1, 1, 0.28); apply_all(ln)
        bm2 = bmesh.new(); bm2.from_mesh(ln.data)
        loc = hit
        bmesh.ops.delete(bm2, geom=[v for v in bm2.verts if (v.co - loc).dot(nrm) < -0.001], context="VERTS"); bm2.to_mesh(ln.data); bm2.free()
        set_tag(ln, "t", LENS_F); smooth(ln)
        lamps[key] = ln
        piv[key] = (hit.x, hit.z, -hit.y)
    # ---- tail lamps: a soft rounded bar each side on the tail
    for s, key in ((-1, "lightRL"), (1, "lightRR")):
        lz = s * W2 * 0.52; lh = 0.67
        hit, nrm = surf((-L2 - 1.0, -lz, lh), (1, 0, 0))
        if hit is None: hit, nrm = Vector((-L2, -lz, lh)), Vector((-1, 0, 0))
        bpy.ops.mesh.primitive_cube_add(size=1, location=hit - nrm * 0.008); tl = bpy.context.view_layer.objects.active
        tl.scale = (0.05, W2 * 0.5, 0.1); tl.rotation_euler = nrm.to_track_quat("X", "Z").to_euler()
        bv = tl.modifiers.new("b", "BEVEL"); bv.width = 0.03; bv.segments = 3; apply_all(tl); set_tag(tl, "t", TAIL); smooth(tl, 40)
        lamps[key] = tl
        piv[key] = (hit.x - 0.005, hit.z, -hit.y)
    # ---- decals: door roundels and roof number shrink-wrapped onto the paint; screen banner onto the glass
    xFd = xws - 0.02; xBd = xB; xR = -b + rA + 0.17
    def grid(name, n, size, loc, rot, uvflip=False):
        bpy.ops.mesh.primitive_grid_add(x_subdivisions=n, y_subdivisions=n, size=1, location=loc, rotation=rot)
        gq = bpy.context.view_layer.objects.active; gq.scale = (size[0], size[1], 1); apply_all(gq)
        return gq
    def wrap(gq, target, off):
        sw = gq.modifiers.new("w", "SHRINKWRAP"); sw.target = target; sw.wrap_method = "NEAREST_SURFACEPOINT"; sw.offset = off; sw.wrap_mode = "OUTSIDE_SURFACE"
        apply_all(gq)
    dec = []
    for s in (1, -1):   # Blender y side
        g = grid("rd", 6, (0.4, 0.4), ((xFd + xBd) / 2, s * (W2 + 0.2), 0.66), (math.pi / 2 * (-s), 0, 0))
        if s > 0:   # the far side: the grid faces the other way, so its v runs upside down
            for l in g.data.uv_layers.active.data: l.uv = (1.0 - l.uv.x, 1.0 - l.uv.y)
        wrap(g, o, 0.004); dec.append(g)
    g = grid("rn", 8, (0.78, 0.78), ((xA + xC) / 2 - 0.02, 0, yRoof + 0.3), (0, 0, 0)); wrap(g, o, 0.004); dec.append(g)
    for x in dec: set_tag(x, "t", WHITE)
    active(dec[0])
    for x in dec: x.select_set(True)
    bpy.ops.object.join(); decal = bpy.context.view_layer.objects.active
    # banner: a strip across the top of the windscreen
    xm = xA + (xws - xA) * 0.12
    g = grid("bn", 8, (0.16, (W2 - 0.3) * 2), (xm + 0.02, 0, yRoof + 0.2), (0, 0, 0)); wrap(g, o, 0.004)
    for l in g.data.uv_layers.active.data: l.uv = (l.uv.y, l.uv.x)
    set_tag(g, "t", WHITE); banner = g
    # ---- the lines the shader draws (Godot coords)
    meta["lines"] = {"doors": [xFd, xBd, xR, yBelt - 0.02], "bonnet": [xws + 0.0, L2 - 0.2, W2 - 0.12], "boot": [xrw, -L2 + 0.2, W2 - 0.12],
                     "bumpers": [L2 - 0.36, -L2 + 0.36, 0.58], "sill": 0.3}
    meta["dims"] = {"L2": L2, "W2": W2, "a": a, "b": b, "r": r, "rA": rA, "xws": xws, "xA": xA, "xC": xC, "xrw": xrw, "yRoof": yRoof, "yBelt": yBelt}
    # ---- write it all
    def budget(ob, n):
        ob.data.calc_loop_triangles(); t = len(ob.data.loop_triangles)
        if t > n:
            d = ob.modifiers.new("d", "DECIMATE"); d.ratio = n / t; apply_all(ob)
            for p in ob.data.polygons: p.use_smooth = True
    for k, p in parts.items(): budget(p, 700 if k in ("bonnet", "bumperF", "bumperR", "spoiler") else 300)
    tri = {"body": export(o, os.path.join(out, "body.bin"))}
    for k, p in parts.items(): tri[k] = export(p, os.path.join(out, k + ".bin"), piv[k])
    for k, p in lamps.items(): tri["lamp_" + k] = export(p, os.path.join(out, "lamp_" + k + ".bin"), piv[k])
    tri["decal"] = export(decal, os.path.join(out, "decal.bin"), (0, 0, 0), True)
    tri["banner"] = export(banner, os.path.join(out, "banner.bin"), (0, 0, 0), True)
    meta["pivots"] = {k: list(v) for k, v in piv.items()}
    with open(os.path.join(out, "meta.json"), "w") as f: json.dump(meta, f, indent=1)
    print(cid, tri)

if __name__ == "__main__":
    import sys
    only = sys.argv[1:] or [c[0] for c in CARS]
    for c in CARS:
        if c[0] in only: build(*c)
