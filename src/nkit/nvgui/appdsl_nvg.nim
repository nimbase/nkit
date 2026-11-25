## nvgui backend hooks for the backend-agnostic `initApp` macro.
##
## Same hook contract as `gui/appdsl_cocoa`: `dslCreateWindow` builds
## the window, `dslMountAndRun` mounts the root and runs the loop.
## The macro itself (`gui/appdsl.initApp`) is reused unchanged, so
## state/render blocks work identically across backends.
##
##   import nkit/nvgui/appdsl_nvg
##
##   initApp("Counter") do:
##     state do:
##       var clicks = 0
##     render do:
##       column(button("increment", proc() = inc clicks))

import ../foundation/geometry
import ../application
import ../window
import ./sugar
import ../gui/appdsl
import ./host_macos

export geometry, application, window, sugar, appdsl, host_macos

var dslWindowSize* = size(420.0, 320.0)
  ## Window size used by dslCreateWindow; override before initApp
  ## for custom sizing.

proc dslCreateWindow*(title: string): NvgWindow =
  discard initApplication()
  result = newNvgWindow(title, dslWindowSize.width, dslWindowSize.height)
  result.win.center()

proc dslMountAndRun*(win: NvgWindow, root: NvgNode) =
  win.setRoot(root)
  win.show()
  discard initApplication().run()
  win.destroy()
