## nvgui gallery (headless Phase 1).
##
## Proves retained + immediate in one scene without a window:
## a column of painted boxes laid out by the solver, plus an
## immediate-mode circle overlay drawn from a node's `onDraw`.
## Writes `examples/out/nvgui_gallery.png`.

import std/os
import nvg
import nkit/nvgui

proc main(outPath: string) =
  let title = nvgLeaf(360, 44)
  discard title.setFill(rgbf(0.12, 0.18, 0.32))
  discard title.setCornerRadius(10.0)

  let red = nvgLeaf(170, 90)
  discard red.setFill(rgbf(0.85, 0.25, 0.25))
  discard red.setCornerRadius(12.0)
  discard red.onDraw(proc(c: Canvas, r: Rectangle) =
    c.fillCircle(r.x + r.width * 0.5, r.y + r.height * 0.5, 22.0,
      rgbf(1.0, 1.0, 1.0)))

  let green = nvgLeaf(170, 90)
  discard green.setFill(rgbf(0.2, 0.6, 0.35))
  discard green.setCornerRadius(12.0)

  let row = nvgRow(red, green)
  discard row.spacing(20.0)

  let root = nvgColumn(title, row)
  discard root.spacing(16.0)

  let padded = nvgPadding(root, 20.0)

  let scene = newNvgHeadless(400, 220, padded)
  scene.clear(rgbf(0.94, 0.94, 0.96))
  scene.frame()
  createDir(outPath.parentDir())
  scene.savePng(outPath)
  echo "wrote " & outPath

when isMainModule:
  let outPath =
    if paramCount() > 0: paramStr(1)
    else: "examples/out/nvgui_gallery.png"
  main(outPath)
