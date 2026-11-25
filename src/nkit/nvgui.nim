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
import ./nvgui/theme
import ./nvgui/text
import ./nvgui/widgets
import ./nvgui/sugar

export color
export scene
export render
export immediate
export host_cpu
export input
export theme
export text
export widgets
export sugar

when defined(macosx):
  import ./nvgui/host_macos
  import ./nvgui/appdsl_nvg
  export host_macos
  export appdsl_nvg
