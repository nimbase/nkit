## Scene -> Canvas renderer (headless-capable).
##
## Layout runs through `layout_core.computeLayout`; painting walks the
## tree back-to-front, one `save`/`restore` per node. A node paints its
## flat fill (rounded when `cornerRadius > 0`), then its `drawProc`
## immediate hook, then its children. y-down throughout: no AppKit flip
## here, the window host owns that boundary.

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

proc renderScene*(c: Canvas, root: NvgNode, w, h: float64) =
  ## Layout + full repaint. Marks the tree clean.
  root.frame = rectangle(0.0, 0.0, w, h)
  computeLayout(root, size(w, h))
  paintNode(c, root)
  root.clearDirty()

proc renderSceneDirty*(c: Canvas, root: NvgNode, w, h: float64) =
  ## Layout + repaint only when some node is dirty. Headless tests and
  ## the future DisplayLink host share this entry point.
  var anyDirty = false
  proc scan(n: NvgNode) =
    if n.dirty:
      anyDirty = true
    for child in n.children:
      if child of NvgNode:
        scan(NvgNode(child))
  scan(root)
  root.frame = rectangle(0.0, 0.0, w, h)
  computeLayout(root, size(w, h))
  if anyDirty or true:
    paintNode(c, root)
    root.clearDirty()
