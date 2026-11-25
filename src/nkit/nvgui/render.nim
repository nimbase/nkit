## Scene -> Canvas renderer (headless-capable).
##
## Layout runs through `layout_core.computeLayout`; painting walks the
## tree back-to-front, one `save`/`restore` per node. A node paints its
## flat fill (rounded when `cornerRadius > 0`), then its `drawProc`
## immediate hook, then its children. y-down throughout: no AppKit flip
## here, the window host owns that boundary.

import std/math
import ../foundation/geometry
import nvg/canvas as nvgcanvas
import ./scene

export scene

proc paintNode*(c: Canvas, n: NvgNode, ox = 0.0, oy = 0.0) =
  ## `ox/oy` accumulate parent offsets: `LayoutNode.frame` is parent-
  ## local (native hosts compose through the NSView hierarchy), so the
  ## flat canvas walk must add them up for absolute paint coordinates.
  if n.collapsed:
    return
  let f = n.frame
  let ax = f.x + ox
  let ay = f.y + oy
  n.absX = ax
  n.absY = ay
  c.save()
  if n.hasFill and f.width > 0.0 and f.height > 0.0:
    c.setFillPaint(nvgcanvas.solidPaint(n.fill))
    c.beginPath()
    if n.cornerRadius > 0.0:
      c.roundedRect(ax, ay, f.width, f.height, n.cornerRadius)
    else:
      c.rect(ax, ay, f.width, f.height)
    c.fill()
  if not n.drawProc.isNil:
    var r = f
    r.x = ax
    r.y = ay
    n.drawProc(c, r)
  for child in n.children:
    if child of NvgNode:
      paintNode(c, NvgNode(child), ax, ay)
  c.restore()

proc snapTree(n: NvgNode) =
  ## Snap frames to whole points after layout: fractional origins put
  ## text and hairlines off the pixel grid and blur them (same reason
  ## native `layout.nim` rounds view frames). Sizes round too (≤1px
  ## error, matching native); the solver caches are untouched.
  n.frame.x = round(n.frame.x)
  n.frame.y = round(n.frame.y)
  n.frame.width = max(round(n.frame.width), 0.0)
  n.frame.height = max(round(n.frame.height), 0.0)
  for c in n.children:
    if c of NvgNode:
      snapTree(NvgNode(c))

proc renderScene*(c: Canvas, root: NvgNode, w, h: float64,
    scale = 1.0) =
  ## Layout in points (`w,h`), then paint scaled to device pixels.
  ## nvg coordinates are device px (`pixelRatio` only tunes tessellation),
  ## so a window host on a Retina (scale≠1) display must pass its backing
  ## scale here — otherwise the scene paints at `1/scale` size. Headless
  ## use stays at 1.0. Marks the tree clean.
  root.frame = rectangle(0.0, 0.0, w, h)
  computeLayout(root, size(w, h))
  snapTree(root)
  let s = max(scale, 0.25)
  c.save()
  c.scale(s, s)
  paintNode(c, root)
  c.restore()
  root.clearDirty()
