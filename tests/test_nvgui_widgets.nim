import unittest
import std/os
import nvg
import nkit/nvgui

suite "nvgui widgets (headless)":
  test "label measures text and paints ink":
    if hasUiFont():
      let bg = nvgWindowBg()
      let l = newNvgLabel("Hello", 16.0, fwRegular)
      check l.frame.width == 0.0 # not laid out yet
      let headless = newNvgHeadless(220, 60, l)
      headless.clear(bg)
      headless.frame()
      check l.frame.width > 20.0
      check l.frame.height > 8.0
      # Ink present in the left third: pixels far from the theme bg.
      var ink = 0
      for y in 5 ..< 55:
        for x in 5 ..< 70:
          let px = headless.getPixel(x, y)
          if abs(px.r - bg.r) + abs(px.g - bg.g) +
              abs(px.b - bg.b) > 0.3:
            inc ink
      check ink > 10
      l.setText("Hi")
      check l.getText() == "Hi"
    else:
      echo "SKIP: no system font"

  test "button measures, paints bezel, tap fires":
    if hasUiFont():
      clearNvgHandlers()
      let bg = nvgWindowBg()
      var taps = 0
      let b = newNvgButton("increment")
      b.onTap(proc() = inc taps)
      let headless = newNvgHeadless(200, 80, b)
      headless.clear(bg)
      headless.frame()
      check b.frame.width >= 64.0
      check b.frame.height >= 26.0
      # Bezel interior differs from the background.
      let c = headless.getPixel(100, 40)
      check abs(c.r - bg.r) + abs(c.g - bg.g) +
        abs(c.b - bg.b) > 0.05
      check dispatchNvgInput(b, NvgInputEvent(kind: nekPress, x: 100.0,
        y: 40.0))
      check dispatchNvgInput(b, NvgInputEvent(kind: nekRelease, x: 100.0,
        y: 40.0))
      check taps == 1
      b.setEnabled(false)
      check dispatchNvgInput(b, NvgInputEvent(kind: nekPress, x: 100.0,
        y: 40.0))
      check taps == 1 # disabled: no tap
    else:
      echo "SKIP: no system font"

  test "separator is a 1px theme line":
    let root = nvgColumn(nvgLeaf(100, 20), nvgSeparator(),
      nvgLeaf(100, 20))
    discard root.spacing(0.0)
    discard root.crossAlign(caStretch)
    let headless = newNvgHeadless(100, 60, root)
    headless.clear(rgb(255u8, 255u8, 255u8))
    headless.frame()
    let sep = headless.getPixel(50, 20)
    let want = nvgSeparatorColor()
    check abs(sep.r - want.r) < 0.03
    check abs(sep.g - want.g) < 0.03
    check abs(sep.b - want.b) < 0.03

  test "progress fills fraction of the track":
    let p = newNvgProgress(0.5)
    let headless = newNvgHeadless(120, 20, p)
    headless.clear(rgb(255u8, 255u8, 255u8))
    headless.frame()
    check p.frame.width == 120.0
    let bar = headless.getPixel(30, 10)
    let acc = nvgAccent()
    check abs(bar.r - acc.r) < 0.05 and abs(bar.g - acc.g) < 0.05 and
      abs(bar.b - acc.b) < 0.05
    let track = headless.getPixel(90, 10)
    check not (abs(track.r - acc.r) < 0.05 and
      abs(track.g - acc.g) < 0.05 and abs(track.b - acc.b) < 0.05)
    p.setFraction(1.0)
    check p.fraction == 1.0

  test "hover and press mark the button dirty for repaint":
    clearNvgHandlers()
    let b = newNvgButton("x")
    let headless = newNvgHeadless(200, 80, b)
    headless.clear(nvgWindowBg())
    headless.frame()
    check not isDirtyTree(b)
    check dispatchNvgInput(b,
      NvgInputEvent(kind: nekMove, x: 100.0, y: 40.0))
    check b.hovered
    check isDirtyTree(b)
    headless.frame()
    check not isDirtyTree(b)
    check dispatchNvgInput(b,
      NvgInputEvent(kind: nekPress, x: 100.0, y: 40.0))
    check b.pressed
    check isDirtyTree(b)
