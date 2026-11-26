## nvgui retained widgets: read-only set plus interactive controls.
##
## `NvgLabel`, `NvgButton`, `NvgSeparator`, `NvgProgress` paint with live
## theme tokens and lay out through the shared solver. `NvgSlider` and
## `NvgSwitch` add Bootstrap 5-styled drag/toggle interaction on the same
## stack (no ObjC). Text needs a system font (`nvgui/text`); without one
## labels measure a line height and draw nothing. Editable inputs stay
## native for now (Phase 5).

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
    cache*: TextImage
      ## Rasterized ink (see text.paintCachedText); keyed by content,
      ## style and backing scale, so resizes blit instead of re-shaping.

proc paintLabel(n: NvgLabel, c: Canvas, r: Rectangle) =
  if n.text.len == 0:
    return
  let ha =
    case n.align
    of laLeft: thaLeft
    of laCenter: thaCenter
    of laRight: thaRight
  let cx =
    case n.align
    of laLeft: r.x
    of laCenter: r.x + r.width * 0.5
    of laRight: r.x + r.width
  c.paintCachedText(n.cache, n.text, n.fontSize, n.weight, n.color,
    cx, r.y + r.height * 0.5, ha, tvaMiddle)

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
    titleCache*: TextImage
      ## Rasterized title ink (see paintLabel cache).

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
  if b.title.len > 0:
    c.paintCachedText(b.titleCache, b.title, b.fontSize, fwRegular,
      textColor, r.x + r.width * 0.5, r.y + r.height * 0.5, thaCenter,
      tvaMiddle)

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

# --- Slider (Bootstrap 5 `form-range` look) ---
#
# Visual language follows Bootstrap 5: pill track, round thumb, blue
# primary fill. Palette mapping (Bootstrap hex -> live token, so
# dark mode stays correct): primary #0d6efd -> `nvgAccent()`, track
# #dee2e6 -> `nvgControlBg()`, thumb #0d6efd active glow
# rgba(13,110,253,.25) -> accent at 0.25 alpha, disabled #adb5bd ->
# grays at 0.5 alpha. Thumb is solid accent like Bootstrap (not the
# native gray knob), knob radius insets keep the thumb inside the frame.

type
  NvgSlider* = ref object of NvgNode
    low*: float64
    high*: float64
    value*: float64
    enabled*: bool
    hovered*: bool
    dragging*: bool
    changedHandler*: proc(v: float64) {.closure.}

const
  nvgSliderWidth = 120.0
  nvgSliderHeight = 22.0
  nvgSliderTrackH = 6.0
  nvgSliderKnobR = 9.0

proc sliderFraction(s: NvgSlider): float64 =
  if s.high <= s.low:
    return 0.0
  clamp((s.value - s.low) / (s.high - s.low), 0.0, 1.0)

proc sliderTrack(s: NvgSlider, r: Rectangle): tuple[x0, x1, cy: float64] =
  ## Track span accounting for knob insets; knob center travels x0..x1.
  let cy = r.y + r.height * 0.5
  (r.x + nvgSliderKnobR, r.x + r.width - nvgSliderKnobR, cy)

proc sliderKnobX(s: NvgSlider, r: Rectangle): float64 =
  let (x0, x1, _) = s.sliderTrack(r)
  x0 + s.sliderFraction() * (x1 - x0)

proc paintSlider(s: NvgSlider, c: Canvas, r: Rectangle) =
  let acc = nvgAccent()
  var trackBg = nvgControlBg()
  var fill = acc
  var thumb = acc
  var ring = false
  if not s.enabled:
    let g = trackBg.withAlpha(0.5)
    trackBg = g
    fill = fill.withAlpha(0.5)
    thumb = nvgSecondaryLabel().withAlpha(0.6)
  elif s.dragging:
    ring = true
  elif s.hovered:
    ring = true
  let (x0, x1, cy) = s.sliderTrack(r)
  let ty = cy - nvgSliderTrackH * 0.5
  # Unfilled track.
  c.setFillPaint(nvgcanvas.solidPaint(trackBg))
  c.beginPath()
  c.roundedRect(x0, ty, max(x1 - x0, 1.0), nvgSliderTrackH,
    nvgSliderTrackH * 0.5)
  c.fill()
  # Filled (accent) portion up to the knob center.
  let kx = s.sliderKnobX(r)
  if kx - x0 > 0.5:
    c.setFillPaint(nvgcanvas.solidPaint(fill))
    c.beginPath()
    c.roundedRect(x0, ty, kx - x0, nvgSliderTrackH,
      nvgSliderTrackH * 0.5)
    c.fill()
  # Thumb: solid accent circle with a hairline darker edge.
  if ring:
    c.setStrokePaint(nvgcanvas.solidPaint(acc.withAlpha(0.25)))
    c.setStrokeWidth(4.0)
    c.beginPath()
    c.circle(kx, cy, nvgSliderKnobR + 1.0)
    c.stroke()
  c.setFillPaint(nvgcanvas.solidPaint(thumb))
  c.beginPath()
  c.circle(kx, cy, nvgSliderKnobR)
  c.fill()

proc fireSliderChanged(s: NvgSlider) =
  if not s.changedHandler.isNil:
    s.changedHandler(s.value)

proc setSliderValue(s: NvgSlider, v: float64, fire: bool) =
  let nv =
    if s.high <= s.low: s.low
    else: clamp(v, s.low, s.high)
  if abs(nv - s.value) > 1e-9:
    s.value = nv
    s.dirty = true
    if fire:
      s.fireSliderChanged()

proc sliderFromX(s: NvgSlider, r: Rectangle, x: float64) =
  let (x0, x1, _) = s.sliderTrack(r)
  let f =
    if x1 <= x0: 0.0
    else: clamp((x - x0) / (x1 - x0), 0.0, 1.0)
  s.setSliderValue(s.low + f * (s.high - s.low), true)

proc newNvgSlider*(low = 0.0, high = 100.0,
    value = 50.0): NvgSlider =
  result = NvgSlider(low: low, high: high, enabled: true)
  result.value =
    if high <= low: low else: clamp(value, low, high)
  discard initNvgNode(result, likLeaf)
  let self = result
  self.onDraw(proc(c: Canvas, r: Rectangle) =
    paintSlider(self, c, r))
  onHover(self, proc(n: NvgNode, entered: bool) =
    if self.enabled:
      self.hovered = entered
      self.dirty = true)
  onPress(self, proc(n: NvgNode, ev: NvgInputEvent) =
    if not self.enabled:
      return
    case ev.kind
    of nekPress:
      self.dragging = true
      self.captureNvgInput()
      # Frame math needs absolute coords: hit-testing already passed,
      # so absX/absY are fresh from the last painted frame.
      let r = Rectangle(x: self.absX, y: self.absY,
        width: self.frame.width, height: self.frame.height)
      self.sliderFromX(r, ev.x)
      self.dirty = true
    of nekDrag:
      if self.dragging:
        let r = Rectangle(x: self.absX, y: self.absY,
          width: self.frame.width, height: self.frame.height)
        self.sliderFromX(r, ev.x)
    of nekRelease:
      self.dragging = false
      self.dirty = true
      releaseNvgCapture()
    else:
      discard)
  # Keyboard: AppKit keycodes forwarded raw by the host (left 123,
  # right 124, down 125, up 126, home 115, end 119).
  onKey(self, proc(n: NvgNode, ev: NvgInputEvent): bool =
    if not self.enabled or ev.kind != nekKeyDown:
      return false
    let step = (self.high - self.low) / 20.0
    case ev.keycode
    of 123, 125: # left / down
      self.setSliderValue(self.value - step, true)
      true
    of 124, 126: # right / up
      self.setSliderValue(self.value + step, true)
      true
    of 115: # home
      self.setSliderValue(self.low, true)
      true
    of 119: # end
      self.setSliderValue(self.high, true)
      true
    else:
      false)

method measureSelf*(n: NvgSlider, maxWidth: float64,
    maxHeight: float64): Size =
  size(nvgSliderWidth, nvgSliderHeight)

proc onChanged*(s: NvgSlider, h: proc(v: float64)) =
  s.changedHandler = h

proc setValue*(s: NvgSlider, v: float64) =
  s.setSliderValue(v, true)

proc getValue*(s: NvgSlider): float64 = s.value

proc setRange*(s: NvgSlider, low, high: float64) =
  s.low = low
  s.high = high
  s.setSliderValue(s.value, true)

proc setEnabled*(s: NvgSlider, e: bool) =
  s.enabled = e
  if not e:
    s.hovered = false
    s.dragging = false
    releaseNvgCapture()
  s.dirty = true

# --- Switch (Bootstrap 5 `form-switch` look) ---
#
# Same palette mapping as the slider: on-track #0d6efd ->
# `nvgAccent()`, off-track -> `nvgControlBg()` with a separator border,
# white sliding knob, accent focus ring at 0.25 alpha, disabled at 0.5.

type
  NvgSwitch* = ref object of NvgNode
    isOn*: bool
    enabled*: bool
    hovered*: bool
    pressed*: bool
    toggleHandler*: proc(on: bool) {.closure.}

const
  nvgSwitchWidth = 40.0
  nvgSwitchHeight = 22.0
  nvgSwitchKnobD = 16.0
  nvgSwitchInset = 3.0

proc paintSwitch(s: NvgSwitch, c: Canvas, r: Rectangle) =
  let acc = nvgAccent()
  let radius = r.height * 0.5
  var track = nvgControlBg()
  var border = theme.nvgSeparatorColor()
  if s.isOn:
    track = acc
    border = acc
  if not s.enabled:
    track = track.withAlpha(0.5)
    border = border.withAlpha(0.5)
  c.setFillPaint(nvgcanvas.solidPaint(track))
  c.beginPath()
  c.roundedRect(r.x + 0.5, r.y + 0.5, max(r.width - 1.0, 1.0),
    max(r.height - 1.0, 1.0), radius)
  c.fill()
  if not s.isOn:
    c.setStrokePaint(nvgcanvas.solidPaint(border))
    c.setStrokeWidth(1.0)
    c.beginPath()
    c.roundedRect(r.x + 0.5, r.y + 0.5, max(r.width - 1.0, 1.0),
      max(r.height - 1.0, 1.0), radius)
    c.stroke()
  if s.enabled and (s.hovered or s.pressed):
    c.setStrokePaint(nvgcanvas.solidPaint(acc.withAlpha(0.25)))
    c.setStrokeWidth(4.0)
    c.beginPath()
    c.roundedRect(r.x + 0.5, r.y + 0.5, max(r.width - 1.0, 1.0),
      max(r.height - 1.0, 1.0), radius)
    c.stroke()
  # Sliding white knob.
  let kr = nvgSwitchKnobD * 0.5
  let cy = r.y + r.height * 0.5
  let kx =
    if s.isOn: r.x + r.width - nvgSwitchInset - kr
    else: r.x + nvgSwitchInset + kr
  var knob = NvgColor(r: 1, g: 1, b: 1, a: 1)
  if not s.enabled:
    knob = knob.withAlpha(0.7)
  c.setFillPaint(nvgcanvas.solidPaint(knob))
  c.beginPath()
  c.circle(kx, cy, kr)
  c.fill()
  c.setStrokePaint(nvgcanvas.solidPaint(
    theme.nvgSeparatorColor().withAlpha(0.6)))
  c.setStrokeWidth(1.0)
  c.beginPath()
  c.circle(kx, cy, kr - 0.5)
  c.stroke()

proc newNvgSwitch*(isOn = false): NvgSwitch =
  result = NvgSwitch(isOn: isOn, enabled: true)
  discard initNvgNode(result, likLeaf)
  let self = result
  self.onDraw(proc(c: Canvas, r: Rectangle) =
    paintSwitch(self, c, r))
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
      if was and self.containsAbs(ev.x, ev.y):
        self.isOn = not self.isOn
        self.dirty = true
        if not self.toggleHandler.isNil:
          self.toggleHandler(self.isOn)
    of nekDrag:
      let inside = self.containsAbs(ev.x, ev.y)
      if inside != self.pressed:
        self.pressed = inside
        self.dirty = true
    else:
      discard)
  # Space (AppKit keycode 49) toggles when focused.
  onKey(self, proc(n: NvgNode, ev: NvgInputEvent): bool =
    if not self.enabled or ev.kind != nekKeyDown or ev.keycode != 49:
      return false
    self.isOn = not self.isOn
    self.dirty = true
    if not self.toggleHandler.isNil:
      self.toggleHandler(self.isOn)
    true)

method measureSelf*(n: NvgSwitch, maxWidth: float64,
    maxHeight: float64): Size =
  size(nvgSwitchWidth, nvgSwitchHeight)

proc onToggled*(s: NvgSwitch, h: proc(on: bool)) =
  s.toggleHandler = h

proc setOn*(s: NvgSwitch, on: bool) =
  if s.isOn != on:
    s.isOn = on
    s.dirty = true
    if not s.toggleHandler.isNil:
      s.toggleHandler(s.isOn)

proc setEnabled*(s: NvgSwitch, e: bool) =
  s.enabled = e
  if not e:
    s.hovered = false
    s.pressed = false
  s.dirty = true
