## nvgui text: system font loading plus measure/draw helpers.
##
## Fonts load once per process from platform paths (macOS Helvetica.ttc
## faces 0/1 for regular/bold; Linux DejaVu). Drawing uses the stateless
## nvg overloads, so no per-Canvas registration is needed and resize
## registry copies stay valid. A shared 8x8 measure canvas serves
## layout (`measureSelf` has no Canvas). Missing fonts degrade to
## nil/empty rather than raising: widgets draw nothing and measure zero
## height, and tests skip with a note.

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
