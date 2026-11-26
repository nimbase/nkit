import unittest
import nvg
import nkit/nvgui

suite "nvgui sugar":
  test "text constructors mirror gui sugar sizes":
    if not hasUiFont():
      echo "SKIP: no system font"
    else:
      let t = text("hi", 14.0, fwRegular)
      check t of NvgLabel
      let h = h1("Title")
      check h of NvgLabel
      check NvgLabel(h).fontSize == 26.0
      check NvgLabel(h).weight == fwBold
      let para = p("body")
      check NvgLabel(para).fontSize == 13.0

  test "setText/getText route by runtime kind":
    if not hasUiFont():
      echo "SKIP: no system font"
    else:
      var l = text("a")
      setText(l, "b")
      check getText(l) == "b"
      var b = button("go")
      setText(b, "stop")
      check getText(b) == "stop"
      var box = nvgLeaf(10, 10)
      setText(box, "noop")
      check getText(box) == ""

  test "button constructor wires tap":
    if not hasUiFont():
      echo "SKIP: no system font"
    else:
      clearNvgHandlers()
      var taps = 0
      let b = button("tap me", proc() = inc taps)
      check b of NvgButton
      let headless = newNvgHeadless(200, 80, b)
      headless.clear(nvgWindowBg())
      headless.frame()
      let cx = b.absX + b.frame.width * 0.5
      let cy = b.absY + b.frame.height * 0.5
      check dispatchNvgInput(b, NvgInputEvent(kind: nekPress, x: cx,
        y: cy))
      check dispatchNvgInput(b, NvgInputEvent(kind: nekRelease, x: cx,
        y: cy))
      check taps == 1

  test "slider and switch constructors wire handlers":
    clearNvgHandlers()
    var intval = -1.0
    var onoff = false
    var seen = false
    let s = slider(30.0, 0.0, 100.0)
    check s of NvgSlider
    check NvgSlider(s).getValue() == 30.0
    onChanged(s, proc(v: float64) =
      intval = v)
    NvgSlider(s).setValue(70.0)
    check intval == 70.0
    let sw = `switch`(false)
    check sw of NvgSwitch
    onToggled(sw, proc(on: bool) =
      onoff = on
      seen = true)
    NvgSwitch(sw).setOn(true)
    check onoff and seen

  test "combinators compose and lay out":
    if not hasUiFont():
      echo "SKIP: no system font"
    else:
      let tree = padding(
        column(
          h1("T"),
          row(button("a"), button("b")).spacing(12.0),
          bar(0.5)
        ).spacing(8.0),
        10.0)
      let headless = newNvgHeadless(300, 200, tree)
      headless.clear(nvgWindowBg())
      headless.frame()
      # Padding offsets the column; children stack vertically.
      check tree.children[0].frame.x == 10.0
      check tree.children[0].frame.width == 280.0
