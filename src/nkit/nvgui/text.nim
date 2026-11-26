## nvgui text: system font loading plus measure/draw helpers.
##
## Fonts load once per process from platform paths (macOS Helvetica.ttc
## faces 0/1 for regular/bold; Linux DejaVu). Drawing uses the stateless
## nvg overloads, so no per-Canvas registration is needed and resize
## registry copies stay valid. A shared 8x8 measure canvas serves
## layout (`measureSelf` has no Canvas). Missing fonts degrade to
## nil/empty rather than raising: widgets draw nothing and measure zero
## height, and tests skip with a note.

import std/math
import std/os
import nvg/canvas as nvgcanvas
from ../gui/label import FontWeight, LabelAlignment
import ../foundation/geometry
import ./color

export FontWeight
export LabelAlignment

var regularFont: TextFont = nil
var boldFont: TextFont = nil
var fontsProbed = false
var measureCanvas: Canvas = nil

proc fontPaths(): tuple[regular, bold: string, boldFace: int] =
  when defined(macosx):
    ("/System/Library/Fonts/Helvetica.ttc", "/System/Library/Fonts/Helvetica.ttc", 1)
  elif defined(linux):
    ("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
     "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 0)
  else:
    ("", "", 0)

proc probeFonts() =
  if fontsProbed:
    return
  fontsProbed = true
  let (reg, bold, boldFace) = fontPaths()
  if reg.len > 0 and fileExists(reg):
    try:
      regularFont = nvgcanvas.loadFontFile(reg, 0)
    except CatchableError:
      regularFont = nil
  if bold.len > 0 and fileExists(bold):
    try:
      boldFont = nvgcanvas.loadFontFile(bold, boldFace)
    except CatchableError:
      boldFont = nil
  if boldFont.isNil:
    boldFont = regularFont

proc uiFont*(w: FontWeight = fwRegular): TextFont =
  ## Process-shared UI font. Bold weights map to the bold face;
  ## everything else uses regular. Nil when no system font was found.
  probeFonts()
  case w
  of fwBold, fwHeavy, fwSemibold:
    boldFont
  else:
    regularFont

proc hasUiFont*(): bool =
  probeFonts()
  not regularFont.isNil

proc measureCanvasForText(): Canvas =
  if measureCanvas.isNil:
    measureCanvas = nvgcanvas.newCanvas(8, 8)
  measureCanvas

proc textSize*(s: string, size: float64,
    w: FontWeight = fwRegular): Size =
  ## Intrinsic single-line size for layout. Empty text keeps one line
  ## of height so rows do not collapse.
  let f = uiFont(w)
  if f.isNil:
    return size(0.0, size * 1.2)
  let m = measureCanvasForText().measureText(f, size, s)
  let adv = if s.len == 0: 0.0 else: m.advance
  size(max(adv, 0.0), max(m.height, size * 1.2))

proc drawText*(c: Canvas, s: string, x, y, wbox, hbox: float64,
    size: float64, w: FontWeight, color: NvgColor,
    align: LabelAlignment = laLeft) =
  ## Single-line label fill, vertically centered in `(x,y,wbox,hbox)`.
  ## No-op without text or without a system font.
  if s.len == 0:
    return
  let f = uiFont(w)
  if f.isNil:
    return
  let ha =
    case align
    of laLeft: thaLeft
    of laCenter: thaCenter
    of laRight: thaRight
  c.setFillPaint(nvgcanvas.solidPaint(color))
  let cx =
    case align
    of laLeft: x
    of laCenter: x + wbox * 0.5
    of laRight: x + wbox
  discard c.fillText(f, size, cx, y + hbox * 0.5, s, ha, tvaMiddle)

# --- Raster cache: shape+flatten+rasterize once, blit per frame ---
#
# Text rasterization dominates retained-mode frame cost (shaping itself
# is sub-millisecond; rebuilding glyph paths and coverage every frame
# is not). A label's ink depends only on (text, size, weight, color,
# backing scale) — never on frame position — so paint it once into an
# nvg image and blit the crop positioned by live `textBounds` anchors.
# Frames already snap to whole points and scales are integral, so the
# blit hits exact texels. Anything unexpected (blank ink, missing
# image) falls back to the direct path above; equivalence is covered
# by a pixel-diff test.

type
  SubpixelBin* = enum
    ## Quarter-device-pixel bin for a fractional pen position, ported
    ## from cosmic-text `glyph_cache.rs` (`SubpixelBin::new`). The tile
    ## raster bakes the bin offset in, so the live blit lands within
    ## 0.125 device px of the true pen instead of resampling a
    ## canonical tile at an arbitrary fraction (which blurs edges).
    sbZero
    sbOne
    sbTwo
    sbThree

proc subpixelBin*(pos: float64): tuple[i: int, bin: SubpixelBin] =
  ## Split a device-space position into an integer part and a quarter
  ## bin (0, 0.25, 0.5, 0.75). Truncation toward zero matches Rust
  ## `as i32`, so negative fractions behave identically.
  let trunc =
    if pos >= 0.0: int(pos)
    else: -int(-pos)
  let fract = pos - float64(trunc)
  if pos < 0.0:
    if fract > -0.125: (trunc, sbZero)
    elif fract > -0.375: (trunc - 1, sbThree)
    elif fract > -0.625: (trunc - 1, sbTwo)
    elif fract > -0.875: (trunc - 1, sbOne)
    else: (trunc - 1, sbZero)
  else:
    if fract < 0.125: (trunc, sbZero)
    elif fract < 0.375: (trunc, sbOne)
    elif fract < 0.625: (trunc, sbTwo)
    elif fract < 0.875: (trunc, sbThree)
    else: (trunc + 1, sbZero)

proc binOffset*(b: SubpixelBin): float64 =
  ## Fractional device px carried by a bin.
  case b
  of sbZero: 0.0
  of sbOne: 0.25
  of sbTwo: 0.5
  of sbThree: 0.75

type
  TextImage* = object
    id*: int
      ## Image id on the live canvas (0 = empty, draw direct).
    txt*: string
    size*: float64
    weight*: FontWeight
    color*: NvgColor
    scale*: float64
    ha*: TextHAlign
    va*: TextVAlign
    binX*, binY*: SubpixelBin
      ## Baked raster phase: the tile was rendered with the pen
      ## shifted by these quarter-device bins. Compared field-wise
      ## every frame (no allocation); any mismatch re-renders.
      ## Cache inputs. Compared field-wise every frame (no
      ## allocation); any mismatch re-renders.
    ox*, oy*: float64
      ## Crop origin relative to the render pen, in user units. The
      ## live blit anchors by pure pen arithmetic (no per-frame
      ## shaping): dest = livePen + (ox, oy), size = crop / scale.
      ## Shaping is translation-invariant for identical inputs, so one
      ## render serves every frame position; residual float-assoc
      ## differences to a fresh shaping are sub-pixel (see pixel-diff
      ## test).
    w*, h*: int
      ## Crop size, device px.

proc sameInputs(e: TextImage, s: string, size: float64,
    w: FontWeight, col: NvgColor, scale: float64, ha: TextHAlign,
    va: TextVAlign, binX, binY: SubpixelBin): bool =
  e.id != 0 and e.txt == s and e.size == size and e.weight == w and
    e.color == col and e.scale == scale and e.ha == ha and e.va == va and
    e.binX == binX and e.binY == binY

proc imageLive(c: Canvas, id: int): bool =
  if id == 0:
    return false
  let (_, _, ok) = c.imageSize(id)
  ok

const
  nvguiTextGamma* = 1.8
    ## Font-smoothing gamma applied to cached glyph coverage. Native
    ## renderers darken mid-coverage edge pixels (Apple's smoothing
    ## uses ~1.8); naive grayscale AA leaves them light, so unhinted
    ## text looks thin and soft next to native controls. Applied to
    ## coverage only — full-coverage cores keep the exact text color
    ## and alpha, so specified colors stay exact.

proc renderTextImage(c: Canvas, font: TextFont, s: string,
    size: float64, w: FontWeight, color: NvgColor, scale: float64,
    ha: TextHAlign, va: TextVAlign,
    binX = sbZero, binY = sbZero): TextImage =
  ## Rasterize the ink box at device scale into a fresh image on the
  ## live canvas. Runs on cache miss only (text/style/scale/phase
  ## change). Rendered with the live anchors at a canonical pen so the
  ## crop lands relative to any same-anchored live pen; the pen carries
  ## the quarter-device bin offset so the tile raster holds the true
  ## subpixel phase and the live blit (within 0.125 device px of the
  ## true pen) stays ~1:1 instead of resampling a canonical tile.
  let sc = max(scale, 0.25)
  let sizeD = max(1.0, size * sc)
  let m = measureCanvasForText().measureText(font, size, s)
  # Generous temp surface with a centered pen: any anchor keeps the
  # ink inside (cropped tight below; only the crop is retained).
  # Integral base pen plus the bin offset so the raster phase matches
  # the live pen's fractional device position.
  let bw = max(1, int(ceil(2.0 * (m.advance + 8.0) * sc)))
  let bh = max(1, int(ceil(2.0 * (m.height + 8.0) * sc)))
  let penX = float64(bw div 2) + binOffset(binX)
  let penY = float64(bh div 2) + binOffset(binY)
  var tmp = nvgcanvas.newCanvas(bw, bh)
  # Match the live canvas tessellation tolerance: glyph outlines are
  # flattened in device space, so the temp surface must use the same
  # tolerance as the live paint or curve edges disagree by up to a
  # pixel (visible as flip-pixels in the cached-vs-direct diff).
  tmp.setPixelRatio(sc)
  tmp.clear(rgbaf(0, 0, 0, 0))
  tmp.setFillPaint(nvgcanvas.solidPaint(color))
  # All sizes grid-fit at paint time (harfnim picks the target from
  # the device ppem — Normal at >= 20 device px, Light below — and
  # runs the TrueType interpreter when the font carries bytecode,
  # falling back to the autohinter otherwise; positions and advances
  # stay exactly harfnim's). Without -d:nvgHinted gridFit is a no-op.
  discard tmp.fillText(font, sizeD, penX, penY, s, ha, va,
    gridFit = true)
  let ink = tmp.textBounds(font, sizeD, penX, penY, s, ha, va)
  if ink.w <= 0.0 or ink.h <= 0.0:
    return TextImage()
  var cx0 = max(0, int(floor(ink.x)) - 1)
  var cy0 = max(0, int(floor(ink.y)) - 1)
  let cx1 = min(tmp.width, int(ceil(ink.x + ink.w)) + 1)
  let cy1 = min(tmp.height, int(ceil(ink.y + ink.h)) + 1)
  if cx1 <= cx0 or cy1 <= cy0:
    return TextImage()
  let cw = cx1 - cx0
  let ch = cy1 - cy0
  # Copy the crop, straightening premultiplied surface bytes and
  # lifting coverage by the font-smoothing gamma. Surface alpha over
  # the cleared temp canvas is coverage * paintAlpha; gamma applies
  # to coverage only (`cov`), so the text color/alpha stay exact at
  # full coverage while edges darken toward the native weight. The
  # upload stays premultiplied-flagged (converted to straight once
  # by `newImage`); this runs on cache miss only, never per frame.
  let invG = 1.0 / nvguiTextGamma
  let pa = max(color.a, 1e-6)
  var px = newSeq[uint8](cw * ch * 4)
  for y in 0 ..< ch:
    for x in 0 ..< cw:
      let si = ((cy0 + y) * tmp.width + (cx0 + x)) * 4
      let di = (y * cw + x) * 4
      let a = float64(tmp.surface.pixels[si + 3]) / 255.0
      if a > 1e-6:
        let cov = min(1.0, a / pa)
        let lifted = pow(cov, invG) * pa
        let av = uint8(min(255.0, lifted * 255.0 + 0.5))
        for k in 0 ..< 3:
          let cs = min(1.0, float64(tmp.surface.pixels[si + k]) /
            255.0 / a)
          px[di + k] = uint8(min(255.0, cs * lifted * 255.0 + 0.5))
        px[di + 3] = av
  # Surface bytes are rgb-premultiplied by construction (`blendPixel`
  # stores src*sa over transparent), while images sample as straight
  # alpha. Flag the upload premultiplied so `newImage` converts to
  # straight once: without this every translucent tile (all live theme
  # label colors carry alpha < 1) double-multiplies on blit and text
  # renders dimmer than the direct path (opaque colors are unaffected,
  # which is why the opaque pixel-diff test never caught it).
  let id = c.createImageRGBA(cw, ch, {ifPremultiplied}, px)
  if id == 0:
    return TextImage()
  # Anchor the crop to the render pen in user units, so live blits
  # with the same anchors need no shaping: dest = livePen + (ox, oy).
  TextImage(id: id, txt: s, size: size, weight: w, color: color,
    scale: sc, ha: ha, va: va, binX: binX, binY: binY,
    ox: (float64(cx0) - penX) / sc, oy: (float64(cy0) - penY) / sc,
    w: cw, h: ch)

proc paintCachedText*(c: Canvas, cache: var TextImage, s: string,
    size: float64, w: FontWeight, color: NvgColor, cx, cy: float64,
    ha: TextHAlign, va = tvaMiddle) =
  ## Cached text blit at pen `(cx, cy)` with the given anchors:
  ## rasterizes only on cache miss and blits otherwise, with no shaping
  ## on the paint path at all. The caller computes the pen from its
  ## alignment exactly as with direct `fillText`. Falls back to direct
  ## drawing when the cache is unusable.
  if s.len == 0:
    return
  let f = uiFont(w)
  if f.isNil:
    return
  let scale = max(c.pixelRatio, 0.25)
  # Quarter-device bins of the live pen: the tile bakes this phase in
  # (see renderTextImage), so the blit lands within 0.125 device px of
  # the true pen on a ~1:1 texel grid instead of resampling.
  let qx = subpixelBin(cx * scale)
  let qy = subpixelBin(cy * scale)
  let binX = qx.bin
  let binY = qy.bin
  if not sameInputs(cache, s, size, w, color, scale, ha, va, binX,
      binY) or
      not imageLive(c, cache.id):
    if cache.id != 0:
      c.deleteImage(cache.id)
    cache = renderTextImage(c, f, s, size, w, color, scale, ha, va,
      binX, binY)
  if cache.id == 0:
    c.setFillPaint(nvgcanvas.solidPaint(color))
    discard c.fillText(f, size, cx, cy, s, ha, va, gridFit = true)
    return
  # Blit on the tile's own quarter-device grid: the tile was rasterized
  # at `integer + bin` phase, so placing it at the same phase maps
  # texels 1:1 (no resample; <= 0.125 px positional shift). Blitting
  # at the exact pen would resample by the bin residual and smear
  # snapped gaps (an i-dot's clear row would bleed shut).
  let px = (float64(qx.i) + binOffset(binX)) / scale
  let py = (float64(qy.i) + binOffset(binY)) / scale
  let dx = px + cache.ox
  let dy = py + cache.oy
  let dw = float64(cache.w) / scale
  let dh = float64(cache.h) / scale
  c.setFillPaint(c.imagePattern(dx, dy, dw, dh, 0.0, cache.id, 1.0))
  c.beginPath()
  c.rect(dx, dy, dw, dh)
  c.fill()
