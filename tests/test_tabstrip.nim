import unittest
import nkit/foundation/dispatcher
import nkit/foundation/geometry
import nkit/window
import nkit/gui/tabbed
import nkit/gui/tabstrip
import nkit/gui/view

suite "tab strip: cells, events, binder":
  test "set/select/count/title round trip":
    let s = newTabStrip()
    defer:
      s.destroy()
    check s.plusArmed()
    s.setStripTabs(["a", "bb", "ccc"], [11'u64, 22, 33])
    check s.plusArmed() # setTabs rebuild must not disarm `+`
    check s.stripTabCount() == 3
    s.selectStripIndex(1)
    check s.stripSelectedIndex() == 1
    check s.stripTabTitle(0) == "a"
    check s.stripTabTitle(2) == "ccc"
    check s.stripTabTitle(9) == ""

  test "leading inset shifts cells, not the strip":
    let s = newTabStrip()
    defer:
      s.destroy()
    s.setStripTabs(["a", "bb"], [1'u64, 2])
    check s.stripCellFrame(0).x == 0.0
    s.setStripLeadingInset(72.0)
    check s.stripCellFrame(0).x == 72.0
    check s.stripCellFrame(1).x > 72.0
    s.setStripTabs(["a", "bb", "ccc"], [1'u64, 2, 3])
    check s.stripCellFrame(0).x == 72.0 # survives rebuild
    check s.plusArmed()
    # close button is a live 16x16 target at the cell's trailing edge
    let cf = s.stripCellFrame(2)
    let bf = s.stripCloseFrame(2)
    check bf.w == 16.0
    check bf.h == 16.0
    check abs((bf.x + bf.w) - (cf.x + cf.w - 4.0)) < 1.0

  test "programmatic select is silent, fire hook routes":
    let s = newTabStrip()
    defer:
      s.destroy()
    s.setStripTabs(["a", "b"], [1'u64, 2])
    var selects: seq[int] = @[]
    var closes: seq[int] = @[]
    var news = 0
    var moves: seq[(int, int)] = @[]
    discard s.onStripSelect(proc(e: TabStripSelectEvent) =
      selects.add(e.index))
    discard s.onStripClose(proc(e: TabStripCloseEvent) =
      closes.add(e.index))
    discard s.onStripNewTab(proc(e: TabStripNewTabEvent) = inc news)
    discard s.onStripMove(proc(e: TabStripMoveEvent) =
      moves.add((e.fromIdx, e.toIdx)))
    s.selectStripIndex(1) # silent
    discard runMainThreadLoopFor(50)
    check selects.len == 0
    s.fireTestStrip(tabStripSelect, 0)
    s.fireTestStrip(tabStripClose, 1)
    s.fireTestStrip(tabStripNewTab)
    s.fireTestStrip(tabStripMove, 0, 1)
    discard runMainThreadLoopFor(100)
    check selects == @[0]
    check closes == @[1]
    check news == 1
    check moves == @[(0, 1)]

  test "real control clicks route (button target wiring)":
    let s = newTabStrip()
    defer:
      s.destroy()
    s.setStripTabs(["a", "b"], [1'u64, 2])
    var selects: seq[int] = @[]
    var closes: seq[int] = @[]
    discard s.onStripSelect(proc(e: TabStripSelectEvent) =
      selects.add(e.index))
    discard s.onStripClose(proc(e: TabStripCloseEvent) =
      closes.add(e.index))
    s.testClick(1) # cell click path
    s.testClick(0, isClose = true) # real x button target/action
    s.setStripTabs(["a", "b", "c"], [1'u64, 2, 3]) # rebuild targets
    s.testClick(2, isClose = true) # still wired after rebuild
    discard runMainThreadLoopFor(100)
    check selects == @[1]
    check closes == @[0, 2]

  test "binder mirrors host order, selection, titles":
    let host = newTabbedHost()
    let s = newTabStrip()
    defer:
      host.destroy()
      s.destroy()
    var closed: seq[int] = @[]
    var created = 0
    var moved: seq[(int, int)] = @[]
    host.bindStrip(s,
      proc(id: TabId, content: View) =
        closed.add(int(id))
        content.destroy(),
      proc() = (inc created),
      proc(id: TabId, toIdx: int) = moved.add((int(id), toIdx)))
    discard runMainThreadLoopFor(50)
    let a = newPlainView()
    let b = newPlainView()
    let c = newPlainView()
    let ida = host.addTab("a", a)
    let idb = host.addTab("b", b)
    let idc = host.addTab("c", c)
    discard runMainThreadLoopFor(100)
    check s.stripTabCount() == 3
    check s.stripTabTitle(2) == "c"
    check host.selected == idc
    check s.stripSelectedIndex() == 2
    # strip select drives host
    s.fireTestStrip(tabStripSelect, 0)
    discard runMainThreadLoopFor(100)
    check host.selected == ida
    check s.stripSelectedIndex() == 0
    # title change syncs via changed event
    check host.setTabTitle(idb, "bee")
    discard runMainThreadLoopFor(100)
    check s.stripTabTitle(1) == "bee"
    # move applies Swift remove-then-insert-clamped: [a,bee,c] -> [bee,c,a]
    s.fireTestStrip(tabStripMove, 0, 2)
    discard runMainThreadLoopFor(100)
    check host.tabTitles() == @["bee", "c", "a"]
    check moved == @[(int(ida), 2)]
    check s.stripTabTitle(0) == "bee"
    check s.stripTabTitle(2) == "a"
    # close detaches and hands content to the owner
    s.fireTestStrip(tabStripClose, 0)
    discard runMainThreadLoopFor(100)
    check closed == @[int(idb)]
    check host.tabCount() == 2
    check s.stripTabCount() == 2
    # plus button reaches the owner
    s.fireTestStrip(tabStripNewTab)
    discard runMainThreadLoopFor(100)
    check created == 1

suite "tab strip hit testing in a real window":
  test "cell bodies and buttons are hit, plus stays reachable":
    let w = newWindow()
    defer:
      w.free()
    w.setSize(size(800, 200))
    let s = newTabStrip()
    defer:
      s.destroy()
    s.setStripTabs(["alpha", "beta"], [1'u64, 2])
    setContent(w, s)
    s.setFrameRect(rectangle(0, 0, 800, 32))
    s.layoutNow()
    let c0 = s.stripCellFrame(0)
    check s.stripHitTest(c0.x + 5.0, 16.0) == 0
    let c1 = s.stripCellFrame(1)
    check s.stripHitTest(c1.x + 5.0, 16.0) == 1
    let b0 = s.stripCloseFrame(0)
    check b0.w == 16.0
    check s.stripHitTest(b0.x + 8.0, b0.y + 8.0) == -10
    check s.stripHitTest(795.0, 16.0) == -11
