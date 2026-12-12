# Slipstream scenery models, built in Blender (free, run headless through the bpy module):
#   pip install bpy        (Blender as a Python module)
#   python3 tools/blender/build_models.py
# Soft "toy diorama" shapes: metaball blobs for foliage, subdivision surfaces and bevels for everything else,
# ambient occlusion (including the ground) baked into the vertex colours. Each model is written to
# native/models/<name>.bin, a tiny raw format the game reads directly (Models.gd):
#   int32 magic 0x534C4D31 ('SLM1'), int32 vertex count, int32 index count,
#   float32 positions[3n], float32 normals[3n], float32 colours[4n], int32 indices[m]   (Godot axes: Y up)
import bpy, bmesh, math, os, random, struct, sys
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "native", "models")
os.makedirs(OUT, exist_ok=True)

ALBEDO_K = 0.8   # the game's sun is bright: albedo a little under the palette so it shows as the palette on screen

def hexc(h, k=1.0):
    k *= ALBEDO_K
    h = h.lstrip("#")
    return (int(h[0:2], 16) / 255 * k, int(h[2:4], 16) / 255 * k, int(h[4:6], 16) / 255 * k, 1.0)

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)

def active(o):
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True); bpy.context.view_layer.objects.active = o

def paint(o, col, fn=None):
    """vertex colour per corner (fn(pos, normal) -> colour overrides)"""
    me = o.data
    if "Col" not in me.color_attributes: me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    ca = me.color_attributes["Col"]
    for poly in me.polygons:
        for li in poly.loop_indices:
            v = me.vertices[me.loops[li].vertex_index]
            ca.data[li].color = fn(v.co, poly.normal) if fn else col

def apply_all(o):
    active(o)
    for m in list(o.modifiers): bpy.ops.object.modifier_apply(modifier=m.name)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

def meta(name, balls, res=0.12, thresh=0.6):
    """metaball blob -> mesh. balls: [(x, y, z, radius, (sx, sy, sz))]"""
    mb = bpy.data.metaballs.new(name); mb.resolution = res; mb.render_resolution = res; mb.threshold = thresh
    ob = bpy.data.objects.new(name, mb); bpy.context.collection.objects.link(ob)
    for b in balls:
        e = mb.elements.new(); e.co = Vector(b[:3]); e.radius = b[3]
        if len(b) > 4:
            e.type = "ELLIPSOID"; e.size_x, e.size_y, e.size_z = b[4]
    bpy.context.view_layer.update()
    active(ob); bpy.ops.object.convert(target="MESH")
    o = bpy.context.view_layer.objects.active
    return o

def smooth(o, angle=60):
    me = o.data
    for p in me.polygons: p.use_smooth = True
    try: me.set_sharp_from_angle(angle=math.radians(angle))
    except Exception: pass

def subsurf(o, lv=1):
    m = o.modifiers.new("sub", "SUBSURF"); m.levels = lv; m.render_levels = lv

def bevel(o, w, seg=2):
    m = o.modifiers.new("bev", "BEVEL"); m.width = w; m.segments = seg; m.limit_method = "ANGLE"

def decimate(o, ratio):
    m = o.modifiers.new("dec", "DECIMATE"); m.ratio = ratio

def prim(kind, **kw):
    getattr(bpy.ops.mesh, "primitive_" + kind + "_add")(**kw)
    return bpy.context.view_layer.objects.active

def join(objs):
    for o in objs: apply_all(o)
    active(objs[0])
    for o in objs: o.select_set(True)
    bpy.ops.object.join()
    return bpy.context.view_layer.objects.active

def lathe(name, prof, seg=16):
    """profile [(r, z)] spun around Z"""
    me = bpy.data.meshes.new(name); bm = bmesh.new()
    rings = []
    for r, z in prof:
        ring = [bm.verts.new((r * math.cos(t * 2 * math.pi / seg), r * math.sin(t * 2 * math.pi / seg), z)) for t in range(seg)]
        rings.append(ring)
    for a, b in zip(rings, rings[1:]):
        for i in range(seg):
            j = (i + 1) % seg
            try: bm.faces.new((a[i], a[j], b[j], b[i]))
            except ValueError: pass
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(o)
    return o

# ---------------------------------------------------------------- AO bake + export
def bake_ao(o, strength=0.55, dist=1.6, rays=40, ground=True):
    me = o.data; me.calc_loop_triangles()
    bvh = BVHTree.FromObject(o, bpy.context.evaluated_depsgraph_get())
    ca = me.color_attributes["Col"]
    rnd = random.Random(5)
    dirs = []
    for k in range(rays):   # cosine-weighted hemisphere samples around +Z, rotated per normal
        u, v = rnd.random(), rnd.random(); r = math.sqrt(u); th = 2 * math.pi * v
        dirs.append(Vector((r * math.cos(th), r * math.sin(th), math.sqrt(max(0.0, 1 - u)))))
    cache = {}
    for poly in me.polygons:
        for li in poly.loop_indices:
            vi = me.loops[li].vertex_index
            n = me.loops[li].normal if hasattr(me.loops[li], "normal") else poly.normal
            key = (vi, round(n.x, 2), round(n.y, 2), round(n.z, 2))
            if key not in cache:
                p = me.vertices[vi].co + n * 0.01
                rot = n.to_track_quat("Z", "Y").to_matrix()
                occ = 0
                for d in dirs:
                    w = rot @ d
                    hit = bvh.ray_cast(p, w, dist)
                    if hit[0] is not None: occ += 1
                    elif ground and w.z < -1e-3 and (-p.z / w.z) < dist: occ += 1
                cache[key] = 1.0 - strength * occ / rays
            a = cache[key]
            c = ca.data[li].color
            ca.data[li].color = (c[0] * a, c[1] * a, c[2] * a, 1.0)

def export(o, name):
    apply_all(o)
    me = o.data
    me.calc_loop_triangles()
    ca = me.color_attributes["Col"]
    verts = {}; P = []; N = []; C = []; I = []
    for tri in me.loop_triangles:
        ids = []
        for li in tri.loops:
            lp = me.loops[li]; v = me.vertices[lp.vertex_index].co
            n = tri.split_normals[list(tri.loops).index(li)] if tri.use_smooth else tri.normal
            c = ca.data[li].color
            gp = (round(v.x, 5), round(v.z, 5), round(-v.y, 5)); gn = (round(n[0], 3), round(n[2], 3), round(-n[1], 3))
            gc = (round(c[0], 3), round(c[1], 3), round(c[2], 3), 1.0)
            key = gp + gn + gc
            if key not in verts:
                verts[key] = len(P); P.append(gp); N.append(gn); C.append(gc)
            ids.append(verts[key])
        # Godot: clockwise front faces
        I += [ids[0], ids[2], ids[1]]
    with open(os.path.join(OUT, name + ".bin"), "wb") as f:
        f.write(struct.pack("<iii", 0x534C4D31, len(P), len(I)))
        for p in P: f.write(struct.pack("<3f", *p))
        for n in N: f.write(struct.pack("<3f", *n))
        for c in C: f.write(struct.pack("<4f", *c))
        f.write(struct.pack("<%di" % len(I), *I))
    print("%-22s %5d verts %5d tris" % (name, len(P), len(I) // 3))

BUDGET = {"rock": 420, "boulder": 560, "pine": 520, "palm": 700, "tyres": 640, "cone": 360, "container": 700, "tree_fir": 380,
          "tree_round": 420, "bush": 480, "parasol": 360, "lamp": 300, "hay": 300}

def finish(o, name, ao=0.55, dist=1.6):
    apply_all(o)
    # phones draw hundreds of these: keep each within a triangle budget (collapse decimation keeps the shape)
    o.data.calc_loop_triangles(); nt = len(o.data.loop_triangles)
    bud = BUDGET.get(name, BUDGET.get(name.split("_")[0], 600))
    if nt > bud:
        decimate(o, bud / nt); apply_all(o)
        for p in o.data.polygons: p.use_smooth = True
    bake_ao(o, ao, dist)
    export(o, name)

# ---------------------------------------------------------------- the models
ROCK = {"desert": "c98e66", "alpine": "a9adb3", "forest": "8f927f", "coast": "b5ab9a", "isle": "b5ab9a", "default": "aaa497"}
BUSH = {"desert": "a3ad6a", "tropic": "5fae68", "isle": "62b06c", "default": "6fae62"}
PINE = {"alpine": "4f8a63", "forest": "4c7f5a", "default": "5a9468"}
LEAF = {"desert": "8fb06a", "default": "6fb36a"}

def rock(name, col, big=False, snow=False):
    reset()
    random.seed(hash(name) & 0xffff)
    o = prim("ico_sphere", subdivisions=3, radius=1.0)
    for v in o.data.vertices:
        d = 1.0 + (random.random() - 0.5) * 0.18 + 0.12 * math.sin(v.co.x * 3.1 + v.co.y * 2.3)
        v.co *= d
    o.scale = (1.35, 1.0, 0.75); o.location.z = 0.45
    parts = [o]
    o2 = prim("ico_sphere", subdivisions=2, radius=0.6); o2.scale = (1.2, 1.0, 0.8); o2.location = (0.95, -0.45, 0.25)
    parts.append(o2)
    if big:
        o3 = prim("ico_sphere", subdivisions=2, radius=0.5); o3.scale = (1.1, 1.0, 0.6); o3.location = (-1.0, 0.5, 0.15); parts.append(o3)
    o = join(parts); subsurf(o, 1); apply_all(o); smooth(o, 80)
    c = hexc(col)
    paint(o, c, (lambda p, n: hexc("f4f6fa") if (n.z > 0.55 and p.z > 0.55) else c) if snow else None)
    finish(o, name, 0.6, 1.4)

def bush(name, col, flowers=False):
    reset()
    o = meta(name, [(0, 0, 0.75, 0.95), (0.85, -0.3, 0.55, 0.75), (-0.55, -0.7, 0.5, 0.7), (-0.4, 0.6, 0.55, 0.65), (0.3, 0.55, 0.95, 0.6)], 0.14)
    smooth(o, 180); decimate(o, 0.45); apply_all(o); smooth(o, 180)
    c = hexc(col); light = hexc(col, 1.12)
    paint(o, c, lambda p, n: light if n.z > 0.5 else c)
    parts = [o]
    finish(o, name, 0.55, 1.2)

def scrub(name):
    reset()
    o = meta(name, [(0, 0, 0.3, 0.6, (1, 1, 0.6)), (0.6, -0.3, 0.22, 0.45, (1, 1, 0.6)), (-0.4, 0.4, 0.2, 0.4, (1, 1, 0.6))], 0.1)
    decimate(o, 0.5); apply_all(o); smooth(o, 180)
    paint(o, hexc("b3aa6a")); finish(o, name, 0.5, 1.0)

def tree_round(name):
    """scenery crown for the instanced trees (white: the instance colour tints it)"""
    reset()
    o = meta(name, [(0, 0, 0, 1.0), (0.75, 0.2, -0.25, 0.75), (-0.6, -0.5, -0.2, 0.72), (-0.3, 0.7, 0.1, 0.7), (0.35, -0.6, 0.35, 0.65), (0, 0, 0.6, 0.65)], 0.16)
    decimate(o, 0.4); apply_all(o); smooth(o, 180)
    paint(o, (1, 1, 1, 1), lambda p, n: (1.06, 1.06, 1.06, 1) if n.z > 0.45 else (1, 1, 1, 1))
    finish(o, name, 0.5, 1.4)

def fir(name, col=None, snow=False, trunk=True):
    reset()
    prof = [(0.0, 0.0), (1.0, 0.0), (1.08, 0.12), (0.95, 0.5), (0.7, 1.1), (0.42, 1.65), (0.2, 2.05), (0.0, 2.2)]
    tiers = []
    for k in range(3):
        s = 1.9 - k * 0.5; h = 2.2 - k * 0.3
        t = lathe("t%d" % k, [(r * s, z * h / 2.2) for r, z in prof], 14)
        t.location.z = 1.6 + k * 1.15 if trunk else (k * 1.15 - 2.2)
        tiers.append(t)
    o = join(tiers); subsurf(o, 1); apply_all(o); smooth(o, 70)
    c = hexc(col) if col else (1, 1, 1, 1)
    hi = (c[0] * 1.08, c[1] * 1.08, c[2] * 1.08, 1)
    paint(o, c, (lambda p, n: hexc("f4f6fa") if n.z > 0.35 and p.z > (5.0 if trunk else 0.6) else (hi if n.z > 0.4 else c)) if snow else (lambda p, n: hi if n.z > 0.4 else c))
    if trunk:
        tr = prim("cylinder", vertices=10, radius=0.24, depth=1.6, location=(0, 0, 0.8)); bevel(tr, 0.05, 2); apply_all(tr); smooth(tr, 60)
        paint(tr, hexc("a67a5b"))
        o = join([o, tr])
    finish(o, name, 0.5, 1.6)

def cypress(name):
    reset()
    o = meta(name, [(0, 0, 4.2, 1.0, (0.95, 0.95, 3.4)), (0, 0, 2.6, 0.8, (1, 1, 1.4))], 0.18)
    decimate(o, 0.5); apply_all(o); smooth(o, 180)
    paint(o, hexc("4f7d58"), lambda p, n: hexc("5c8c63") if n.z > 0.3 else hexc("4f7d58"))
    tr = prim("cylinder", vertices=8, radius=0.16, depth=1.2, location=(0, 0, 0.6)); paint(tr, hexc("a67a5b")); smooth(tr, 60)
    o = join([o, tr]); finish(o, name, 0.45, 1.5)

def stonepine(name):
    reset()
    o = meta(name, [(0.2, 0, 7.0, 1.0, (3.2, 2.9, 0.95)), (0.7, 0.4, 7.6, 0.8, (2.2, 2.0, 0.75)), (-0.9, -0.6, 6.8, 0.7, (1.8, 1.6, 0.6))], 0.3)
    decimate(o, 0.4); apply_all(o); smooth(o, 180)
    paint(o, hexc("5f8f58"), lambda p, n: hexc("6e9e62") if n.z > 0.4 else hexc("557f50"))
    tr = prim("cylinder", vertices=10, radius=0.3, depth=6.6, location=(0.3, 0, 3.3)); tr.rotation_euler = (0, 0.09, 0)
    paint(tr, hexc("9a6e52")); smooth(tr, 60)
    o = join([o, tr]); finish(o, name, 0.45, 2.0)

def palm(name, leaf):
    reset()
    pts = [(0, 0, 0), (0.25, 0, 1.8), (0.7, 0, 3.6), (1.35, 0, 5.3), (2.0, 0, 6.6)]
    cu = bpy.data.curves.new(name, "CURVE"); cu.dimensions = "3D"; sp = cu.splines.new("POLY"); sp.points.add(len(pts) - 1)
    for i, p in enumerate(pts): sp.points[i].co = (*p, 1)
    cu.bevel_depth = 0.24; cu.bevel_resolution = 2; cu.resolution_u = 6
    tob = bpy.data.objects.new(name, cu); bpy.context.collection.objects.link(tob)
    active(tob); bpy.ops.object.convert(target="MESH"); trunk = bpy.context.view_layer.objects.active
    # taper the trunk toward the top
    for v in trunk.data.vertices:
        t = min(1.0, v.co.z / 6.6); c = Vector((pts[0][0] + (pts[-1][0] - pts[0][0]) * t * t, 0, v.co.z))
        v.co = c + (v.co - c) * (1.15 - 0.4 * t)
    smooth(trunk, 70); paint(trunk, hexc("b88d63"), lambda p, n: hexc("a77d55") if int(p.z * 3.2) % 2 else hexc("b88d63"))
    parts = [trunk]
    top = Vector(pts[-1])
    for k in range(7):
        a = k * 2 * math.pi / 7 + 0.3; d = Vector((math.cos(a), math.sin(a), 0))
        # a leaf: a curved, tapering, slightly thickened strip
        me = bpy.data.meshes.new("leaf"); bm = bmesh.new(); rows = []
        for i in range(7):
            t = i / 6; w = 0.42 * math.sin(math.pi * min(1.0, t * 1.15 + 0.05)) + 0.04
            c = top + d * (3.0 * t) + Vector((0, 0, 0.6 * math.sin(t * math.pi * 0.9) - 0.9 * t * t))
            side = d.cross(Vector((0, 0, 1))).normalized() * w
            rows.append((bm.verts.new(c - side), bm.verts.new(c + Vector((0, 0, 0.06)) ), bm.verts.new(c + side)))
        for r0, r1 in zip(rows, rows[1:]):
            bm.faces.new((r0[0], r1[0], r1[1], r0[1])); bm.faces.new((r0[1], r1[1], r1[2], r0[2]))
        bm.to_mesh(me); bm.free()
        lo = bpy.data.objects.new("leaf", me); bpy.context.collection.objects.link(lo)
        so = lo.modifiers.new("sol", "SOLIDIFY"); so.thickness = 0.05
        subsurf(lo, 1)
        apply_all(lo); smooth(lo, 70)
        lc = hexc(leaf, 0.94 + (k % 3) * 0.05)
        paint(lo, lc, lambda p, n, lc=lc: (lc[0] * 1.1, lc[1] * 1.1, lc[2] * 1.1, 1) if n.z > 0.3 else lc)
        parts.append(lo)
    for k in range(3):
        co = prim("uv_sphere", segments=10, ring_count=6, radius=0.2, location=(top.x + math.cos(k * 2.1) * 0.25, math.sin(k * 2.1) * 0.25, top.z - 0.25))
        smooth(co, 80); paint(co, hexc("7a5a3e")); parts.append(co)
    o = join(parts); finish(o, name, 0.5, 1.6)

def cactus(name):
    reset()
    o = meta(name, [(0, 0, 1.5, 0.42, (0.85, 0.85, 3.6)), (-0.75, 0, 1.2, 0.26, (1.4, 0.8, 0.8)), (-0.75, 0, 1.6, 0.26, (0.85, 0.85, 1.7)),
                    (0.75, 0, 1.7, 0.24, (1.4, 0.8, 0.8)), (0.75, 0, 2.05, 0.24, (0.85, 0.85, 1.4))], 0.09, 0.55)
    decimate(o, 0.5); apply_all(o); smooth(o, 180)
    paint(o, hexc("6fa96d"), lambda p, n: hexc("7fb87a") if n.z > 0.4 else hexc("6fa96d"))
    fl = prim("uv_sphere", segments=10, ring_count=6, radius=0.13, location=(0.08, 0.05, 3.25)); paint(fl, hexc("e8a3a8")); smooth(fl, 80)
    o = join([o, fl]); finish(o, name, 0.45, 1.2)

def hay(name):
    reset()
    o = prim("cylinder", vertices=24, radius=0.75, depth=1.2, location=(0, 0, 0.75)); o.rotation_euler = (math.pi / 2, 0, 0)
    bevel(o, 0.22, 4); apply_all(o); smooth(o, 50)
    paint(o, hexc("e2c27a"), lambda p, n: hexc("d4b26a") if abs(n.y) > 0.8 else hexc("e2c27a"))
    finish(o, name, 0.5, 1.2)

def tyres(name):
    reset()
    parts = []
    for sx, sy in [(0, 0), (0.82, -0.1), (0.4, 0.72)]:
        for k in range(4):
            t = prim("torus", major_radius=0.3, minor_radius=0.12, major_segments=16, minor_segments=8, location=(sx, sy, 0.13 + k * 0.25))
            smooth(t, 80); paint(t, hexc("3a3844") if k < 3 else hexc("f6f0e4")); parts.append(t)
    o = join(parts); finish(o, name, 0.6, 0.8)

def container(name):
    reset()
    b = prim("cube", size=1.0, location=(0, 0, 1.295)); b.scale = (6.06, 2.44, 2.59); bevel(b, 0.12, 3); apply_all(b); smooth(b, 40)
    paint(b, (0.95, 0.95, 0.95, 1))
    parts = [b]
    for k in range(9):
        r = prim("cube", size=1.0, location=(-2.6 + k * 0.65, 0, 1.29)); r.scale = (0.16, 2.56, 2.3); bevel(r, 0.05, 2); apply_all(r); smooth(r, 40)
        paint(r, (0.84, 0.84, 0.84, 1)); parts.append(r)
    o = join(parts); finish(o, name, 0.45, 1.5)

def parasol(name, col):
    reset()
    pole = prim("cylinder", vertices=8, radius=0.04, depth=2.2, location=(0, 0, 1.1)); paint(pole, hexc("f6f0e4")); smooth(pole, 60)
    can = lathe("can", [(0.0, 0.55), (0.5, 0.48), (1.0, 0.3), (1.5, 0.0), (1.52, -0.05)], 16)
    can.location.z = 2.1; subsurf(can, 1); apply_all(can); smooth(can, 80)
    c1 = hexc(col); c2 = hexc("f6f0e4")
    paint(can, c1, lambda p, n: c1 if int((math.atan2(p.y, p.x) + math.pi) / (2 * math.pi) * 8) % 2 == 0 else c2)
    o = join([pole, can]); finish(o, name, 0.4, 1.2)

def cone(name):
    reset()
    parts = []
    for sx, sy in [(0, 0), (0.7, -0.35), (-0.4, -0.6)]:
        base = prim("cube", size=1.0, location=(sx, sy, 0.03)); base.scale = (0.5, 0.5, 0.06); bevel(base, 0.03, 2); apply_all(base); paint(base, hexc("3a3844"))
        c = lathe("c", [(0.2, 0.0), (0.18, 0.1), (0.07, 0.68), (0.03, 0.74), (0.0, 0.75)], 12); c.location = (sx, sy, 0.05)
        subsurf(c, 1); apply_all(c); smooth(c, 70)
        paint(c, hexc("f0915f"), lambda p, n: hexc("f6f0e4") if 0.38 < p.z < 0.5 else hexc("f0915f"))
        parts += [base, c]
    o = join(parts); finish(o, name, 0.5, 0.6)

def lamp(name):
    reset()
    pole = prim("cylinder", vertices=10, radius=0.12, depth=7.0, location=(0, 0, 3.5)); bevel(pole, 0.03, 2); apply_all(pole); smooth(pole, 60)
    arm = prim("cube", size=1.0, location=(0.85, 0, 6.95)); arm.scale = (1.8, 0.14, 0.14); bevel(arm, 0.05, 2); apply_all(arm)
    head = prim("cube", size=1.0, location=(1.6, 0, 6.82)); head.scale = (0.7, 0.36, 0.18); bevel(head, 0.07, 3); apply_all(head)
    paint(pole, hexc("7d7a88")); paint(arm, hexc("7d7a88")); paint(head, hexc("f6f0e4"))
    o = join([pole, arm, head]); smooth(o, 50); finish(o, name, 0.35, 1.0)

def main():
    for b, c in ROCK.items():
        rock("rock_" + b, c, False, b == "alpine"); rock("boulder_" + b, c, True, b == "alpine")
    for b, c in BUSH.items(): bush("bush_" + b, c)
    for b, c in PINE.items(): fir("pine_" + b, c, b == "alpine")
    for b, c in LEAF.items(): palm("palm_" + b, c)
    for b, c in {"coast": "8fbede", "default": "e0786c"}.items(): parasol("parasol_" + b, c)
    scrub("scrub"); cactus("cactus"); cypress("cypress"); stonepine("stonepine"); hay("hay"); tyres("tyres"); container("container"); cone("cone"); lamp("lamp")
    tree_round("tree_round"); fir("tree_fir", None, False, False)

if __name__ == "__main__":
    main()
