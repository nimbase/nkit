## nvgui counter, sugar tier: mirrors the native `counter_flutter.nim`
## compositional style. Same behavior, nvg-drawn widgets.
##
##   clue build examples/nvgui_counter_sugar.nim --out:/tmp/nvgui_counter_sugar

import nkit/application
import nkit/nvgui

let app = initApplication()

let win = newNvgWindow("Counter", 420.0, 320.0)

var clicks = 0
var countLabel = text("0", 48.0, fwLight)
var statusText = p("press increment to start")

layout:
  padding(
    column(
      h1("Counter"),
      expanded(centered(countLabel)),
      row(
        button("increment", proc() =
          inc clicks
          setText(countLabel, $clicks)),
        button("reset", proc() =
          clicks = 0
          setText(countLabel, "0"))
      ).spacing(12),
      centered(statusText)
    ).spacing(16),
    24.0
  )

win.show()

discard app.run()
win.destroy()
