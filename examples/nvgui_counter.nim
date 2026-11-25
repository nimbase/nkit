## nvgui counter (Phase 3): same behavior as the native counter apps,
## all widgets drawn by nvg. Retained scene + theme tokens + input
## routing; no native controls.
##
##   clue build examples/nvgui_counter.nim --out:/tmp/nvgui_counter && /tmp/nvgui_counter

import nkit
import nkit/nvgui

let app = initApplication()

var clicks = 0

let titleLabel = newNvgLabel("Counter", 24.0, fwBold)
let countLabel = newNvgLabel("0", 48.0, fwLight, align = laCenter)
let statusLabel = newNvgLabel("press increment to start", 13.0,
  fwRegular, nvgSecondaryLabel(), laCenter)

let incBtn = newNvgButton("increment")
let resetBtn = newNvgButton("reset")

proc renderCount() =
  countLabel.setText($clicks)

incBtn.onTap(proc() =
  inc clicks
  renderCount()
  statusLabel.setText("clicked " & $clicks & "x"))

resetBtn.onTap(proc() =
  clicks = 0
  renderCount()
  statusLabel.setText("counter cleared"))

let buttonRow = nvgRow(incBtn, resetBtn)
discard buttonRow.spacing(12.0)

let root = nvgColumn(titleLabel, nvgExpanded(countLabel),
  buttonRow, statusLabel)
discard root.spacing(16.0)
discard root.crossAlign(caStretch)

let padded = nvgPadding(root, 24.0)

let win = newNvgWindow("Counter", 420.0, 320.0)
win.setRoot(padded)
win.show()

discard app.run()
win.destroy()
