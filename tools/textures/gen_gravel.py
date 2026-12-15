# tileable gravel-trap texture: packed pebbles lit from above, sand between, raked furrows and soft blotches
import numpy as np, cv2
S = 1024; rng = np.random.default_rng(12)
H = np.zeros((S, S), np.float32)            # pebble height
A = np.zeros((S, S, 3), np.float32)         # albedo (BGR)
sand = np.array([160, 196, 222], np.float32) / 255   # pale sand (BGR)
A[:] = sand * 0.9
yy, xx = np.mgrid[0:S, 0:S]
pal = np.array([[168, 196, 222], [140, 170, 199], [182, 205, 226], [126, 150, 176], [196, 214, 230], [150, 160, 172], [118, 138, 160]], np.float32) / 255
n = 26000
for k in range(n):
    cx, cy = rng.uniform(0, S, 2); r = rng.uniform(2.6, 6.5); e = rng.uniform(0.6, 1.0); th = rng.uniform(0, np.pi)
    col = pal[rng.integers(len(pal))] * rng.uniform(0.9, 1.08)
    R = int(r + 2)
    x0, x1, y0, y1 = int(cx) - R, int(cx) + R + 1, int(cy) - R, int(cy) + R + 1
    gx, gy = np.meshgrid(np.arange(x0, x1), np.arange(y0, y1))
    dx = gx - cx; dy = gy - cy
    u = (dx * np.cos(th) + dy * np.sin(th)) / r; v = (-dx * np.sin(th) + dy * np.cos(th)) / (r * e)
    d2 = u * u + v * v; m = d2 < 1
    h = np.sqrt(np.clip(1 - d2, 0, 1)) * r * 0.75 + 0.3
    ix = gx % S; iy = gy % S
    sel = m & (h > H[iy, ix])
    H[iy[sel], ix[sel]] = h[sel]
    A[iy[sel], ix[sel]] = col
# light the pebbles from above-left (baked, so it reads on phones that light per vertex)
gx = (np.roll(H, -1, 1) - np.roll(H, 1, 1)) * 0.5; gy = (np.roll(H, -1, 0) - np.roll(H, 1, 0)) * 0.5
nrm = np.dstack([-gx, -gy, np.ones_like(H) * 1.2]); nrm /= np.linalg.norm(nrm, axis=2, keepdims=True)
L = np.array([-0.5, -0.6, 0.62]); L /= np.linalg.norm(L)
lam = np.clip((nrm @ L), 0, 1)
ao = np.clip(cv2.GaussianBlur(H, (0, 0), 3) * 0.12, 0, 1)
shade = 0.5 + 0.62 * lam
gap = (H < 0.05).astype(np.float32)
shade = np.where(gap > 0, 0.78, shade)
# raked furrows along one axis (gravel traps are raked smooth): soft parallel bands every ~0.25 m (32 px)
rake = 1 + 0.06 * np.sin(yy / 32.0 * 2 * np.pi + 0.6 * np.sin(xx / 210.0 * 2 * np.pi))
# large soft blotches: wetter / more compacted patches (tileable)
def tnoise(scale, seed):
    r2 = np.random.default_rng(seed); g = r2.normal(0, 1, (S // scale, S // scale)).astype(np.float32)
    g = cv2.resize(np.tile(g, (3, 3)), (S * 3, S * 3), interpolation=cv2.INTER_CUBIC)[S:2 * S, S:2 * S]
    return cv2.GaussianBlur(g, (0, 0), scale * 0.6)
blot = 1 + 0.09 * tnoise(128, 3) + 0.07 * tnoise(32, 4) + 0.05 * tnoise(12, 5)
out = A * shade[..., None] * rake[..., None] * blot[..., None] * 1.13
cv2.imwrite('tex/gravel_peb.jpg', np.clip(out * 255, 0, 255).astype(np.uint8), [cv2.IMWRITE_JPEG_QUALITY, 88])
# normal map for sharp screens (tangent space, +Y up)
nm = np.dstack([nrm[..., 2], -nrm[..., 1], nrm[..., 0]]) * 0.5 + 0.5

print('ok', out.mean(axis=(0, 1)) * 255)
