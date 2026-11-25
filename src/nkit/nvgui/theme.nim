## nvgui theme bridge: live native tokens as nvg paints.
##
## Every proc queries the shared native theme at call time, so dark-mode
## flips apply on the next frame with no cache invalidation. Imported
## from `gui/theme`; no new color definitions here — one source of
## truth stays in the native theme.

import ../gui/theme as guithem
import ./color

export color

proc nvgAccent*(): NvgColor =
  when defined(macosx) or defined(ios) or defined(linux):
    guithem.accentColor().toNvg()
  else:
    rgbf(0.0, 0.48, 1.0)

proc nvgLabel*(): NvgColor =
  when defined(macosx) or defined(ios) or defined(linux):
    guithem.labelColor().toNvg()
  else:
    rgbf(0.0, 0.0, 0.0)

proc nvgSecondaryLabel*(): NvgColor =
  when defined(macosx) or defined(ios) or defined(linux):
    guithem.secondaryLabelColor().toNvg()
  else:
    rgbf(0.45, 0.45, 0.45)

proc nvgControlText*(): NvgColor =
  when defined(macosx) or defined(ios) or defined(linux):
    guithem.controlTextColor().toNvg()
  else:
    rgbf(0.0, 0.0, 0.0)

proc nvgControlBg*(): NvgColor =
  when defined(macosx) or defined(ios) or defined(linux):
    guithem.controlBackgroundColor().toNvg()
  else:
    rgbf(0.92, 0.92, 0.92)

proc nvgSeparatorColor*(): NvgColor =
  when defined(macosx) or defined(ios) or defined(linux):
    guithem.separatorColor().toNvg()
  else:
    rgbf(0.8, 0.8, 0.8)

proc nvgWindowBg*(): NvgColor =
  when defined(macosx) or defined(ios) or defined(linux):
    guithem.windowBackgroundColor().toNvg()
  else:
    rgbf(0.96, 0.96, 0.96)
