import unittest
import nvg
import nkit/nvgui

suite "nvgui input routing (headless)":
  setup:
    clearNvgHandlers()

  test "press dispatches to topmost node and sets focus":
    var log: seq[string] = @[]
    let a = nvgLeaf(100, 60)
    let b = nvgLeaf(80, 60)
    let root = nvgRow(a, b)
    let headless = newNvgHeadless(200, 80, root)
    headless.frame()
    a.onPress(proc(n: NvgNode, ev: NvgInputEvent) =
      log.add("a"))
    b.onPress(proc(n: NvgNode, ev: NvgInputEvent) =
      log.add("b"))
    check dispatchNvgInput(root,
      NvgInputEvent(kind: nekPress, x: 10.0, y: 10.0))
    check log == @["a"]
    check nvgFocusId() == a.id.uint32
    check dispatchNvgInput(root,
      NvgInputEvent(kind: nekPress, x: 150.0, y: 10.0))
    check log == @["a", "b"]
    check nvgFocusId() == b.id.uint32

  test "hover enter/exit fires on change":
    var events: seq[bool] = @[]
    let a = nvgLeaf(100, 60)
    let b = nvgLeaf(80, 60)
    let root = nvgRow(a, b)
    let headless = newNvgHeadless(200, 80, root)
    headless.frame()
    a.onHover(proc(n: NvgNode, entered: bool) =
      events.add(entered))
    check dispatchNvgInput(root,
      NvgInputEvent(kind: nekMove, x: 10.0, y: 10.0))
    check nvgHoveredId() == a.id.uint32
    check dispatchNvgInput(root,
      NvgInputEvent(kind: nekMove, x: 150.0, y: 10.0))
    check events == @[true, false]

  test "key goes to focused node":
    var got = ""
    let a = nvgLeaf(100, 60)
    let root = nvgRow(a)
    let headless = newNvgHeadless(200, 80, root)
    headless.frame()
    a.onKey(proc(n: NvgNode, ev: NvgInputEvent): bool =
      got = "key" & $ev.keycode
      true)
    discard dispatchNvgInput(root,
      NvgInputEvent(kind: nekPress, x: 10.0, y: 10.0))
    check dispatchNvgInput(root,
      NvgInputEvent(kind: nekKeyDown, keycode: 42))
    check got == "key42"

  test "double click fires press path plus double handlers":
    clearNvgHandlers()
    var log: seq[string] = @[]
    let a = nvgLeaf(100, 60)
    let root = nvgRow(a)
    let headless = newNvgHeadless(200, 80, root)
    headless.frame()
    a.onPress(proc(n: NvgNode, ev: NvgInputEvent) =
      log.add($ev.kind))
    a.onDoubleClick(proc(n: NvgNode, ev: NvgInputEvent) =
      log.add("double"))
    # Native sends DOWN then DOUBLE_CLICK for clickCount == 2.
    check dispatchNvgInput(root,
      NvgInputEvent(kind: nekPress, x: 10.0, y: 10.0))
    check dispatchNvgInput(root,
      NvgInputEvent(kind: nekDoubleClick, x: 10.0, y: 10.0))
    check log == @["nekPress", "double"]
    check nvgFocusId() == a.id.uint32

  test "right and middle press, release, click":
    clearNvgHandlers()
    var log: seq[string] = @[]
    var rclicks, mclicks = 0
    let a = nvgLeaf(100, 60)
    let root = nvgRow(a)
    let headless = newNvgHeadless(200, 80, root)
    headless.frame()
    a.onRightPress(proc(n: NvgNode, ev: NvgInputEvent) =
      log.add($ev.kind))
    a.onMiddlePress(proc(n: NvgNode, ev: NvgInputEvent) =
      log.add($ev.kind))
    a.onRightClick(proc(n: NvgNode) = inc rclicks)
    a.onMiddleClick(proc(n: NvgNode) = inc mclicks)
    check dispatchNvgInput(root,
      NvgInputEvent(kind: nekRightPress, x: 10.0, y: 10.0))
    check dispatchNvgInput(root,
      NvgInputEvent(kind: nekRightRelease, x: 10.0, y: 10.0))
    check dispatchNvgInput(root,
      NvgInputEvent(kind: nekMiddlePress, x: 10.0, y: 10.0))
    check dispatchNvgInput(root,
      NvgInputEvent(kind: nekMiddleRelease, x: 10.0, y: 10.0))
    check log == @["nekRightPress", "nekRightRelease", "nekMiddlePress",
      "nekMiddleRelease"]
    check rclicks == 1
    check mclicks == 1

  test "enter and leave fire hover plus directed handlers":
    clearNvgHandlers()
    var events: seq[string] = @[]
    let a = nvgLeaf(100, 60)
    let b = nvgLeaf(80, 60)
    let root = nvgRow(a, b)
    let headless = newNvgHeadless(200, 80, root)
    headless.frame()
    a.onHover(proc(n: NvgNode, entered: bool) =
      events.add("hover:" & $entered))
    a.onEnter(proc(n: NvgNode) = events.add("enter"))
    a.onLeave(proc(n: NvgNode) = events.add("leave"))
    check dispatchNvgInput(root,
      NvgInputEvent(kind: nekEnter, x: 10.0, y: 10.0))
    check nvgHoveredId() == a.id.uint32
    check dispatchNvgInput(root,
      NvgInputEvent(kind: nekMove, x: 150.0, y: 10.0))
    check events == @["hover:true", "enter", "hover:false", "leave"]
