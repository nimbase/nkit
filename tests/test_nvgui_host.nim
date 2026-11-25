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
