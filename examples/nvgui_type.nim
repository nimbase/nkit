## nvgui type demo: headings + body text in a live window.
##
##   clue build examples/nvgui_type.nim --out:/tmp/nvgui_type && /tmp/nvgui_type
##
## Shows display headings (32/26/20), UI text (13) and a caption so text
## sharpness can be judged next to native controls at 1x and 2x.

import nkit
import nkit/nvgui
import nkit/foundation/dispatcher

let app = initApplication()

let h1 = newNvgLabel("Heading one", 32.0, fwBold)
let h2 = newNvgLabel("Heading two", 26.0, fwBold)
let h3 = newNvgLabel("Heading three", 20.0, fwBold)
let body = newNvgLabel("Body copy renders at UI size.", 13.0, fwRegular)
let body2 = newNvgLabel("Second line of body copy for paragraph rhythm.", 13.0, fwRegular)
let cap = newNvgLabel("caption — small muted note", 13.0, fwRegular,
  nvgSecondaryLabel())

let root = nvgColumn(h1, h2, h3, body, body2, cap)
discard root.spacing(10.0)
let padded = nvgPadding(root, 28.0)

let win = newNvgWindow("nvgui type", 460.0, 340.0)
win.setRoot(padded)
win.show()

# Scale diagnostic: proves the backing store matches the display.
# On Retina this must print 920x680 @2.0; 460x340 @1.0 means the
# window is rendering at 1x and upscaling (blocky text).
echo "canvas px: ", win.canvasSize(), " ratio: ", win.pixelRatio
var frames = 0
win.setOnFrame(proc(c: Canvas, dt: float64) =
  inc frames
  if frames == 30:
    echo "live canvas px: ", win.canvasSize(),
      " ratio: ", win.pixelRatio
    if win.snapshot("/tmp/nvgui_type_live.png"):
      echo "live snapshot: /tmp/nvgui_type_live.png"
    else:
      echo "live snapshot FAILED")

discard app.run()
win.destroy()
