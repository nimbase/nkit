## Headless scene owner for tests and examples.
##
## Owns a CPU `nvg.Canvas` at a fixed pixel size, runs layout+paint,
## and can write the result to PNG. No window, no GPU: the reference
## path the future `host_macos` must match pixel-for-pixel on solids.

import nvg/canvas as nvgcanvas
import ./scene
import ./render

export scene
export render

type
  NvgHeadless* = ref object
    canvas*: Canvas
    root*: NvgNode

proc newNvgHeadless*(w, h: int, root: NvgNode = nil): NvgHeadless =
  result = NvgHeadless(canvas: nvgcanvas.newCanvas(w, h), root: root)

proc width*(s: NvgHeadless): int = s.canvas.width
proc height*(s: NvgHeadless): int = s.canvas.height

proc setRoot*(s: NvgHeadless, root: NvgNode) =
  s.root = root

proc frame*(s: NvgHeadless) =
  ## One layout+paint pass over the full surface.
  if s.root.isNil:
    return
  renderScene(s.canvas, s.root, float64(s.canvas.width),
    float64(s.canvas.height))

proc clear*(s: NvgHeadless, col: NvgColor) =
  s.canvas.clear(col)

proc clear*(s: NvgHeadless, col: KitColor) =
  s.canvas.clear(col.toNvg())

proc savePng*(s: NvgHeadless, path: string) =
  s.canvas.surface.savePng(path)

proc getPixel*(s: NvgHeadless, x, y: int): NvgColor =
  s.canvas.surface.getPixel(x, y)
