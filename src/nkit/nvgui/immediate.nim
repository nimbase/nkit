## Immediate-mode helpers over a raw `nvg.Canvas`.
##
## Retained nodes can call these from `onDraw`, or a window host can
## expose the whole `Canvas` per frame. Thin wrappers only: no scene
## state here.

import nvg/canvas as nvgcanvas
import ./color as nvgcolor

export nvgcanvas except Color
export nvgcolor

proc fillRect*(c: Canvas, x, y, w, h: float64, col: NvgColor) =
  c.setFillPaint(nvgcanvas.solidPaint(col))
  c.beginPath()
  c.rect(x, y, w, h)
  c.fill()

proc fillRect*(c: Canvas, x, y, w, h: float64, col: KitColor) =
  c.fillRect(x, y, w, h, col.toNvg())

proc fillRoundedRect*(c: Canvas, x, y, w, h, r: float64, col: NvgColor) =
  c.setFillPaint(nvgcanvas.solidPaint(col))
  c.beginPath()
  c.roundedRect(x, y, w, h, r)
  c.fill()

proc strokeRect*(c: Canvas, x, y, w, h, lw: float64, col: NvgColor) =
  c.setStrokePaint(nvgcanvas.solidPaint(col))
  c.setStrokeWidth(lw)
  c.beginPath()
  c.rect(x, y, w, h)
  c.stroke()

proc fillCircle*(c: Canvas, cx, cy, r: float64, col: NvgColor) =
  c.setFillPaint(nvgcanvas.solidPaint(col))
  c.beginPath()
  c.circle(cx, cy, r)
  c.fill()
