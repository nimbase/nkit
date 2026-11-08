## Native tab strip: scrollable cell row with close buttons, a `+`
## button, an insertion marker, and in-window drag reorder.
##
## Content-agnostic: cells are `(title, id)` pairs and only indices and
## ids cross the bridge. Index space always mirrors the owner's tab
## order; `move(fromIdx, toIdx)` names an insertion position among the
## current cells (Swift parity: the owner removes then inserts clamped,
## so dropping back onto the dragged cell is a no-op).
##
## Programmatic `selectStripIndex` never emits; only user clicks do, so
## host<->strip sync cannot loop.
import std/tables
import ../foundation/id_allocator
import ../foundation/event
import ../foundation/event_emitter
import ./view

when defined(macosx) and not defined(ios):
  import ../platform/macos/nsfunctions

export view

const
  tabStripSelect* = 0.cint
  tabStripClose* = 1.cint
  tabStripNewTab* = 2.cint
  tabStripMove* = 3.cint

type
  TabStripSelectEvent* = ref object of GuiEvent
    stripId*: Id
    index*: int

  TabStripCloseEvent* = ref object of GuiEvent
    stripId*: Id
    index*: int

  TabStripNewTabEvent* = ref object of GuiEvent
    stripId*: Id

  TabStripMoveEvent* = ref object of GuiEvent
    stripId*: Id
    fromIdx*: int
    toIdx*: int

  TabStrip* = ref object of View

var liveTabStrips: Table[uint32, TabStrip]

method typeName(e: TabStripSelectEvent): string = "TabStripSelectEvent"
method typeName(e: TabStripCloseEvent): string = "TabStripCloseEvent"
method typeName(e: TabStripNewTabEvent): string = "TabStripNewTabEvent"
method typeName(e: TabStripMoveEvent): string = "TabStripMoveEvent"

proc newTabStripSelectEvent*(stripId: Id, index: int): TabStripSelectEvent =
  result = TabStripSelectEvent(stripId: stripId, index: index)
  discard stamp(result)

proc newTabStripCloseEvent*(stripId: Id, index: int): TabStripCloseEvent =
  result = TabStripCloseEvent(stripId: stripId, index: index)
  discard stamp(result)

proc newTabStripNewTabEvent*(stripId: Id): TabStripNewTabEvent =
  result = TabStripNewTabEvent(stripId: stripId)
  discard stamp(result)

proc newTabStripMoveEvent*(stripId: Id, fromIdx, toIdx: int): TabStripMoveEvent =
  result = TabStripMoveEvent(stripId: stripId, fromIdx: fromIdx, toIdx: toIdx)
  discard stamp(result)

when defined(macosx) and not defined(ios):
  proc tabstripEventTrampoline(widgetId: uint32, kind: cint, a, b: int64,
                               ctx: pointer) {.cdecl.} =
    let s = liveTabStrips.getOrDefault(widgetId)
    if s.isNil:
      return
    case kind
    of tabStripSelect:
      emitAsync(s, newTabStripSelectEvent(s.id, int(a)))
    of tabStripClose:
      emitAsync(s, newTabStripCloseEvent(s.id, int(a)))
    of tabStripNewTab:
      emitAsync(s, newTabStripNewTabEvent(s.id))
    of tabStripMove:
      emitAsync(s, newTabStripMoveEvent(s.id, int(a), int(b)))
    else:
      discard

var tabstripCallbacksArmed = false

proc ensureTabStripCallbacks*() =
  when defined(macosx) and not defined(ios):
    if not tabstripCallbacksArmed:
      naTabstripSetEventCallback(tabstripEventTrampoline, nil)
      tabstripCallbacksArmed = true

proc newTabStrip*(): TabStrip =
  ensureTabStripCallbacks()
  let vid = allocate(typeTagGuiWidget)
  when defined(macosx) and not defined(ios):
    let nativePtr = naTabstripCreate(vid.uint32)
  else:
    let nativePtr: pointer = nil
  result = TabStrip()
  discard wrapView(result, nativePtr, vid)
  liveTabStrips[vid.uint32] = result

proc setStripTabs*(s: TabStrip, titles: openArray[string],
                   ids: openArray[uint64]) =
  ## Replaces the cells. `titles` and `ids` run in parallel; the strip
  ## keeps no selection across this call, so follow with
  ## `selectStripIndex`.
  doAssert titles.len == ids.len, "setStripTabs: titles/ids length mismatch"
  when defined(macosx) and not defined(ios):
    var cstrs = newSeq[cstring](titles.len)
    for i, t in titles:
      cstrs[i] = t.cstring
    var idarr = newSeq[uint64](ids.len)
    for i, v in ids:
      idarr[i] = v
    let tp = if cstrs.len > 0: addr cstrs[0] else: nil
    let ip = if idarr.len > 0: addr idarr[0] else: nil
    # Keep the backing arrays alive for the duration of the call only;
    # ObjC copies titles and ids into NSString/NSNumber containers.
    naTabstripSetTabs(s.native, cast[ptr cstring](tp),
                      cast[ptr uint64](ip), cint(titles.len))

proc selectStripIndex*(s: TabStrip, index: int) =
  ## Silent programmatic selection (user clicks still emit).
  when defined(macosx) and not defined(ios):
    naTabstripSelect(s.native, int64(index))

proc stripSelectedIndex*(s: TabStrip): int =
  when defined(macosx) and not defined(ios):
    int(naTabstripSelected(s.native))
  else:
    -1

proc stripTabCount*(s: TabStrip): int =
  when defined(macosx) and not defined(ios):
    int(naTabstripCount(s.native))
  else:
    0

proc stripTabTitle*(s: TabStrip, index: int): string =
  when defined(macosx) and not defined(ios):
    $naTabstripTitle(s.native, cint(index))
  else:
    ""

proc plusArmed*(s: TabStrip): bool =
  ## Whether the `+` button is wired to an action target. Pins the
  ## setTabs target-rebuild regression (controls hold targets weakly).
  when defined(macosx) and not defined(ios):
    naTabstripPlusArmed(s.native)
  else:
    false

proc setStripLeadingInset*(s: TabStrip, points: float64) =
  ## Shifts only the tab cells right by `points`, e.g. clear of traffic
  ## lights under a hidden titlebar. The strip frame and the pinned `+`
  ## button are unaffected; insertion math follows cell frames.
  when defined(macosx) and not defined(ios):
    naTabstripSetLeadingInset(s.native, points)

proc stripCellFrame*(s: TabStrip, index: int): tuple[x, w: float64] =
  ## Headless seam: frame of one cell in document coordinates.
  result = (0.0, 0.0)
  when defined(macosx) and not defined(ios):
    var x, w: float64
    naTabstripCellFrame(s.native, cint(index), addr x, addr w)
    result = (x, w)

proc stripCloseFrame*(s: TabStrip, index: int): tuple[x, y, w, h: float64] =
  ## Headless seam: close-button frame in strip coordinates.
  result = (0.0, 0.0, 0.0, 0.0)
  when defined(macosx) and not defined(ios):
    var x, y, w, h: float64
    naTabstripCloseFrame(s.native, cint(index), addr x, addr y, addr w, addr h)
    result = (x, y, w, h)

proc destroy*(s: TabStrip) =
  when defined(macosx) and not defined(ios):
    naTabstripFree(s.nativeKey, s.native)
    s.native = nil
  liveTabStrips.del(s.nativeKey)
  shutdownEmitter[GuiEvent](s)

proc onStripSelect*(s: TabStrip,
                    handler: proc(e: TabStripSelectEvent)): ListenerId =
  addListener[GuiEvent, TabStripSelectEvent](s, handler)

proc onStripClose*(s: TabStrip,
                   handler: proc(e: TabStripCloseEvent)): ListenerId =
  addListener[GuiEvent, TabStripCloseEvent](s, handler)

proc onStripNewTab*(s: TabStrip,
                    handler: proc(e: TabStripNewTabEvent)): ListenerId =
  addListener[GuiEvent, TabStripNewTabEvent](s, handler)

proc onStripMove*(s: TabStrip,
                  handler: proc(e: TabStripMoveEvent)): ListenerId =
  addListener[GuiEvent, TabStripMoveEvent](s, handler)

proc fireTestStrip*(s: TabStrip, kind: cint, a = 0, b = 0) =
  ## Headless test hook: routes straight to the event trampoline.
  when defined(macosx) and not defined(ios):
    naTabstripFire(s.nativeKey, kind, int64(a), int64(b))

proc testClick*(s: TabStrip, index: int, isClose = false) =
  ## Click simulation: drives the real control path (button target /
  ## action for `x`, cell click otherwise) without AppKit event routing.
  when defined(macosx) and not defined(ios):
    naTabstripTestClick(s.native, cint(index), isClose)

proc stripHitTest*(s: TabStrip, x, y: float64): int =
  ## Hit-test seam: cell index at a point in strip coordinates, -10 for
  ## a close button, -11 for `+`, -2 for any other view, -1 for nothing.
  when defined(macosx) and not defined(ios):
    int(naTabstripHitTest(s.native, x, y))
  else:
    -1

proc debugTree*(s: TabStrip): string =
  ## Dumps the strip's view subtree (class + frame). Headless diagnosis.
  when defined(macosx) and not defined(ios):
    $naTabstripDebugTree(s.native)
  else:
    ""

proc windowHitClass*(s: TabStrip, x, y: float64): string =
  ## Window-level hit test at a strip point: which view owns the click
  ## once theme frame + titlebar are in the loop.
  when defined(macosx) and not defined(ios):
    $naTabstripWindowHitClass(s.native, x, y)
  else:
    ""

proc mousedownCount*(): int =
  ## Press-delivery counter: cell mouseDown: invocations.
  when defined(macosx) and not defined(ios):
    int(naTabstripMousedownCount())
  else:
    0

proc mousedownReset*() =
  when defined(macosx) and not defined(ios):
    naTabstripMousedownReset()

proc testSendDown*(s: TabStrip, x, y: float64) =
  ## Routes a synthetic mouseDown through the window's real sendEvent:.
  when defined(macosx) and not defined(ios):
    naTabstripTestSendDown(s.native, x, y)

proc testRealClick*(s: TabStrip, x, y: float64) =
  ## Posts a real down+up pair through the NSApp queue (full live path).
  when defined(macosx) and not defined(ios):
    naTabstripTestRealClick(s.native, x, y)
