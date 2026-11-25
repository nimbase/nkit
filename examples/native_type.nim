## Native type demo: same headings + body text as nvgui_type.nim but
## with native macOS labels (NSTextField via the macro DSL).
##
##   clue build examples/native_type.nim --out:/tmp/native_type && /tmp/native_type
##
## Side-by-side reference for judging nvgui text sharpness. Headings
## are weight-matched with nvgui_type.nim (all bold): nvgui has only
## regular/bold faces, so compare like with like.

import ../src/nkit/gui/appdsl_cocoa

dslWindowSize = size(460.0, 340.0)

initApp("native type") do:
  state do:
    discard

  render do:
    padding(
      column(
        text("Heading one", 32.0, fwBold),
        text("Heading two", 26.0, fwBold),
        text("Heading three", 20.0, fwBold),
        text("Body copy renders at UI size.", 13.0, fwRegular),
        text("Second line of body copy for paragraph rhythm.", 13.0, fwRegular),
        p("caption — small muted note")
      ).spacing(10),
      all(28.0)
    )
