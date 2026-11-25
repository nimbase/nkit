## nkit <-> nvg color bridge.
##
## nkit `foundation/color.Color` is straight RGBA8 (`uint8`); nvg
## `types.Color` is straight 0..1 floats. Conversions are exact at the
## byte grid (round-half-up on the way back, matching `surface.toRgba8`).

import ../foundation/color as kitcolor
import nvg/types as nvgtypes

export kitcolor except Color
export nvgtypes except Color

type KitColor* = kitcolor.Color
type NvgColor* = nvgtypes.Color

proc toNvg*(c: KitColor): NvgColor {.inline.} =
  nvgtypes.rgba(c.r, c.g, c.b, c.a)

proc toKit*(c: NvgColor): KitColor {.inline.} =
  let (r, g, b, a) = c.toRgba8()
  kitcolor.color(r, g, b, a)
