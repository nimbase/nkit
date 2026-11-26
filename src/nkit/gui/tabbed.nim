## Parking tab host: one visible page, the rest parked off-screen.
##
## Unlike `tabs.nim` (a segmented control that hides inactive pages),
## this host never hides and never removes children. Switching moves
## non-current pages to `x = -10000` and frames the current page to the
## host bounds, all inside one ObjC call (`na_tabhost_show`). A parked
## `WKWebView` keeps its layers and never observes `document.hidden`,
## so media keeps playing and returning costs no re-raster — the same
## tradeoff the Swift reference documents for its `showChild`.
##
## Content is any `View`. The host itself is a leaf in the solver tree;
## page frames are managed natively, so never put host children through
## `fillParent` (that would stack competing constraints).
import std/tables
import ../foundation/geometry
import ../foundation/id_allocator
import ../foundation/event
import ../foundation/event_emitter
import ./view
import ./tabstrip

when defined(ios):
  import ../platform/ios/uifunctions
elif defined(macosx) and not defined(ios):
  import ../platform/macos/nsfunctions

export view

const tabbedParkingX* = -10000.0
  ## Off-screen origin parked pages are moved to. Must match
  ## `na_tabhost_parking_x` in widgets/tabbed.m.

type
  TabId* = distinct int

func `==`*(a, b: TabId): bool {.borrow.}
func `$`*(id: TabId): string {.borrow.}

const tabIdNone* = TabId(0)

type
  TabbedSelectedEvent* = ref object of GuiEvent
    hostId*: Id
    tabId*: TabId

  TabbedChangedEvent* = ref object of GuiEvent
    ## Structural change: add, detach, title, or reorder. The strip
    ## binder re-syncs titles and selection on this.
    hostId*: Id

  TabbedMovedEvent* = ref object of GuiEvent
    hostId*: Id
    tabId*: TabId
    toIndex*: int

  TabPage* = object
    id*: TabId
    title*: string
    content*: View

  TabbedHost* = ref object of View
    pages*: seq[TabPage]
    selected*: TabId

var tabbedSeq = 0

proc freshTabId(): TabId =
  inc tabbedSeq
  TabId(tabbedSeq)

method typeName(e: TabbedSelectedEvent): string = "TabbedSelectedEvent"
method typeName(e: TabbedChangedEvent): string = "TabbedChangedEvent"
method typeName(e: TabbedMovedEvent): string = "TabbedMovedEvent"

proc newTabbedSelectedEvent*(hostId: Id, tabId: TabId): TabbedSelectedEvent =
  result = TabbedSelectedEvent(hostId: hostId, tabId: tabId)
  discard stamp(result)

proc newTabbedChangedEvent*(hostId: Id): TabbedChangedEvent =
  result = TabbedChangedEvent(hostId: hostId)
  discard stamp(result)

proc newTabbedMovedEvent*(hostId: Id, tabId: TabId,
                          toIndex: int): TabbedMovedEvent =
  result = TabbedMovedEvent(hostId: hostId, tabId: tabId, toIndex: toIndex)
  discard stamp(result)

proc showCurrent*(host: TabbedHost)
  ## Frames the selected page to the host bounds and parks the rest.

when defined(macosx) and not defined(ios):
  var tabbedWatches = initTable[uint32, TabbedHost]()

  proc tabhostFrameTrampoline(w, h: cdouble, ctx: pointer) {.cdecl.} =
    let key = uint32(cast[int](ctx))
    if tabbedWatches.hasKey(key):
      let host = tabbedWatches[key]
      if not host.isNil:
        host.showCurrent()

proc newTabbedHost*(): TabbedHost =
  when defined(macosx) or defined(ios) or defined(linux):
    let nativePtr = naViewCreate()
  else:
    let nativePtr: pointer = nil
  result = TabbedHost(selected: tabIdNone)
  discard wrapView(result, nativePtr)
  when defined(macosx) and not defined(ios):
    tabbedWatches[result.nativeKey] = result
    naViewSetFrameCallback(result.native, tabhostFrameTrampoline,
                           cast[pointer](int(result.nativeKey)))

func findIndex(host: TabbedHost, id: TabId): int =
  for i, p in host.pages:
    if p.id == id:
      return i
  -1

func hasTab*(host: TabbedHost, id: TabId): bool =
  host.findIndex(id) >= 0

func tabCount*(host: TabbedHost): int =
  host.pages.len

func tabTitles*(host: TabbedHost): seq[string] =
  for p in host.pages:
    result.add(p.title)

proc tabContent*(host: TabbedHost, id: TabId): View =
  let i = host.findIndex(id)
  if i >= 0:
    host.pages[i].content
  else:
    nil

proc selectedContent*(host: TabbedHost): View =
  host.tabContent(host.selected)

proc setTabTitle*(host: TabbedHost, id: TabId, title: string): bool =
  let i = host.findIndex(id)
  if i < 0:
    return false
  if host.pages[i].title == title:
    return true
  host.pages[i].title = title
  emitAsync(host, newTabbedChangedEvent(host.id))
  true

proc showCurrent*(host: TabbedHost) =
  ## Frames the selected page to the host bounds and parks the rest.
  ## Parking keeps every child parented and unhidden by construction.
  if host.isNil or host.native.isNil:
    return
  let cur = host.selectedContent()
  when defined(macosx) and not defined(ios):
    let childPtr = if cur.isNil: nil else: cur.native
    naTabhostShow(host.native, childPtr)
  else:
    let f = getFrameRect(host)
    for p in host.pages:
      setHidden(p.content, false)
      if p.id == host.selected and not cur.isNil:
        setFrameRect(p.content, rectangle(0, 0, f.width, f.height))
      else:
        setFrameRect(p.content,
          rectangle(tabbedParkingX, 0, f.width, f.height))

proc addTab*(host: TabbedHost, title: string, content: View,
            select = true): TabId =
  ## Parents `content` (Cocoa re-parents automatically when it already
  ## has a superview, which is what cross-window adoption relies on)
  ## and optionally selects the new tab.
  result = freshTabId()
  addSubview(host, content)
  host.pages.add(TabPage(id: result, title: title, content: content))
  emitAsync(host, newTabbedChangedEvent(host.id))
  if select or host.pages.len == 1:
    host.selected = result
    host.showCurrent()
    emitAsync(host, newTabbedSelectedEvent(host.id, result))
  else:
    # Park the newcomer without disturbing the current page.
    host.showCurrent()

proc selectTab*(host: TabbedHost, id: TabId) =
  if id == tabIdNone or id == host.selected or not host.hasTab(id):
    return
  host.selected = id
  host.showCurrent()
  emitAsync(host, newTabbedSelectedEvent(host.id, id))

proc detachTab*(host: TabbedHost, id: TabId): View =
  ## Unparents the tab's content without destroying it and returns it;
  ## the caller owns destruction (typed `destroy`, since `View.destroy`
  ## is not virtual) or re-adoption into another host. Reselects the
  ## neighbor at the clamped index, mirroring the Swift window
  ## controller's remove/detach rule. Returns nil when unknown.
  let i = host.findIndex(id)
  if i < 0:
    return nil
  result = host.pages[i].content
  host.pages.delete(i)
  removeFromParent(result)
  if host.selected == id:
    if host.pages.len == 0:
      host.selected = tabIdNone
    else:
      host.selected = host.pages[min(i, host.pages.len - 1)].id
  host.showCurrent()
  emitAsync(host, newTabbedChangedEvent(host.id))

proc moveHostTab*(host: TabbedHost, fromIdx, toIdx: int): TabId =
  ## Remove-then-insert-clamped reorder (Swift `moveTab` rule), so
  ## dropping back onto the dragged cell is a no-op. Returns the moved
  ## id, or `tabIdNone` when `fromIdx` is out of range. Emits changed
  ## and moved events.
  result = tabIdNone
  if fromIdx < 0 or fromIdx >= host.pages.len:
    return
  let page = host.pages[fromIdx]
  host.pages.delete(fromIdx)
  let t = min(max(toIdx, 0), host.pages.len)
  host.pages.insert(page, t)
  result = page.id
  host.showCurrent()
  emitAsync(host, newTabbedChangedEvent(host.id))
  emitAsync(host, newTabbedMovedEvent(host.id, page.id,
                                      host.findIndex(page.id)))

proc destroy*(host: TabbedHost) =
  when defined(macosx) and not defined(ios):
    tabbedWatches.del(host.nativeKey)
  freeNative(host)
  shutdownEmitter[GuiEvent](host)

proc onTabbedSelect*(host: TabbedHost,
                     handler: proc(e: TabbedSelectedEvent)): ListenerId =
  addListener[GuiEvent, TabbedSelectedEvent](host, handler)

proc onTabbedChanged*(host: TabbedHost,
                      handler: proc(e: TabbedChangedEvent)): ListenerId =
  addListener[GuiEvent, TabbedChangedEvent](host, handler)

proc onTabbedMoved*(host: TabbedHost,
                    handler: proc(e: TabbedMovedEvent)): ListenerId =
  addListener[GuiEvent, TabbedMovedEvent](host, handler)

# --- Strip binder ----------------------------------------------------------
# Keeps a TabStrip mirroring a TabbedHost: titles and selection sync on
# host events, strip gestures drive host ops. Close and new-tab need an
# owner decision (destroy content? spawn what?), so they arrive as
# callbacks; moves apply directly to host order.

proc syncStrip*(host: TabbedHost, strip: TabStrip) =
  ## Pushes current titles, ids, and selection into the strip.
  var titles = newSeq[string](host.pages.len)
  var ids = newSeq[uint64](host.pages.len)
  for i, p in host.pages:
    titles[i] = p.title
    ids[i] = uint64(int(p.id))
  strip.setStripTabs(titles, ids)
  strip.selectStripIndex(host.findIndex(host.selected))

proc bindStrip*(host: TabbedHost, strip: TabStrip,
                onCloseTab: proc(id: TabId, content: View),
                onNewTab: proc() = nil,
                onMoveTab: proc(id: TabId, toIndex: int) = nil) =
  ## Two-way binding. `onCloseTab` owns the detached content (destroy it
  ## with its typed destroy, since `View.destroy` is not virtual).
  syncStrip(host, strip)
  discard host.onTabbedChanged(proc(e: TabbedChangedEvent) =
    syncStrip(host, strip))
  discard host.onTabbedSelect(proc(e: TabbedSelectedEvent) =
    strip.selectStripIndex(host.findIndex(e.tabId)))
  discard strip.onStripSelect(proc(e: TabStripSelectEvent) =
    if e.index >= 0 and e.index < host.pages.len:
      host.selectTab(host.pages[e.index].id))
  discard strip.onStripClose(proc(e: TabStripCloseEvent) =
    if e.index >= 0 and e.index < host.pages.len:
      let id = host.pages[e.index].id
      let content = host.detachTab(id)
      if not content.isNil:
        onCloseTab(id, content))
  discard strip.onStripNewTab(proc(e: TabStripNewTabEvent) =
    if not onNewTab.isNil:
      onNewTab())
  discard strip.onStripMove(proc(e: TabStripMoveEvent) =
    let moved = host.moveHostTab(e.fromIdx, e.toIdx)
    if moved != tabIdNone and not onMoveTab.isNil:
      onMoveTab(moved, host.findIndex(moved)))
