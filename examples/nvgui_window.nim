## nvgui window demo (Phase 2): retained boxes + immediate overlay in a
## real macOS window. Click a box to toggle it; the white ring follows
## the pointer via the immediate `onFrame` hook.
##
##   clue build examples/nvgui_window.nim --out:/tmp/nvgui_window && /tmp/nvgui_window

import nkit
import nkit/nvgui
import nkit/foundation/dispatcher

let app = initApplication()

var clicks = 0
var mousePos = (x: -1000.0, y: -1000.0)

let red = nvgLeaf(170, 120)
discard red.setFill(rgbf(0.85, 0.25, 0.25))
discard red.setCornerRadius(12.0)

let green = nvgLeaf(170, 120)
discard green.setFill(rgbf(0.2, 0.6, 0.35))
discard green.setCornerRadius(12.0)

let row = nvgRow(red, green)
discard row.spacing(20.0)
let root = nvgColumn(row)
let padded = nvgPadding(root, 24.0)

red.onPress(proc(n: NvgNode, ev: NvgInputEvent) =
  if ev.kind == nekPress:
    inc clicks
    echo "red pressed, total=", clicks)

green.onPress(proc(n: NvgNode, ev: NvgInputEvent) =
  if ev.kind == nekPress:
    inc clicks
    echo "green pressed, total=", clicks)

let win = newNvgWindow("nvgui counter", 420.0, 260.0)
win.setRoot(padded)
win.setOnRawInput(proc(ev: NvgInputEvent) =
  if ev.kind in {nekMove, nekDrag}:
    mousePos = (x: ev.x, y: ev.y))
win.setOnFrame(proc(c: Canvas, dt: float64) =
  # Immediate overlay on top of the retained scene.
  c.setStrokePaint(solidPaint(rgbf(1.0, 1.0, 1.0)))
  c.setStrokeWidth(2.0)
  c.beginPath()
  c.circle(mousePos.x, mousePos.y, 14.0)
  c.stroke())
win.show()

discard app.run()
win.destroy()
