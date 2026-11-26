## Flutter-style sugar for nvgui: constructor-first procs returning
## `NvgNode`, ready to drop into `row`/`column` trees.
##
## Mirrors `gui/sugar` naming for the ported subset (text, buttons,
## sliders, switches, progress, separators, layout combinators).
## Widgets without an nvg counterpart yet (inputs, selects, cards,
## tabs, webviews) are intentionally absent — see `widgets.nim` and
## Phase 5.
## Import ONE sugar: `gui/sugar` and `nvgui/sugar` export colliding
## names by design.

import ./scene
import ./widgets
import ./theme
import ./input

export scene
export widgets
export theme
export input

# --- Text ---

proc text*(value: string): NvgNode =
  newNvgLabel(value)

proc text*(value: string, size: float64): NvgNode =
  newNvgLabel(value, size)

proc text*(value: string, size: float64, weight: FontWeight): NvgNode =
  newNvgLabel(value, size, weight)

proc text*(value: string, size: float64, weight: FontWeight,
    color: KitColor): NvgNode =
  newNvgLabel(value, size, weight, color.toNvg())

proc h1*(value: string, color = nvgLabel()): NvgNode =
  ## Heading 1: 26pt bold.
  newNvgLabel(value, 26.0, fwBold, color)

proc h2*(value: string, color = nvgLabel()): NvgNode =
  ## Heading 2: 20pt semibold.
  newNvgLabel(value, 20.0, fwSemibold, color)

proc p*(value: string, color = nvgSecondaryLabel()): NvgNode =
  ## Body text in secondary label color.
  newNvgLabel(value, 13.0, fwRegular, color)

# --- Buttons ---

proc button*(title: string): NvgNode =
  newNvgButton(title)

proc button*(title: string, isEnabled: bool): NvgNode =
  let b = newNvgButton(title)
  b.setEnabled(isEnabled)
  b

proc button*(title: string, tapped: proc()): NvgNode =
  ## Push button with a tap handler wired at construction time.
  let b = newNvgButton(title)
  b.onTap(tapped)
  b

proc onTap*(n: NvgNode, handler: proc()) =
  ## Wires a tap handler on a Button node.
  doAssert n of NvgButton, "onTap target is not a button"
  NvgButton(n).onTap(handler)

# --- Slider / switch (interactive controls) ---

proc slider*(value = 50.0, low = 0.0, high = 100.0): NvgNode =
  ## Bootstrap-styled horizontal slider.
  newNvgSlider(low, high, value)

proc `switch`*(isOn = false): NvgNode =
  ## Bootstrap-styled toggle switch.
  newNvgSwitch(isOn)

proc onChanged*(n: NvgNode, handler: proc(v: float64)) =
  ## Wires a value handler on a Slider node (fires on every change,
  ## user-driven or programmatic).
  doAssert n of NvgSlider, "onChanged target is not a slider"
  NvgSlider(n).onChanged(handler)

proc onToggled*(n: NvgNode, handler: proc(on: bool)) =
  ## Wires a toggle handler on a Switch node.
  doAssert n of NvgSwitch, "onToggled target is not a switch"
  NvgSwitch(n).onToggled(handler)

# --- Progress / separator ---

proc bar*(value = 0.0): NvgNode =
  ## Determinate progress bar, fraction 0..1.
  newNvgProgress(value)

proc divider*(): NvgNode =
  ## Thin separator line; stretches when the parent uses
  ## `crossAlign(caStretch)`.
  nvgSeparator()

# --- Layout combinators (sugar names over scene constructors) ---

proc row*(children: varargs[NvgNode]): NvgNode =
  nvgRow(children)

proc column*(children: varargs[NvgNode]): NvgNode =
  nvgColumn(children)

proc expanded*(child: NvgNode, flex = 1.0): NvgNode =
  nvgExpanded(child, flex)

proc spacer*(): NvgNode =
  nvgExpanded(nil, 1.0)

proc sizedBox*(width = 0.0, height = 0.0,
    child: NvgNode = nil): NvgNode =
  nvgSizedBox(width, height, child)

proc aligned*(child: NvgNode, alignment: Alignment): NvgNode =
  let (x, y) = alignmentVector(alignment)
  result = nvgBox(likAlign)
  result.alignmentX = x
  result.alignmentY = y
  if not child.isNil:
    result.children.add(child)

proc aligned*(child: NvgNode, x: float64, y: float64): NvgNode =
  result = nvgBox(likAlign)
  result.alignmentX = x
  result.alignmentY = y
  if not child.isNil:
    result.children.add(child)

proc centered*(child: NvgNode): NvgNode =
  nvgCentered(child)

proc padding*(child: NvgNode, all: float64): NvgNode =
  nvgPadding(child, all)

proc padding*(child: NvgNode, h: float64, v: float64): NvgNode =
  result = nvgBox(likPadding)
  result.insets = insetsHV(h, v)
  if not child.isNil:
    result.children.add(child)

proc padding*(child: NvgNode, left: float64, top: float64,
    right: float64, bottom: float64): NvgNode =
  result = nvgBox(likPadding)
  result.insets = insetsLTRB(left, top, right, bottom)
  if not child.isNil:
    result.children.add(child)

proc margin*(child: NvgNode, all: float64): NvgNode =
  result = nvgBox(likMargin)
  result.insets = insetsAll(all)
  if not child.isNil:
    result.children.add(child)

# --- Text routed by runtime node kind ---

proc setText*(n: NvgNode, value: string) =
  ## Sets the visible text on Label or Button nodes.
  if n of NvgLabel:
    NvgLabel(n).setText(value)
  elif n of NvgButton:
    NvgButton(n).setTitle(value)

proc getText*(n: NvgNode): string =
  ## Returns the visible text from Label or Button nodes.
  if n of NvgLabel:
    NvgLabel(n).getText()
  elif n of NvgButton:
    NvgButton(n).title
  else:
    ""

when defined(macosx):
  import ./host_macos

  export host_macos

  proc mountLayout*(win: NvgWindow, root: NvgNode) =
    ## Makes the node tree the window's scene (loop starts on `show`).
    win.setRoot(root)

  template layout*(body: untyped) =
    ## Mounts the produced tree on the most recently created window:
    ##   layout do:
    ##     padding(column(row(text("hi"))), 16.0)
    mountLayout(mostRecentNvgWindow(), body)

  template layout*(win: NvgWindow, body: untyped) =
    ## Explicit-window variant for multi-window apps.
    mountLayout(win, body)
