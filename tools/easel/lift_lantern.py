"""Lift the lantern that stands on the canvas corner out of a backdrop, as an
RGBA sprite, so the app can draw the week's painting under it.

Usage: lift_lantern.py shape_backdrop.png backdrop.png out.webp
The silhouette comes from shape_backdrop (noon is the cleanest: the lantern
stands in the same place in every backdrop); the colours from backdrop.
The sprite covers design rect (278, 324, 24, 34) at 3x.
"""
import sys, numpy as np, cv2
from PIL import Image

shape_src, src, out = sys.argv[1:4]
U = 3
x, y, w, h = 278, 324, 24, 34
crop = lambda p: np.asarray(Image.open(p).convert('RGB'))[y*U:(y+h)*U, x*U:(x+w)*U]
im, shape = crop(src), crop(shape_src)
hsv = cv2.cvtColor(shape, cv2.COLOR_RGB2HSV).astype(int)
v, s, hue = hsv[..., 2], hsv[..., 1], hsv[..., 0]
dark = (v < 0.62 * np.median(v)) & (s < 120)          # navy body, roof, handle
gold = (s > 90) & (hue > 12) & (hue < 35) & (v > 150)  # the window (lit or not)
mask = (dark | gold).astype(np.uint8) * 255
# Keep only what touches the lantern body, not the tray lip below it.
mask[int(31.9*U):] = 0
mask = cv2.morphologyEx(mask, cv2.MORPH_CLOSE, np.ones((5, 5), np.uint8))
# Fill holes (the window's highlight).
ff = mask.copy(); hh, ww = ff.shape
cv2.floodFill(ff, np.zeros((hh+2, ww+2), np.uint8), (0, 0), 255)
mask = mask | cv2.bitwise_not(ff)
n, lab, stats, _ = cv2.connectedComponentsWithStats(mask)
keep = np.zeros_like(mask)
for i in range(1, n):
    if stats[i, cv2.CC_STAT_AREA] > 40: keep[lab == i] = 255
alpha = cv2.GaussianBlur(keep, (0, 0), 0.8)
Image.fromarray(np.dstack([im, alpha])).save(out, quality=92, method=6)
