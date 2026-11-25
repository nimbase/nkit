import unittest

when defined(macosx):
  import std/os
  import nvg
  import nkit/nvgui
  import nkit/application
  import nkit/window
  import nkit/foundation/dispatcher
  import nkit/platform/macos/dispatcher_macos

  suite "nvgui macos host":
    test "window renders scene, snapshot has view dimensions":
      let app = initApplication()
      let box = nvgLeaf(200, 120)
      discard box.setFill(rgb(255u8, 0u8, 255u8))
      let root = nvgPadding(box, 10.0)
      let win = newNvgWindow("nvgui host test", 240.0, 160.0)
      win.setRoot(root)
      win.win.center()
      win.show()
      let shot = getTempDir() / "nvgui_host_test.png"
      var snapOk = false
      dispatchAfterMain(600) do ():
        snapOk = win.snapshot(shot)
      discard runMainThreadLoopFor(5000)
      check snapOk
      check fileExists(shot)
      check getFileSize(shot) > 0
      # Canvas pixels are the exact reference (compositor output is
      # color-managed; see plans/nvgui.md). Sample the box center in
      # device pixels so Retina (2x) and 1x both pass.
      let (cw, ch) = win.canvasSize()
      check cw > 0 and ch > 0
      let sx = float64(cw) / win.pointW
      let sy = float64(ch) / win.pointH
      let c = win.canvas.surface.getPixel(int(110.0 * sx), int(70.0 * sy))
      check c.r > 0.9 and c.b > 0.9 and c.g < 0.1
      # Padding area inside the view shows the clear color.
      let bg = win.canvas.surface.getPixel(int(5.0 * sx), int(5.0 * sy))
      let wantBg = nvgWindowBg()
      check abs(bg.r - wantBg.r) < 0.02 and
        abs(bg.g - wantBg.g) < 0.02 and abs(bg.b - wantBg.b) < 0.02
      win.destroy()

    test "programmatic resize repaints synchronously at the new size":
      # Exercises the resize path (setFrame: -> trampoline -> sync
      # paintFrame): after the resize the canvas matches the content
      # view and still shows scene content, without waiting for ticks.
      let app = initApplication()
      let box = nvgLeaf(200, 120)
      discard box.setFill(rgb(0u8, 255u8, 0u8))
      let win = newNvgWindow("nvgui resize test", 240.0, 160.0)
      win.setRoot(box)
      win.show()
      discard runMainThreadLoopFor(1500)
      let (w0, h0) = win.canvasSize()
      check w0 == 240
      check h0 < 160 and h0 > 100 # content excludes the title bar
      win.win.setSize(size(300.0, 220.0), false)
      discard runMainThreadLoopFor(1500)
      let (w1, h1) = win.canvasSize()
      check w1 == 300
      check h1 > h0
      # Box is fixed 200x120 at the origin: still green after resize.
      let sx1 = float64(w1) / win.pointW
      let sy1 = float64(h1) / win.pointH
      let g = win.canvas.surface.getPixel(int(100.0 * sx1),
        int(60.0 * sy1))
      check g.g > 0.9 and g.r < 0.1 and g.b < 0.1
      win.destroy()
