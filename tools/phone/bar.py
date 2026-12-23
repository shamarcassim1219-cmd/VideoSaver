# finds the green frame of the bar in the picture: middle of the left grip, middle of the right grip, height
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert('RGB'); w, h = im.size; best = None
for y in range(h // 8, h * 3 // 4, 2):
    xs = [x for x in range(0, w, 2) if (lambda p: p[1] > p[0] + 45 and p[1] > p[2] + 15 and 80 < p[1] < 230)(im.getpixel((x, y)))]
    if len(xs) > w * .3 and xs[-1] - xs[0] > w * .6:
        best = best or [y, y, xs[0], xs[-1]]
        if y - best[1] < 200: best[1] = y
if best: g = w // 50; print(best[2] + g, best[3] - g, (best[0] + best[1]) // 2)
