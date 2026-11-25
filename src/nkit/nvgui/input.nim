## nvgui input routing (platform-independent).
##
## The native host (`host_macos`) forwards raw pointer/key events here;
## this module hit-tests the retained scene and fans out to per-node
## handlers. Headless-testable: no ObjC imports, coordinates are scene
## y-down points.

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

var pressHandlers = initTable[uint32, NvgPressHandler]()
var hoverHandlers = initTable[uint32, NvgHoverHandler]()
var keyHandlers = initTable[uint32, NvgKeyHandler]()
var hoveredId: uint32 = 0
var focusId: uint32 = 0

proc modsFromBits*(bits: uint32): NvgMods =
  ## AppKit modifierFlags subset: shift 1<<17, ctrl 1<<18, alt 1<<19,
  ## cmd 1<<20. Linux host must map its own mask to these bits.
  NvgMods(shift: (bits and (1u32 shl 17)) != 0,
    ctrl: (bits and (1u32 shl 18)) != 0,
    alt: (bits and (1u32 shl 19)) != 0,
    cmd: (bits and (1u32 shl 20)) != 0)

proc onPress*(n: NvgNode, h: NvgPressHandler) =
  pressHandlers[n.id.uint32] = h

proc onHover*(n: NvgNode, h: NvgHoverHandler) =
  hoverHandlers[n.id.uint32] = h

proc onKey*(n: NvgNode, h: NvgKeyHandler) =
  keyHandlers[n.id.uint32] = h

proc clearNvgHandlers*() =
  pressHandlers.clear()
  hoverHandlers.clear()
  keyHandlers.clear()
  hoveredId = 0
  focusId = 0

proc setNvgFocus*(n: NvgNode) =
  focusId = if n.isNil: 0 else: n.id.uint32

proc nvgFocusId*(): uint32 = focusId
proc nvgHoveredId*(): uint32 = hoveredId

proc findById*(root: NvgNode, id: uint32): NvgNode =
  if root.id.uint32 == id:
    return root
  for c in root.children:
    if c of NvgNode:
      let hit = findById(NvgNode(c), id)
      if not hit.isNil:
        return hit
  nil

proc dispatchNvgInput*(root: NvgNode, ev: NvgInputEvent): bool =
  ## Routes `ev` to the deepest handler. Returns true when consumed.
  case ev.kind
  of nekMove, nekDrag:
    let hit = root.hitTest(ev.x, ev.y)
    let hitId = if hit.isNil: 0u32 else: hit.id.uint32
    if hitId != hoveredId:
      let prev = hoveredId
      hoveredId = hitId
      if prev != 0:
        let ph = hoverHandlers.getOrDefault(prev)
        if not ph.isNil:
          let pn = root.findById(prev)
          if not pn.isNil:
            ph(pn, false)
      if hitId != 0 and not hit.isNil:
        let hh = hoverHandlers.getOrDefault(hitId)
        if not hh.isNil:
          hh(hit, true)
    if ev.kind == nekDrag and not hit.isNil:
      let h = pressHandlers.getOrDefault(hit.id.uint32)
      if not h.isNil:
        h(hit, ev)
        return true
    result = not hit.isNil
  of nekPress:
    let hit = root.hitTest(ev.x, ev.y)
    if hit.isNil:
      return false
    focusId = hit.id.uint32
    let h = pressHandlers.getOrDefault(hit.id.uint32)
    if not h.isNil:
      h(hit, ev)
      return true
    result = true
  of nekRelease:
    let hit = root.hitTest(ev.x, ev.y)
    if hit.isNil:
      return false
    let h = pressHandlers.getOrDefault(hit.id.uint32)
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
    result = false
