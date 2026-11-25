## nvgui retained widgets, phase 3: read-only set.
##
## `NvgLabel`, `NvgButton`, `NvgSeparator`, `NvgProgress` paint with live
## theme tokens and lay out through the shared solver. Text needs a
## system font (`nvgui/text`); without one labels measure a line height
## and draw nothing. Editable inputs stay native for now (Phase 5).

import nvg/canvas as nvgcanvas
from ../gui/label import FontWeight, LabelAlignment
import ./scene
import ./input
import ./theme
import ./text

export scene
export input
export theme
export text

proc mixToward(c: NvgColor, target: NvgColor, t: float64): NvgColor =
  let k = clamp(t, 0.0, 1.0)
  NvgColor(r: c.r + (target.r - c.r) * k, g: c.g + (target.g - c.g) * k,
    b: c.b + (target.b - c.b) * k, a: c.a + (target.a - c.a) * k)

# --- Label ---

type
  NvgLabel* = ref object of NvgNode
    text*: string
    fontSize*: float64
    weight*: FontWeight
    color*: NvgColor
    align*: LabelAlignment

proc paintLabel(n: NvgLabel, c: Canvas, r: Rectangle) =
  drawText(c, n.text, r.x, r.y, r.width, r.height, n.fontSize,
    n.weight, n.color, n.align)

proc newNvgLabel*(text: string, size = 13.0, weight = fwRegular,
    color = nvgLabel(), align = laLeft): NvgLabel =
  result = NvgLabel(text: text, fontSize: size, weight: weight,
    color: color, align: align)
  discard initNvgNode(result, likLeaf)
  let self = result
  # NB: no `discard` on void handlers: `discard f(proc..)` with an
  # if/case-bodied literal fails overload resolution on Nim 2.4;
  # bare statements propagate the void expectation correctly.
  self.onDraw(proc(c: Canvas, r: Rectangle) =
    paintLabel(self, c, r))

method measureSelf*(n: NvgLabel, maxWidth: float64,
    maxHeight: float64): Size =
  let s = textSize(n.text, n.fontSize, n.weight)
  if s.width <= 0.0 or s.height <= 0.0:
    return size(0.0, 0.0)
  s

proc setText*(n: NvgLabel, s: string) =
  n.text = s
  n.dirty = true

proc getText*(n: NvgLabel): string = n.text

proc setFontSize*(n: NvgLabel, size: float64) =
  n.fontSize = max(1.0, size)
  n.dirty = true

proc setWeight*(n: NvgLabel, w: FontWeight) =
  n.weight = w
  n.dirty = true

proc setColor*(n: NvgLabel, c: NvgColor) =
  n.color = c
  n.dirty = true

proc setColor*(n: NvgLabel, c: KitColor) =
  n.setColor(c.toNvg())

proc setAlign*(n: NvgLabel, a: LabelAlignment) =
  n.align = a
  n.dirty = true

# --- Button ---

type
  NvgButton* = ref object of NvgNode
    title*: string
    fontSize*: float64
    enabled*: bool
    hovered*: bool
    pressed*: bool
    tapHandler*: proc() {.closure.}

const
  nvgButtonMinWidth = 64.0
  nvgButtonMinHeight = 26.0
  nvgButtonRadius = 6.0

proc paintButton(b: NvgButton, c: Canvas, r: Rectangle) =
  let white = NvgColor(r: 1, g: 1, b: 1, a: 1)
  var fill = nvgControlBg()
  var border = theme.nvgSeparatorColor()
  var textColor = nvgControlText()
  if not b.enabled:
    fill = fill.withAlpha(0.4)
    border = border.withAlpha(0.4)
    textColor = textColor.withAlpha(0.4)
  elif b.pressed:
    fill = nvgAccent()
    border = nvgAccent()
    textColor = white
  elif b.hovered:
    fill = mixToward(fill, white, 0.35)
  c.setFillPaint(nvgcanvas.solidPaint(fill))
  c.beginPath()
  c.roundedRect(r.x + 0.5, r.y + 0.5, max(r.width - 1.0, 1.0),
    max(r.height - 1.0, 1.0), nvgButtonRadius)
  c.fill()
  c.setStrokePaint(nvgcanvas.solidPaint(border))
  c.setStrokeWidth(1.0)
  c.beginPath()
  c.roundedRect(r.x + 0.5, r.y + 0.5, max(r.width - 1.0, 1.0),
    max(r.height - 1.0, 1.0), nvgButtonRadius)
  c.stroke()
  let f = uiFont(fwRegular)
  if b.title.len > 0 and not f.isNil:
    c.setFillPaint(nvgcanvas.solidPaint(textColor))
    discard c.fillText(f, b.fontSize, r.x + r.width * 0.5,
      r.y + r.height * 0.5, b.title, thaCenter, tvaMiddle)

proc newNvgButton*(title: string, fontSize = 13.0): NvgButton =
  result = NvgButton(title: title, fontSize: fontSize, enabled: true)
  discard initNvgNode(result, likLeaf)
  let self = result
  self.onDraw(proc(c: Canvas, r: Rectangle) =
    paintButton(self, c, r))
  onHover(self, proc(n: NvgNode, entered: bool) =
    if self.enabled:
      self.hovered = entered
      self.dirty = true)
  onPress(self, proc(n: NvgNode, ev: NvgInputEvent) =
    if not self.enabled:
      return
    case ev.kind
    of nekPress:
      self.pressed = true
      self.dirty = true
    of nekRelease:
      let was = self.pressed
      self.pressed = false
      self.dirty = true
      if was and not self.tapHandler.isNil:
        self.tapHandler()
    of nekDrag:
      let inside = self.containsAbs(ev.x, ev.y)
      if inside != self.pressed:
        self.pressed = inside
        self.dirty = true
    else:
      discard)

method measureSelf*(n: NvgButton, maxWidth: float64,
    maxHeight: float64): Size =
  let s = textSize(n.title, n.fontSize, fwRegular)
  size(max(s.width + 20.0, nvgButtonMinWidth),
    max(s.height + 10.0, nvgButtonMinHeight))

proc onTap*(b: NvgButton, h: proc()) =
  b.tapHandler = h

proc setTitle*(b: NvgButton, s: string) =
  b.title = s
  b.dirty = true

proc setEnabled*(b: NvgButton, e: bool) =
  b.enabled = e
  if not e:
    b.hovered = false
    b.pressed = false
  b.dirty = true

# --- Separator ---

proc nvgSeparator*(horizontal = true): NvgNode =
  ## 1pt line; stretches across the parent when the parent uses
  ## `crossAlign(caStretch)` (otherwise it hugs zero width/height).
  result =
    if horizontal:
      nvgLeaf(0.0, 1.0)
    else:
      nvgLeaf(1.0, 0.0)
  discard result.setFill(theme.nvgSeparatorColor())

# --- Progress (determinate) ---

type
  NvgProgress* = ref object of NvgNode
    fraction*: float64

proc paintProgress(p: NvgProgress, c: Canvas, r: Rectangle) =
  let radius = min(r.height * 0.5, 4.0)
  c.setFillPaint(nvgcanvas.solidPaint(nvgControlBg()))
  c.beginPath()
  c.roundedRect(r.x, r.y, r.width, r.height, radius)
  c.fill()
  let w = r.width * clamp(p.fraction, 0.0, 1.0)
  if w > 0.5:
    c.setFillPaint(nvgcanvas.solidPaint(nvgAccent()))
    c.beginPath()
    c.roundedRect(r.x, r.y, w, r.height, radius)
    c.fill()

proc newNvgProgress*(fraction = 0.0): NvgProgress =
  result = NvgProgress(fraction: clamp(fraction, 0.0, 1.0))
  discard initNvgNode(result, likLeaf)
  let self = result
  self.onDraw(proc(c: Canvas, r: Rectangle) =
    paintProgress(self, c, r))

method measureSelf*(n: NvgProgress, maxWidth: float64,
    maxHeight: float64): Size =
  size(120.0, 6.0)

proc setFraction*(p: NvgProgress, f: float64) =
  p.fraction = clamp(f, 0.0, 1.0)
  p.dirty = true
