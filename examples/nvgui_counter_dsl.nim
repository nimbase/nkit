## nvgui counter, DSL tier: mirrors the native macro-DSL app.
## State lives in one block, UI in another; the backend hooks mount
## the tree on an NvgWindow instead of a native one.
##
##   clue build examples/nvgui_counter_dsl.nim --out:/tmp/nvgui_counter_dsl

import nkit/nvgui/appdsl_nvg

initApp("Counter") do:
  state do:
    var clicks = 0
    var countLabel = text("0", 48.0, fwLight)
    var statusText = p("press increment to start")

  render do:
    padding(
      column(
        h1("Counter"),
        expanded(centered(countLabel)),
        row(
          button("increment", proc() =
            inc clicks
            setText(countLabel, $clicks)
            setText(statusText, "clicked " & $clicks & "x")),
          button("reset", proc() =
            clicks = 0
            setText(countLabel, "0")
            setText(statusText, "counter cleared"))
        ).spacing(12),
        centered(statusText)
      ).spacing(16),
      24.0
    )
