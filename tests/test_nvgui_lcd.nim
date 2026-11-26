## LCD-subpixel tiles on 1x backings: channel separation, order
## mirroring, kill switch, and the 2x grayscale gate.

import std/unittest
import std/math
import std/tables
import nkit/nvgui/text
import nvg/canvas as nvgcanvas

const dark = nvgcanvas.rgbf(0.1, 0.1, 0.1)

proc spreadAt(c: Canvas, x, y: int): float64 =
  let p = c.surface.getPixel(x, y)
  max(p.r, max(p.g, p.b)) - min(p.r, min(p.g, p.b))

proc fringeCount(c: Canvas, thresh = 0.02): int =
  for y in 0 ..< c.surf.h:
    for x in 0 ..< c.surf.w:
      if spreadAt(c, x, y) > thresh:
        inc result

proc grayDeviants(c: Canvas, thresh = 0.02): int =
  ## Pixels whose channels disagree (non-grayscale).
  fringeCount(c, thresh)

suite "nvgui lcd tiles":
  test "1x tile separates channels on stems":
    if not hasUiFont():
      echo "SKIP: no system font"
    else:
      var c = nvgcanvas.newCanvas(200, 60)
      c.setPixelRatio(1.0)
      c.clear(nvgcanvas.rgb(255, 255, 255))
      var cache = TextImage()
      # Fractional pen (bin sbOne): subpixel phase the tile must bake.
      # An integer pen on grid-fit stems separates nothing by design.
      paintCachedText(c, cache, "Hamburgefon", 13.0, fwRegular,
        dark, 10.3, 30.0, thaLeft, tvaMiddle)
      check cache.id != 0
      # Read the baked tile directly: grayscale tiles store bitwise
      # identical R/G/B, so any spread proves subpixel separation
      # (surface sampling is already proven bit-exact at 1:1).
      let img = c.images[cache.id]
      var mx = 0.0
      for i in 0 ..< img.w * img.h:
        let r = float64(img.pixels[i * 4]) / 255.0
        let g = float64(img.pixels[i * 4 + 1]) / 255.0
        let b = float64(img.pixels[i * 4 + 2]) / 255.0
        mx = max(mx, max(r, max(g, b)) - min(r, min(g, b)))
      check mx > 0.02

  test "bgr order mirrors rgb channels":
    if not hasUiFont():
      echo "SKIP: no system font"
    else:
      let was = lcdOrder
      var rgbC = nvgcanvas.newCanvas(200, 60)
      rgbC.setPixelRatio(1.0)
      rgbC.clear(nvgcanvas.rgb(255, 255, 255))
      var rgbCache = TextImage()
      lcdOrder = loRGB
      paintCachedText(rgbC, rgbCache, "H", 13.0, fwRegular, dark,
        10.0, 30.0, thaLeft, tvaMiddle)
      var bgrC = nvgcanvas.newCanvas(200, 60)
      bgrC.setPixelRatio(1.0)
      bgrC.clear(nvgcanvas.rgb(255, 255, 255))
      var bgrCache = TextImage()
      lcdOrder = loBGR
      paintCachedText(bgrC, bgrCache, "H", 13.0, fwRegular, dark,
        10.0, 30.0, thaLeft, tvaMiddle)
      lcdOrder = was
      check rgbCache.id != 0 and bgrCache.id != 0
      check rgbCache.w == bgrCache.w and rgbCache.h == bgrCache.h
      var same = true
      for y in 0 ..< rgbC.surf.h:
        for x in 0 ..< rgbC.surf.w:
          let a = rgbC.surface.getPixel(x, y)
          let b = bgrC.surface.getPixel(x, y)
          if abs(a.r - b.b) > 0.02 or abs(a.g - b.g) > 0.02 or
              abs(a.b - b.r) > 0.02:
            same = false
      check same

  test "kill switch keeps tiles grayscale":
    if not hasUiFont():
      echo "SKIP: no system font"
    else:
      let was = lcdSubpixel
      lcdSubpixel = false
      var c = nvgcanvas.newCanvas(200, 60)
      c.setPixelRatio(1.0)
      c.clear(nvgcanvas.rgb(255, 255, 255))
      var cache = TextImage()
      paintCachedText(c, cache, "Hamburgefon", 13.0, fwRegular,
        dark, 10.0, 30.0, thaLeft, tvaMiddle)
      lcdSubpixel = was
      check cache.id != 0
      check grayDeviants(c) == 0

  test "2x tiles stay grayscale":
    if not hasUiFont():
      echo "SKIP: no system font"
    else:
      var c = nvgcanvas.newCanvas(400, 120)
      c.setPixelRatio(2.0)
      c.clear(nvgcanvas.rgb(255, 255, 255))
      c.scale(2.0, 2.0)
      var cache = TextImage()
      paintCachedText(c, cache, "Hamburgefon", 13.0, fwRegular,
        dark, 10.0, 30.0, thaLeft, tvaMiddle)
      check cache.id != 0
      check grayDeviants(c) == 0
