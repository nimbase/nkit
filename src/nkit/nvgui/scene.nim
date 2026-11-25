## Retained scene graph over the portable layout solver.
##
## `NvgNode` IS a `LayoutNode`, so `measure`/`computeLayout` work
## unchanged. Each node carries a flat fill + corner radius plus an
## optional `drawProc` escape hatch for immediate-mode nvg calls inside
## a retained tree. No native views, no window needed: rendering is a
## pure `Canvas` walk (see `render.nim`).

import ../foundation/geometry
import ../foundation/id_allocator
import ../gui/layout_core
import nvg/canvas as nvgcanvas

export geometry
export layout_core
export nvgcanvas except Color, rectangle, size, point

import ./color as nvgcolor

export nvgcolor

type
  NvgDrawProc* = proc(c: Canvas, r: Rectangle) {.closure.}

  NvgNode* = ref object of LayoutNode
    id*: Id
    fill*: NvgColor
    hasFill*: bool
    cornerRadius*: float64
    drawProc*: NvgDrawProc
    dirty*: bool
    absX*: float64
    absY*: float64
      ## Absolute (scene-space) origin, refreshed by `paintNode` every
      ## frame. `frame` stays parent-local per `layout_core`; use these
      ## (or `hitTest`) for scene-space input coordinates.

proc initNvgNode*[T: NvgNode](n: T, kind: LayoutKind): T =
  discard initNode(n, kind)
  n.id = allocate(typeTagGuiWidget)
  n.fill = NvgColor(r: 0, g: 0, b: 0, a: 0)
  n.hasFill = false
  n.cornerRadius = 0.0
  n.drawProc = nil
  n.dirty = true
  result = n

proc markDirty*(n: NvgNode) =
  n.dirty = true

proc clearDirty*(n: NvgNode) =
  n.dirty = false
  for c in n.children:
    if c of NvgNode:
      NvgNode(c).clearDirty()

proc isDirtyTree*(n: NvgNode): bool =
  ## True when this node or any descendant needs repaint. The host
  ## frame loop skips rasterization entirely when the tree is clean
  ## (and no immediate `onFrame` hook is installed), so idle windows
  ## cost ~0% CPU. Anything that changes visuals must mark dirty:
  ## all built-in setters do; custom `drawProc`s reacting to input
  ## are covered by the host's per-event repaint flag.
  if n.dirty:
    return true
  for c in n.children:
    if c of NvgNode and isDirtyTree(NvgNode(c)):
      return true
  false

proc setFill*(n: NvgNode, c: NvgColor): NvgNode {.discardable.} =
  n.fill = c
  n.hasFill = true
  n.dirty = true
  result = n

proc setFill*(n: NvgNode, c: KitColor): NvgNode {.discardable.} =
  n.setFill(c.toNvg())

proc clearFill*(n: NvgNode): NvgNode {.discardable.} =
  n.hasFill = false
  n.dirty = true
  result = n

proc setCornerRadius*(n: NvgNode, r: float64): NvgNode {.discardable.} =
  n.cornerRadius = max(0.0, r)
  n.dirty = true
  result = n

proc onDraw*(n: NvgNode, p: NvgDrawProc): NvgNode {.discardable.} =
  n.drawProc = p
  n.dirty = true
  result = n

# --- Constructors (mirror layout_core, but return NvgNode) ---

proc nvgBox*(kind: LayoutKind = likLeaf): NvgNode =
  initNvgNode(NvgNode(), kind)

proc nvgRow*(children: varargs[NvgNode]): NvgNode =
  result = nvgBox(likRow)
  for c in children:
    result.children.add(c)

proc nvgColumn*(children: varargs[NvgNode]): NvgNode =
  result = nvgBox(likColumn)
  for c in children:
    result.children.add(c)

proc nvgExpanded*(child: NvgNode, flex = 1.0): NvgNode =
  result = nvgBox(likExpanded)
  result.flex = flex
  if not child.isNil:
    result.children.add(child)

proc nvgSizedBox*(w = 0.0, h = 0.0, child: NvgNode = nil): NvgNode =
  result = nvgBox(likSizedBox)
  result.fixedWidth = w
  result.fixedHeight = h
  if not child.isNil:
    result.children.add(child)

proc nvgPadding*(child: NvgNode, all: float64): NvgNode =
  result = nvgBox(likPadding)
  result.insets = insetsAll(all)
  if not child.isNil:
    result.children.add(child)

proc nvgCentered*(child: NvgNode): NvgNode =
  result = nvgBox(likAlign)
  result.alignmentX = 0.0
  result.alignmentY = 0.0
  if not child.isNil:
    result.children.add(child)

proc nvgLeaf*(w, h: float64): NvgNode =
  ## Fixed-size painted leaf (intrinsic size = w x h).
  result = nvgBox(likLeaf)
  result.fixedWidth = w
  result.fixedHeight = h

method measureSelf*(n: NvgNode, maxWidth: float64,
    maxHeight: float64): Size =
  if n.kind == likLeaf and (n.fixedWidth > 0.0 or n.fixedHeight > 0.0):
    return size(n.fixedWidth, n.fixedHeight)
  size(0.0, 0.0)

# --- Hit-testing (topmost, scene coords y-down) ---

proc contains*(n: NvgNode, x, y: float64): bool =
  ## Parent-local hit check (matches `frame` semantics).
  let f = n.frame
  x >= f.x and x < f.x + f.width and y >= f.y and y < f.y + f.height

proc containsAbs*(n: NvgNode, x, y: float64): bool =
  ## Scene-space hit check using the last painted absolute origin.
  x >= n.absX and x < n.absX + n.frame.width and y >= n.absY and
    y < n.absY + n.frame.height

proc hitTest*(n: NvgNode, x, y: float64, ox = 0.0,
    oy = 0.0): NvgNode =
  ## Deepest-last (topmost) node containing the point, or nil. Frames
  ## are parent-local, so offsets accumulate down the walk (see
  ## `paintNode` in render.nim).
  if n.collapsed:
    return nil
  let ax = n.frame.x + ox
  let ay = n.frame.y + oy
  if x < ax or x >= ax + n.frame.width or y < ay or
      y >= ay + n.frame.height:
    return nil
  for i in countdown(n.children.len - 1, 0):
    let c = n.children[i]
    if c of NvgNode:
      let hit = hitTest(NvgNode(c), x, y, ax, ay)
      if not hit.isNil:
        return hit
  result = n
