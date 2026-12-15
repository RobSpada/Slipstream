# tileable sand: fine grain, wind ripples with a gentle wander, soft darker blotches. Neutral so the circuit tints it.
import numpy as np, cv2
S = 1024; rng = np.random.default_rng(7)
yy, xx = np.mgrid[0:S, 0:S].astype(np.float32)
def tnoise(scale, seed):
    r2 = np.random.default_rng(seed); g = r2.normal(0, 1, (S // scale, S // scale)).astype(np.float32)
    g = cv2.resize(np.tile(g, (3, 3)), (S * 3, S * 3), interpolation=cv2.INTER_CUBIC)[S:2 * S, S:2 * S]
    return cv2.GaussianBlur(g, (0, 0), scale * 0.5)
warp = tnoise(128, 1) * 40 + tnoise(64, 2) * 18
ph = (yy + warp) / S * 2 * np.pi * 36        # 36 ripples per tile, all whole numbers so it tiles
rip = np.sin(ph + 0.35 * np.sin(xx / S * 2 * np.pi * 3)); rip = np.sign(rip) * np.abs(rip) ** 0.6   # sharper crests
shade = 1 + 0.045 * rip                      # lit and shaded ripple faces
grain = rng.normal(0, 1, (S, S)).astype(np.float32)
grain = 0.035 * grain + 0.03 * cv2.GaussianBlur(grain, (0, 0), 1.2)
blot = 0.05 * tnoise(256, 3) + 0.03 * tnoise(48, 4)
v = 0.88 * shade * (1 + grain + blot)
col = np.dstack([v * 0.97, v * 1.0, v * 1.02])   # BGR: a whisper warm
cv2.imwrite('tex/sand_rip.jpg', np.clip(col * 255, 0, 255).astype(np.uint8), [cv2.IMWRITE_JPEG_QUALITY, 88])
print(col.mean() * 255)
