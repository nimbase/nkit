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

  test "cached text matches direct rasterization":
    if not hasUiFont():
      echo "SKIP: no system font"
    else:
      let f = uiFont(fwBold)
      var direct = newCanvas(300, 100)
      direct.clear(rgb(255u8, 255u8, 255u8))
      direct.setFillPaint(solidPaint(rgbf(0.1, 0.1, 0.8)))
      discard direct.fillText(f, 24.0, 150.0, 50.0, "Counter", thaCenter,
        tvaMiddle, gridFit = true)
      var cached = newCanvas(300, 100)
      cached.clear(rgb(255u8, 255u8, 255u8))
      var tc: TextImage
      cached.paintCachedText(tc, "Counter", 24.0, fwBold,
        rgbf(0.1, 0.1, 0.8), 150.0, 50.0, thaCenter, tvaMiddle)
      check tc.id != 0
      # Placement is exact (integer-equal ink bboxes). Display text
      # (24px >= sharpen cutoff) steepens AA ramps toward hard stems,
      # so assert the contract, not pixel equality: cores match up to
      # rare tessellation flips, and edge contrast strictly grows.
      proc inkBbox(c: Canvas): tuple[x0, y0, x1, y1: int] =
        result = (10000, 10000, -1, -1)
        for y in 0 ..< 100:
          for x in 0 ..< 300:
            let p = c.surface.getPixel(x, y)
            if abs(p.r - 1.0) + abs(p.g - 1.0) +
                abs(p.b - 1.0) > 0.05:
              result.x0 = min(result.x0, x)
              result.y0 = min(result.y0, y)
              result.x1 = max(result.x1, x)
              result.y1 = max(result.y1, y)
      check inkBbox(direct) == inkBbox(cached)
      let ink = rgbf(0.1, 0.1, 0.8)
      var cores = 0
      var coresOver = 0
      var inkDirect = 0.0
      var inkCached = 0.0
      for y in 0 ..< 100:
        for x in 0 ..< 300:
          let a = direct.surface.getPixel(x, y)
          let c = cached.surface.getPixel(x, y)
          let da = abs(a.r - 1.0) + abs(a.g - 1.0) + abs(a.b - 1.0)
          if da < 0.15:
            inc cores
            let d = abs(a.r - c.r) + abs(a.g - c.g) + abs(a.b - c.b)
            if d > 0.12:
              inc coresOver
          else:
            let di = abs(a.r - ink.r) + abs(a.g - ink.g) +
              abs(a.b - ink.b)
            let ci = abs(c.r - ink.r) + abs(c.g - ink.g) +
              abs(c.b - ink.b)
            inkDirect += di
            inkCached += ci
      check cores > 0
      # Cores match up to rare tessellation flips (<1%); systematic
      # dimming shifts all of them.
      check coresOver * 100 < cores
      # Gamma smoothing moves edge ink toward the ink color (never
      # thins overall) and measurably applies on real text.
      check inkCached < inkDirect
      check inkCached >= inkDirect * 0.6

  test "cached text matches direct for translucent colors":
    # Theme label colors carry alpha < 1; the cache upload must not
    # double-multiply it (surface bytes are premultiplied, images
    # sample straight). Opaque-only testing hid this: dim cores,
    # thousands of mismatched pixels.
    if not hasUiFont():
      echo "SKIP: no system font"
    else:
      for sc in [1.0, 2.0]:
        let W = int(300.0 * sc)
        let H = int(100.0 * sc)
        let col = rgbaf(1.0, 1.0, 1.0, 0.5)
        let bg = rgbaf(0.196, 0.196, 0.196, 1.0)
        let f = uiFont(fwBold)
        var direct = newCanvas(W, H)
        direct.setPixelRatio(sc)
        direct.clear(bg)
        direct.save()
        direct.scale(sc, sc)
        direct.setFillPaint(solidPaint(col))
        discard direct.fillText(f, 24.0, 150.0, 50.0, "Counter",
          thaCenter, tvaMiddle, gridFit = true)
        direct.restore()
        var cached = newCanvas(W, H)
        cached.setPixelRatio(sc)
        cached.clear(bg)
        cached.save()
        cached.scale(sc, sc)
        var tc: TextImage
        cached.paintCachedText(tc, "Counter", 24.0, fwBold, col,
          150.0, 50.0, thaCenter, tvaMiddle)
        cached.restore()
        check tc.id != 0
        # Compare per-pixel coverage (invert the straight composite):
        # placement exact, cores equal, edges lifted toward ink.
        proc covOf(p: NvgColor): float64 =
          clamp((p.r - bg.r) / ((col.r - bg.r) * col.a), 0.0, 1.0)
        var boxD = (10000, 10000, -1, -1)
        var boxC = (10000, 10000, -1, -1)
        var coresOver = 0
        var cores = 0
        var lift = 0.0
        var edgePx = 0
        var thin = 0
        for y in 0 ..< H:
          for x in 0 ..< W:
            let a = direct.surface.getPixel(x, y)
            let b = cached.surface.getPixel(x, y)
            let da = abs(a.r - bg.r) + abs(a.g - bg.g) +
              abs(a.b - bg.b)
            let db = abs(b.r - bg.r) + abs(b.g - bg.g) +
              abs(b.b - bg.b)
            if da > 0.05:
              boxD[0] = min(boxD[0], x)
              boxD[1] = min(boxD[1], y)
              boxD[2] = max(boxD[2], x)
              boxD[3] = max(boxD[3], y)
            if db > 0.05:
              boxC[0] = min(boxC[0], x)
              boxC[1] = min(boxC[1], y)
              boxC[2] = max(boxC[2], x)
              boxC[3] = max(boxC[3], y)
            let ca = covOf(a)
            let cb = covOf(b)
            if ca > 0.99:
              inc cores
              if abs(ca - cb) > 0.06:
                inc coresOver
            elif ca > 0.05:
              inc edgePx
              lift += cb - ca
              if cb < ca - 0.03:
                inc thin
        # Bboxes match to 1 device px: gamma may push the faintest
        # fringe pixel under threshold, which is intended rendering,
        # not misplacement (that was tens of px).
        check abs(boxD[0] - boxC[0]) <= 1
        check abs(boxD[1] - boxC[1]) <= 1
        check abs(boxD[2] - boxC[2]) <= 1
        check abs(boxD[3] - boxC[3]) <= 1
        check cores > 0
        # Rare tessellation flips (<1% of cores/edges); systematic
        # dimming shifts all of them.
        check coresOver * 100 < cores
        # Fitted tile vs fitted direct can disagree on isolated edge
        # pixels: the tile bakes the quarter-bin phase while direct
        # uses the exact pen (residual <= 0.125 device px), so edges
        # within the residual of a .5 boundary round to neighbors.
        # Bounded handful of pixels, unlike systematic thinning.
        check thin * 100 < edgePx * 2
        check edgePx > 0
        check lift / float64(edgePx) > 0.02

  test "small cached text keeps gamma smoothing":
    # Small text uses gamma only (no edge steepening anywhere in the
    # cache): edges must move toward ink, never thin.
    if not hasUiFont():
      echo "SKIP: no system font"
    else:
      let col = rgbaf(1.0, 1.0, 1.0, 0.85)
      let bg = rgbaf(0.196, 0.196, 0.196, 1.0)
      let f = uiFont(fwRegular)
      var direct = newCanvas(300, 100)
      direct.clear(bg)
      direct.setFillPaint(solidPaint(col))
      discard direct.fillText(f, 13.0, 150.0, 50.0, "volume 33",
        thaCenter, tvaMiddle)
      var cached = newCanvas(300, 100)
      cached.clear(bg)
      var tc: TextImage
      let lcdWas = lcdSubpixel
      lcdSubpixel = false
      try:
        cached.paintCachedText(tc, "volume 33", 13.0, fwRegular, col,
          150.0, 50.0, thaCenter, tvaMiddle)
      finally:
        lcdSubpixel = lcdWas
      check tc.id != 0
      var thin = 0
      var edgePx = 0
      var lift = 0.0
      var big = 0
      var tot = 0.0
      var n = 0
      for y in 0 ..< 100:
        for x in 0 ..< 300:
          let a = direct.surface.getPixel(x, y)
          let b = cached.surface.getPixel(x, y)
          let sa = clamp((a.r - bg.r) / ((col.r - bg.r) * col.a),
            0.0, 1.0)
          let sb = clamp((b.r - bg.r) / ((col.r - bg.r) * col.a),
            0.0, 1.0)
          tot += abs(sb - sa)
          inc n
          if sa > 0.05 and sa < 0.99:
            inc edgePx
            lift += sb - sa
            if sb < sa - 0.03:
              inc thin
            if abs(sb - sa) > 0.3:
              inc big
      check edgePx > 0
      when defined(nvgHinted):
        # Hinted stems snap to hard edges, so the tile's pattern-resample
        # phase flips individual edge pixels vs direct; both renders stay
        # sharp, so global agreement must hold and flips stay
        # edge-localized (measured: meanAbs 0.0034, bigFrac 0.33).
        check tot / float64(n) < 0.01
        check big * 2 < edgePx
      else:
        check thin * 100 < edgePx
        check lift / float64(edgePx) > 0.02

  test "subpixel bins quantize pen phase":
    # Port of cosmic-text `glyph_cache.rs` bin vectors: device-space
    # pen splits into an integer part plus a quarter bin, truncation
    # toward zero (Rust `as i32` semantics), max error 0.125.
    check subpixelBin(0.0) == (0, sbZero)
    check subpixelBin(0.124) == (0, sbZero)
    check subpixelBin(0.125) == (0, sbOne)
    check subpixelBin(0.375) == (0, sbTwo)
    check subpixelBin(0.625) == (0, sbThree)
    check subpixelBin(0.875) == (1, sbZero)
    check subpixelBin(-0.25) == (-1, sbThree)
    check subpixelBin(-0.5) == (-1, sbTwo)
    check binOffset(sbZero) == 0.0
    check binOffset(sbOne) == 0.25
    check binOffset(sbTwo) == 0.5
    check binOffset(sbThree) == 0.75

  test "fractional pen keys the tile by bin":
    # Same quarter bin reuses the tile; a pen 0.25 device px away
    # re-renders with the new phase baked in. At scale 2, cy 40.0
    # and 40.05 share sbZero (device 80.0/80.1) while 40.1 lands in
    # sbOne (device 80.2).
    if not hasUiFont():
      echo "SKIP: no system font"
    else:
      let col = rgbaf(1.0, 1.0, 1.0, 0.847)
      let bg = rgbaf(0.118, 0.118, 0.118, 1.0)
      var c = newCanvas(600, 200)
      c.setPixelRatio(2.0)
      c.clear(bg)
      c.save()
      c.scale(2.0, 2.0)
      var tc: TextImage
      c.paintCachedText(tc, "Counter", 26.0, fwBold, col, 20.0, 40.0,
        thaLeft, tvaMiddle)
      let firstId = tc.id
      check tc.binX == sbZero
      check tc.binY == sbZero
      c.paintCachedText(tc, "Counter", 26.0, fwBold, col, 20.0, 40.05,
        thaLeft, tvaMiddle)
      check tc.id == firstId
      check tc.binY == sbZero
      c.paintCachedText(tc, "Counter", 26.0, fwBold, col, 20.0, 40.1,
        thaLeft, tvaMiddle)
      check tc.binY == sbOne
      c.restore()

  test "slider press jumps to proportional value":
    clearNvgHandlers()
    let s = newNvgSlider(0.0, 100.0, 50.0)
    let headless = newNvgHeadless(120, 22, s)
    headless.clear(nvgWindowBg())
    headless.frame()
    check s.frame.width == 120.0
    check s.frame.height == 22.0
    # Track spans 9..111 (knob insets); 25% -> x = 9 + 0.25*102.
    check dispatchNvgInput(s, NvgInputEvent(kind: nekPress, x: 34.5,
      y: 11.0))
    check abs(s.getValue() - 25.0) < 1e-6
    check s.dragging
    check nvgCaptureId() == s.id.uint32
    headless.frame()
    check not isDirtyTree(s)

  test "slider drag tracks and clamps, release ends capture":
    clearNvgHandlers()
    var seen: seq[float64] = @[]
    let s = newNvgSlider(0.0, 100.0, 0.0)
    s.onChanged(proc(v: float64) = seen.add(v))
    let headless = newNvgHeadless(120, 22, s)
    headless.clear(nvgWindowBg())
    headless.frame()
    check dispatchNvgInput(s, NvgInputEvent(kind: nekPress, x: 9.0,
      y: 11.0))
    check s.getValue() == 0.0
    check seen.len == 0 # no change -> no event
    # Drag to 75%: capture keeps routing even mid-track.
    check dispatchNvgInput(s, NvgInputEvent(kind: nekDrag, x: 85.5,
      y: 11.0))
    check abs(s.getValue() - 75.0) < 1e-6
    check seen == @[75.0]
    # Drag far outside clamps instead of escaping the range; capture
    # means the event still reaches the slider.
    check dispatchNvgInput(s, NvgInputEvent(kind: nekDrag, x: 500.0,
      y: 11.0))
    check s.getValue() == 100.0
    check dispatchNvgInput(s, NvgInputEvent(kind: nekDrag, x: -100.0,
      y: 11.0))
    check s.getValue() == 0.0
    check dispatchNvgInput(s, NvgInputEvent(kind: nekRelease, x: -100.0,
      y: 11.0))
    check not s.dragging
    check nvgCaptureId() == 0
    check isDirtyTree(s)

  test "slider keyboard moves by steps, home/end jump":
    clearNvgHandlers()
    var seen: seq[float64] = @[]
    let s = newNvgSlider(0.0, 100.0, 50.0)
    s.onChanged(proc(v: float64) = seen.add(v))
    let headless = newNvgHeadless(120, 22, s)
    headless.clear(nvgWindowBg())
    headless.frame()
    # Press to focus, then arrows (AppKit codes: right 124, left 123).
    check dispatchNvgInput(s, NvgInputEvent(kind: nekPress, x: 60.0,
      y: 11.0))
    check dispatchNvgInput(s, NvgInputEvent(kind: nekRelease, x: 60.0,
      y: 11.0))
    let atPress = s.getValue()
    check dispatchNvgInput(s, NvgInputEvent(kind: nekKeyDown,
      keycode: 124))
    check abs(s.getValue() - (atPress + 5.0)) < 1e-6
    check dispatchNvgInput(s, NvgInputEvent(kind: nekKeyDown,
      keycode: 123))
    check abs(s.getValue() - atPress) < 1e-6
    check dispatchNvgInput(s, NvgInputEvent(kind: nekKeyDown,
      keycode: 119)) # end
    check s.getValue() == 100.0
    check dispatchNvgInput(s, NvgInputEvent(kind: nekKeyDown,
      keycode: 115)) # home
    check s.getValue() == 0.0
    check seen.len >= 4

  test "disabled slider ignores input":
    clearNvgHandlers()
    var calls = 0
    let s = newNvgSlider(0.0, 100.0, 30.0)
    s.onChanged(proc(v: float64) = inc calls)
    s.setEnabled(false)
    let headless = newNvgHeadless(120, 22, s)
    headless.clear(nvgWindowBg())
    headless.frame()
    check dispatchNvgInput(s, NvgInputEvent(kind: nekPress, x: 100.0,
      y: 11.0))
    check s.getValue() == 30.0
    check calls == 0
    check not s.dragging
    # Ignored keys return false from dispatch; value must not move.
    check not dispatchNvgInput(s, NvgInputEvent(kind: nekKeyDown,
      keycode: 124))
    check s.getValue() == 30.0

  test "slider paints accent fill and thumb":
    clearNvgHandlers()
    let s = newNvgSlider(0.0, 100.0, 50.0)
    let headless = newNvgHeadless(120, 22, s)
    headless.clear(rgb(255u8, 255u8, 255u8))
    headless.frame()
    let acc = nvgAccent()
    # Filled portion (left of the knob at x=60) reads accent.
    let filled = headless.getPixel(30, 11)
    check abs(filled.r - acc.r) < 0.05 and
      abs(filled.g - acc.g) < 0.05 and abs(filled.b - acc.b) < 0.05
    # Unfilled portion (right of the knob) does not.
    let bare = headless.getPixel(100, 11)
    check not (abs(bare.r - acc.r) < 0.05 and
      abs(bare.g - acc.g) < 0.05 and abs(bare.b - acc.b) < 0.05)
    # Thumb center is accent (solid Bootstrap thumb).
    let knob = headless.getPixel(60, 11)
    check abs(knob.r - acc.r) < 0.08 and abs(knob.g - acc.g) < 0.08 and
      abs(knob.b - acc.b) < 0.08

  test "switch toggles on click and fires handler":
    clearNvgHandlers()
    var seen: seq[bool] = @[]
    let sw = newNvgSwitch(false)
    sw.onToggled(proc(on: bool) = seen.add(on))
    let headless = newNvgHeadless(40, 22, sw)
    headless.clear(nvgWindowBg())
    headless.frame()
    check sw.frame.width == 40.0
    check sw.frame.height == 22.0
    check dispatchNvgInput(sw, NvgInputEvent(kind: nekPress, x: 20.0,
      y: 11.0))
    check sw.pressed
    check dispatchNvgInput(sw, NvgInputEvent(kind: nekRelease, x: 20.0,
      y: 11.0))
    check sw.isOn
    check seen == @[true]
    check dispatchNvgInput(sw, NvgInputEvent(kind: nekPress, x: 20.0,
      y: 11.0))
    check dispatchNvgInput(sw, NvgInputEvent(kind: nekRelease, x: 20.0,
      y: 11.0))
    check not sw.isOn
    check seen == @[true, false]
    headless.frame()
    check not isDirtyTree(sw)

  test "switch spacebar toggles when focused, disabled ignores":
    clearNvgHandlers()
    var calls = 0
    let sw = newNvgSwitch(false)
    sw.onToggled(proc(on: bool) = inc calls)
    let headless = newNvgHeadless(40, 22, sw)
    headless.clear(nvgWindowBg())
    headless.frame()
    check dispatchNvgInput(sw, NvgInputEvent(kind: nekPress, x: 20.0,
      y: 11.0))
    check dispatchNvgInput(sw, NvgInputEvent(kind: nekRelease, x: 20.0,
      y: 11.0))
    check sw.isOn
    # Space (AppKit keycode 49) toggles back off.
    check dispatchNvgInput(sw, NvgInputEvent(kind: nekKeyDown,
      keycode: 49))
    check not sw.isOn
    check calls == 2
    sw.setEnabled(false)
    check dispatchNvgInput(sw, NvgInputEvent(kind: nekPress, x: 20.0,
      y: 11.0))
    check dispatchNvgInput(sw, NvgInputEvent(kind: nekRelease, x: 20.0,
      y: 11.0))
    check not sw.isOn
    check calls == 2
    check not dispatchNvgInput(sw, NvgInputEvent(kind: nekKeyDown,
      keycode: 49))
    check not sw.isOn
    check calls == 2

  test "switch paints accent track when on, plain when off":
    clearNvgHandlers()
    let acc = nvgAccent()
    let off = newNvgSwitch(false)
    var hOff = newNvgHeadless(40, 22, off)
    hOff.clear(rgb(255u8, 255u8, 255u8))
    hOff.frame()
    # Off track center (away from the white knob at left) is control bg.
    let offPx = hOff.getPixel(30, 11)
    check not (abs(offPx.r - acc.r) < 0.05 and
      abs(offPx.g - acc.g) < 0.05 and abs(offPx.b - acc.b) < 0.05)
    let on = newNvgSwitch(true)
    var hOn = newNvgHeadless(40, 22, on)
    hOn.clear(rgb(255u8, 255u8, 255u8))
    hOn.frame()
    # On track (away from the knob, now at right) reads accent.
    let onPx = hOn.getPixel(10, 11)
    check abs(onPx.r - acc.r) < 0.08 and abs(onPx.g - acc.g) < 0.08 and
      abs(onPx.b - acc.b) < 0.08
