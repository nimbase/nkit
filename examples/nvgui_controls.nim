## nvgui controls demo: slider with live readout + switch toggling a
## control's enabled state. Bootstrap-styled interaction, no native views.
##
##   clue build examples/nvgui_controls.nim --out:/tmp/nvgui_controls && /tmp/nvgui_controls

import nkit/application
import nkit/nvgui

let app = initApplication()

let titleLabel = h1("Controls")
let readout = p("volume 50")
let vol = slider(50.0, 0.0, 100.0)
onChanged(vol, proc(v: float64) =
  setText(readout, "volume " & $int(v)))

let toggleLabel = p("muted")
let mute = `switch`(false)
onToggled(mute, proc(on: bool) =
  setText(toggleLabel, if on: "muted" else: "audible")
  NvgSlider(vol).setEnabled(not on))

let volRow = row(vol.expanded(), readout)

let switchRow = row(mute, toggleLabel).spacing(8.0)

let root = column(titleLabel, volRow, switchRow).spacing(16.0)
discard root.crossAlign(caStretch)

let padded = padding(root, 24.0)

let win = newNvgWindow("Controls", 420.0, 260.0)
win.setRoot(padded)
win.show()

discard app.run()
win.destroy()
