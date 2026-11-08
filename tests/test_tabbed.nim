import unittest
import nkit/foundation/geometry
import nkit/gui/tabbed
import nkit/gui/view
import nkit/gui/webview
import nkit/foundation/dispatcher

proc frameX(v: View): float64 =
  getFrameRect(v).x

suite "tabbed host: parking, never hidden":
  test "switch keeps all children parented and unhidden":
    let host = newTabbedHost()
    defer:
      host.destroy()
    let a = newPlainView()
    let b = newPlainView()
    let c = newPlainView()
    let ida = host.addTab("a", a)
    let idb = host.addTab("b", b)
    let idc = host.addTab("c", c)
    check host.tabCount() == 3
    check host.selected == idc
    host.selectTab(ida)
    check host.selected == ida
    check subviewCount(host) == 3
    check not isHidden(a)
    check not isHidden(b)
    check not isHidden(c)
    check frameX(a) == 0.0
    check frameX(b) == tabbedParkingX
    check frameX(c) == tabbedParkingX
    host.selectTab(idb)
    check frameX(b) == 0.0
    check frameX(a) == tabbedParkingX
    check subviewCount(host) == 3

  test "selection event fires once per change":
    let host = newTabbedHost()
    defer:
      host.destroy()
    let a = newPlainView()
    let b = newPlainView()
    let ida = host.addTab("a", a, select = false)
    let idb = host.addTab("b", b, select = false)
    var got: seq[int] = @[]
    discard host.onTabbedSelect(proc(e: TabbedSelectedEvent) =
      got.add(int(e.tabId)))
    host.selectTab(idb)
    host.selectTab(idb) # same tab: no event
    host.selectTab(ida)
    discard runMainThreadLoopFor(100)
    # first addTab auto-selects (pages.len == 1) and emits, then idb, then ida
    check got == @[int(ida), int(idb), int(ida)]

  test "detach reselects neighbor and keeps content alive":
    let host = newTabbedHost()
    defer:
      host.destroy()
    let a = newPlainView()
    let b = newPlainView()
    let c = newPlainView()
    discard host.addTab("a", a)
    let idb = host.addTab("b", b)
    let idc = host.addTab("c", c)
    host.selectTab(idb)
    let outB = host.detachTab(idb)
    check outB == b
    check host.tabCount() == 2
    # detached index 1 of [a, b, c] -> neighbor at clamped index 1 is c
    check host.selected == idc
    check subviewCount(host) == 2
    check host.selectedContent() == c
    check frameX(c) == 0.0
    outB.destroy()

  test "detach preserves order (no swap-with-last)":
    let host = newTabbedHost()
    defer:
      host.destroy()
    let a = newPlainView()
    let b = newPlainView()
    let c = newPlainView()
    let ida = host.addTab("a", a)
    discard host.addTab("b", b)
    discard host.addTab("c", c)
    let outA = host.detachTab(ida)
    check outA == a
    check host.tabTitles() == @["b", "c"]
    check subviewCount(host) == 2
    outA.destroy()
    for p in [b, c]:
      discard host.detachTab(host.pages[0].id)
      p.destroy()

  test "remove last tab clears selection":
    let host = newTabbedHost()
    defer:
      host.destroy()
    let a = newPlainView()
    let ida = host.addTab("only", a)
    check host.selected == ida
    let outA = host.detachTab(ida)
    check host.tabCount() == 0
    check host.selected == tabIdNone
    check host.selectedContent().isNil
    check subviewCount(host) == 0
    outA.destroy()

  test "webview tab survives switch away and back":
    let host = newTabbedHost()
    defer:
      host.destroy()
    let wv = newWebView()
    let other = newPlainView()
    let idw = host.addTab("term", wv)
    discard host.addTab("other", other)
    check host.selected != idw
    check subviewCount(host) == 2
    check not isHidden(wv)
    host.selectTab(idw)
    check host.selected == idw
    check host.selectedContent() == wv
    check not isHidden(wv)
    check frameX(wv) == 0.0
    check subviewCount(host) == 2
    let outW = host.detachTab(idw)
    WebView(outW).destroy()

  test "host resize reframes current child":
    let host = newTabbedHost()
    defer:
      host.destroy()
    host.setFrameRect(rectangle(0, 0, 400, 300))
    let a = newPlainView()
    discard host.addTab("a", a)
    let f = getFrameRect(a)
    check f.width == 400.0
    check f.height == 300.0
    host.setFrameRect(rectangle(0, 0, 800, 600))
    let f2 = getFrameRect(a)
    check f2.width == 800.0
    check f2.height == 600.0
    check frameX(a) == 0.0
