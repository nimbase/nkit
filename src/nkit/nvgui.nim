## Opt-in nvg-based GUI backend (additional to native `gui/*`).
##
## Headless scene graph + immediate helpers over a CPU canvas, plus the
## macOS window host (`host_macos`: pixel view, frame loop, input).

import ./nvgui/color
import ./nvgui/scene
import ./nvgui/render
import ./nvgui/immediate
import ./nvgui/host_cpu
import ./nvgui/input

export color
export scene
export render
export immediate
export host_cpu
export input

when defined(macosx):
  import ./nvgui/host_macos
  export host_macos
