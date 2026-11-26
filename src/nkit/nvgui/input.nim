## nvgui input routing (platform-independent).
##
## The native host (`host_macos`) forwards raw pointer/key events here;
## this module hit-tests the retained scene and fans out to per-node
## handlers. Headless-testable: no ObjC imports, coordinates are scene
## y-down points.
##
## Mouse vocabulary: left press/release (`onPress`), right and middle
## press/release (`onRightPress`/`onMiddlePress`), left double-click
## (`onDoubleClick`, fired after the second down alongside the normal
## press path, so buttons tap twice like native ones), release-inside
## click conveniences (`onTap` on `NvgButton`, `onRightClick`,
## `onMiddleClick`), hover enter/leave (`onHover`, or `onEnter`/
## `onLeave` for one direction each).

import std/tables
import ./scene

type
  NvgEventKind* = enum
    nekPress
    nekRelease
    nekMove
    nekDrag
    nekScroll
    nekKeyDown
    nekKeyUp
    nekEnter
    nekExit
    nekDoubleClick
    nekRightPress
    nekRightRelease
    nekRightDrag
    nekMiddlePress
    nekMiddleRelease
    nekMiddleDrag

  NvgMods* = object
    shift*: bool
    ctrl*: bool
    alt*: bool
    cmd*: bool

  NvgInputEvent* = object
    kind*: NvgEventKind
    x*, y*: float64
    dx*, dy*: float64
    keycode*: int
    mods*: NvgMods
    pressed*: bool

  NvgPressHandler* = proc(n: NvgNode, ev: NvgInputEvent) {.closure.}
  NvgHoverHandler* = proc(n: NvgNode, entered: bool) {.closure.}
  NvgKeyHandler* = proc(n: NvgNode, ev: NvgInputEvent): bool {.closure.}
  NvgClickHandler* = proc(n: NvgNode) {.closure.}

var pressHandlers = initTable[uint32, NvgPressHandler]()
var rightHandlers = initTable[uint32, NvgPressHandler]()
var middleHandlers = initTable[uint32, NvgPressHandler]()
var doubleHandlers = initTable[uint32, NvgPressHandler]()
var hoverHandlers = initTable[uint32, NvgHoverHandler]()
var enterHandlers = initTable[uint32, NvgClickHandler]()
var leaveHandlers = initTable[uint32, NvgClickHandler]()
var keyHandlers = initTable[uint32, NvgKeyHandler]()
var rightClickers = initTable[uint32, NvgClickHandler]()
var middleClickers = initTable[uint32, NvgClickHandler]()
var hoveredId: uint32 = 0
var focusId: uint32 = 0
var captureId: uint32 = 0
  ## Left-button drag capture: while set, `nekDrag`/`nekRelease` route to
  ## the capture node even when the pointer leaves its bounds (slider
  ## thumb tracking). Set on press, cleared on release.

proc modsFromBits*(bits: uint32): NvgMods =
  ## AppKit modifierFlags subset: shift 1<<17, ctrl 1<<18, alt 1<<19,
  ## cmd 1<<20. Linux host must map its own mask to these bits.
  NvgMods(shift: (bits and (1u32 shl 17)) != 0,
    ctrl: (bits and (1u32 shl 18)) != 0,
    alt: (bits and (1u32 shl 19)) != 0,
    cmd: (bits and (1u32 shl 20)) != 0)

proc onPress*(n: NvgNode, h: NvgPressHandler) =
  ## Left-button down+up. Inspect `ev.kind` to tell them apart.
  pressHandlers[n.id.uint32] = h

proc onRightPress*(n: NvgNode, h: NvgPressHandler) =
  ## Right-button down+up. Inspect `ev.kind` to tell them apart.
  rightHandlers[n.id.uint32] = h

proc onMiddlePress*(n: NvgNode, h: NvgPressHandler) =
  ## Middle-button down+up. Inspect `ev.kind` to tell them apart.
  middleHandlers[n.id.uint32] = h

proc onDoubleClick*(n: NvgNode, h: NvgPressHandler) =
  ## Left double-click (fired after the second down).
  doubleHandlers[n.id.uint32] = h

proc onHover*(n: NvgNode, h: NvgHoverHandler) =
  ## Pointer enter (`true`) and leave (`false`) for the node.
  hoverHandlers[n.id.uint32] = h

proc onEnter*(n: NvgNode, h: NvgClickHandler) =
  ## Pointer-enter only (pairs with `onLeave`).
  enterHandlers[n.id.uint32] = h

proc onLeave*(n: NvgNode, h: NvgClickHandler) =
  ## Pointer-leave only (pairs with `onEnter`).
  leaveHandlers[n.id.uint32] = h

proc onRightClick*(n: NvgNode, h: NvgClickHandler) =
  ## Right-button release-inside (click semantics, like `onTap`).
  rightClickers[n.id.uint32] = h

proc onMiddleClick*(n: NvgNode, h: NvgClickHandler) =
  ## Middle-button release-inside (click semantics, like `onTap`).
  middleClickers[n.id.uint32] = h

proc onKey*(n: NvgNode, h: NvgKeyHandler) =
  keyHandlers[n.id.uint32] = h

proc clearNvgHandlers*() =
  pressHandlers.clear()
  rightHandlers.clear()
  middleHandlers.clear()
  doubleHandlers.clear()
  hoverHandlers.clear()
  enterHandlers.clear()
  leaveHandlers.clear()
  keyHandlers.clear()
  rightClickers.clear()
  middleClickers.clear()
  hoveredId = 0
  focusId = 0
  captureId = 0

proc setNvgFocus*(n: NvgNode) =
  focusId = if n.isNil: 0 else: n.id.uint32

proc captureNvgInput*(n: NvgNode) =
  ## Routes subsequent left-button drag/release events to `n` until
  ## `releaseNvgCapture`. Used by drag controls (slider).
  captureId = if n.isNil: 0 else: n.id.uint32

proc releaseNvgCapture*() =
  captureId = 0

proc nvgFocusId*(): uint32 = focusId
proc nvgHoveredId*(): uint32 = hoveredId
proc nvgCaptureId*(): uint32 = captureId

proc findById*(root: NvgNode, id: uint32): NvgNode =
  if root.id.uint32 == id:
    return root
  for c in root.children:
    if c of NvgNode:
      let hit = findById(NvgNode(c), id)
      if not hit.isNil:
        return hit
  nil

proc fireLeave(root: NvgNode, id: uint32) =
  if id == 0:
    return
  let hh = hoverHandlers.getOrDefault(id)
  if not hh.isNil:
    let pn = root.findById(id)
    if not pn.isNil:
      hh(pn, false)
  let lh = leaveHandlers.getOrDefault(id)
  if not lh.isNil:
    let pn = root.findById(id)
    if not pn.isNil:
      lh(pn)

proc fireEnter(root: NvgNode, hit: NvgNode) =
  if hit.isNil:
    return
  let hh = hoverHandlers.getOrDefault(hit.id.uint32)
  if not hh.isNil:
    hh(hit, true)
  let eh = enterHandlers.getOrDefault(hit.id.uint32)
  if not eh.isNil:
    eh(hit)

proc updateHover(root: NvgNode, x, y: float64): NvgNode =
  ## Hit-tests, fires leave/enter on change, returns the hit node.
  result = root.hitTest(x, y)
  let hitId = if result.isNil: 0u32 else: result.id.uint32
  if hitId != hoveredId:
    let prev = hoveredId
    hoveredId = hitId
    fireLeave(root, prev)
    fireEnter(root, result)

proc dispatchNvgInput*(root: NvgNode, ev: NvgInputEvent): bool =
  ## Routes `ev` to the deepest handler. Returns true when consumed.
  case ev.kind
  of nekMove:
    let hit = updateHover(root, ev.x, ev.y)
    result = not hit.isNil
  of nekDrag, nekRightDrag, nekMiddleDrag:
    # Left-button capture (slider thumb) wins over hover routing.
    if ev.kind == nekDrag and captureId != 0:
      let cn = root.findById(captureId)
      if not cn.isNil:
        discard updateHover(root, ev.x, ev.y)
        let h = pressHandlers.getOrDefault(captureId)
        if not h.isNil:
          h(cn, ev)
          return true
        return true
      captureId = 0 # stale (node removed): fall through to hover routing
    let hit = updateHover(root, ev.x, ev.y)
    if not hit.isNil:
      let table =
        case ev.kind
        of nekRightDrag: rightHandlers
        of nekMiddleDrag: middleHandlers
        else: pressHandlers
      let h = table.getOrDefault(hit.id.uint32)
      if not h.isNil:
        h(hit, ev)
        return true
    result = not hit.isNil
  of nekPress, nekRightPress, nekMiddlePress:
    let hit = root.hitTest(ev.x, ev.y)
    if hit.isNil:
      return false
    focusId = hit.id.uint32
    let table =
      case ev.kind
      of nekRightPress: rightHandlers
      of nekMiddlePress: middleHandlers
      else: pressHandlers
    let h = table.getOrDefault(hit.id.uint32)
    if not h.isNil:
      h(hit, ev)
      return true
    result = true
  of nekRelease, nekRightRelease, nekMiddleRelease:
    # Captured release goes to the capture node (ends the drag there);
    # the node itself clears the capture in its handler.
    if ev.kind == nekRelease and captureId != 0:
      let cn = root.findById(captureId)
      if not cn.isNil:
        let h = pressHandlers.getOrDefault(captureId)
        if not h.isNil:
          h(cn, ev)
          return true
        return true
      captureId = 0
    let hit = root.hitTest(ev.x, ev.y)
    if hit.isNil:
      return false
    let (table, clickers) =
      case ev.kind
      of nekRightRelease: (rightHandlers, rightClickers)
      of nekMiddleRelease: (middleHandlers, middleClickers)
      else: (pressHandlers, initTable[uint32, NvgClickHandler]())
    let h = table.getOrDefault(hit.id.uint32)
    if not h.isNil:
      h(hit, ev)
    # Release-inside click conveniences (left uses NvgButton.onTap).
    let ch = clickers.getOrDefault(hit.id.uint32)
    if not ch.isNil:
      ch(hit)
      return true
    result = not h.isNil
  of nekDoubleClick:
    let hit = root.hitTest(ev.x, ev.y)
    if hit.isNil:
      return false
    focusId = hit.id.uint32
    let h = doubleHandlers.getOrDefault(hit.id.uint32)
    if not h.isNil:
      h(hit, ev)
      return true
    result = true
  of nekScroll:
    let hit = root.hitTest(ev.x, ev.y)
    result = not hit.isNil
  of nekKeyDown, nekKeyUp:
    if focusId != 0 and focusId in keyHandlers:
      let fn = root.findById(focusId)
      if not fn.isNil:
        return keyHandlers[focusId](fn, ev)
    let h = keyHandlers.getOrDefault(root.id.uint32)
    if not h.isNil:
      return h(root, ev)
    result = false
  of nekEnter, nekExit:
    # Native tracking-area crossings drive the same transition as moves.
    let hit = updateHover(root, ev.x, ev.y)
    result = not hit.isNil
