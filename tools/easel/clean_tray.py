"""Erase the prototype's sample week marks and letters from a backdrop's tray.

The tray is horizontal bands of colour, slightly tilted, so each masked pixel
takes the median of the unmasked pixels on its own (tilted) row nearby, then
gets the paper grain back.
"""
import sys, numpy as np, cv2
src, out, preview = sys.argv[1:4]
im = cv2.imread(src, cv2.IMREAD_UNCHANGED)
bgr = im[..., :3].copy()
U = 3
marks = [(113.3,375),(146.3,374.7),(180.8,375),(211.7,372.5),(242,372.5),(273.7,371.7),(302.8,371.3)]
letters = [(113,397),(146.7,396.3),(180,395.3),(212,394),(242,393.7),(274,392.5),(303,391.7)]
lab = cv2.cvtColor(bgr, cv2.COLOR_BGR2LAB).astype(np.float32)
mask = np.zeros(bgr.shape[:2], np.uint8)
def disc(cx, cy, r):
    m = np.zeros_like(mask); cv2.circle(m, (int(cx*U), int(cy*U)), int(r*U), 255, -1); return m
for (cx, cy) in marks:
    d0 = disc(cx, cy, 13.5)
    ann = cv2.subtract(disc(cx, cy, 17), d0)
    ref = np.median(lab[ann > 0], axis=0)
    mask |= ((np.linalg.norm(lab - ref, axis=2) > 12) & (d0 > 0)).astype(np.uint8) * 255
for (cx, cy) in letters:
    box = np.zeros_like(mask)
    cv2.rectangle(box, (int((cx-8)*U), int((cy-8)*U)), (int((cx+8)*U), int((cy+7)*U)), 255, -1)
    ref = np.median(lab[box > 0], axis=0)
    mask |= ((np.linalg.norm(lab - ref, axis=2) > 14) & (box > 0)).astype(np.uint8) * 255
mask = cv2.dilate(mask, np.ones((9, 9), np.uint8))
mask[:int(359.5*U)] = 0

slope = np.tan(np.radians(-1.1))  # tray rises to the right
x0, x1, y0, y1 = int(95*U), int(325*U), int(359*U), int(408*U)
win = 30 * U
# Divide out the slow light (lantern glow, haze) so rows are flat, fill, then light again.
keepf = (mask == 0).astype(np.float32)
sx, sy = 14 * U, 2.5 * U
num = cv2.GaussianBlur(bgr.astype(np.float32) * keepf[..., None], (0, 0), sigmaX=sx, sigmaY=sy)
den = cv2.GaussianBlur(keepf, (0, 0), sigmaX=sx, sigmaY=sy)[..., None]
light = num / np.maximum(den, 1e-3) + 1
flat = bgr.astype(np.float32) / light
res = bgr.astype(np.float32).copy()
ys, xs = np.nonzero(mask)
for y, x in zip(ys, xs):
    lo, hi = max(x0, x - win), min(x1, x + win)
    cols = np.arange(lo, hi)
    rows = np.clip(np.round(y + (cols - x) * slope).astype(int), 0, bgr.shape[0] - 1)
    keep = mask[rows, cols] == 0
    if keep.sum() > 8:
        res[y, x] = np.median(flat[rows[keep], cols[keep]], axis=0) * light[y, x]
rng = np.random.default_rng(7)
grain = cv2.GaussianBlur(rng.normal(0, 6, bgr.shape[:2]).astype(np.float32), (0, 0), 0.9)[..., None]
soft = cv2.GaussianBlur(mask, (0, 0), 1.5).astype(np.float32)[..., None] / 255
res = res * soft + bgr * (1 - soft) + grain * soft
res = np.clip(res, 0, 255).astype(np.uint8)
if im.ndim == 3 and im.shape[2] == 4:
    res = np.dstack([res, im[..., 3]])
cv2.imwrite(out, res)
py0, py1, px0, px1 = 1050, 1240, 270, 1050
cv2.imwrite(preview, cv2.resize(np.vstack([im[py0:py1, px0:px1, :3], res[py0:py1, px0:px1, :3]]), None, fx=2, fy=2))
