## macOS window host for nvgui (Phase 2).
##
## Mounts a flipped y-down `NANvgView` as the window root, runs a ~60fps
## main-thread loop (`dispatchAfterMain`), and presents the nvg `Surface`
## as a CGImage. Both `nbCpu` and `nbMetal` end in `surf.pixels`
## (Metal shades then readbacks), so one present path covers both.
## Resize recreates the Canvas at points*scale, preserving the font and
## image registries.

import std/monotimes
import std/times
import std/tables
import ../window
import ../foundation/geometry
import ../foundation/id_allocator
import ../platform/macos/nsfunctions
import ../platform/macos/dispatcher_macos
import nvg/canvas as nvgcanvas
import nvg/backends/backend
import ./scene
import ./render
import ./input

export scene
export input

type
  NvgBackendKind* = enum
    nbCpu
    nbMetal

  NvgFrameProc* = proc(c: Canvas, dt: float64) {.closure.}
  NvgRawInputProc* = proc(ev: NvgInputEvent) {.closure.}

  NvgWindow* = ref object
    win*: Window
    viewPtr*: pointer
    viewId*: uint32
    canvas*: Canvas
    backendKind*: NvgBackendKind
    root*: NvgNode
    onFrame*: NvgFrameProc
    onRawInput*: NvgRawInputProc
    background*: NvgColor
    running*: bool
    lastTick*: MonoTime
    pointW*, pointH*: float64
    pixelRatio*: float64

var hosts = initTable[uint32, NvgWindow]()
var inputArmed = false

proc copyRegistries(dst, src: Canvas) =
  dst.images = src.images
  dst.nextImageId = src.nextImageId
  dst.fonts = src.fonts
  dst.fontNames = src.fontNames
  dst.nextFontId = src.nextFontId

proc makeBackend(kind: NvgBackendKind, w, h: int): Backend =
  when defined(nvgMetal):
    if kind == nbMetal:
      return Backend(newMetalBackend(w, h))
  Backend(newCpuBackend())

proc ensureCanvas(h: NvgWindow, w, hpx: int) =
  let wpx = max(w, 1)
  let hpxi = max(hpx, 1)
  if not h.canvas.isNil and h.canvas.width == wpx and
      h.canvas.height == hpxi:
    return
  let old = h.canvas
  let b = makeBackend(h.backendKind, wpx, hpxi)
  h.canvas = nvgcanvas.newCanvas(wpx, hpxi, b)
  h.canvas.setPixelRatio(h.pixelRatio)
  if not old.isNil:
    copyRegistries(h.canvas, old)

proc nvgEventTrampoline(viewId: uint32, kind: cint, a, b: cdouble,
    mods: uint32, ctx: pointer) {.cdecl.} =
  let h = hosts.getOrDefault(viewId)
  if h.isNil or h.root.isNil:
    return
  let evKind =
    case int(kind)
    of naNvgMouseDown: nekPress
    of naNvgMouseUp: nekRelease
    of naNvgMouseMove: nekMove
    of naNvgMouseDrag: nekDrag
    of naNvgScroll: nekScroll
    of naNvgKeyDown: nekKeyDown
    of naNvgKeyUp: nekKeyUp
    of naNvgEnter: nekEnter
    of naNvgExit: nekExit
    else: nekMove
  var ev = NvgInputEvent(kind: evKind, x: float64(a), y: float64(b),
    mods: modsFromBits(mods))
  if evKind == nekScroll:
    ev.dx = float64(a)
    ev.dy = float64(b)
    # Scroll keeps the last known pointer pos for hit-testing.
    let hovered = h.root.findById(nvgHoveredId())
    if not hovered.isNil:
      ev.x = hovered.frame.x + hovered.frame.width * 0.5
      ev.y = hovered.frame.y + hovered.frame.height * 0.5
  elif evKind in {nekKeyDown, nekKeyUp}:
    ev.keycode = int(a)
  discard dispatchNvgInput(h.root, ev)
  if not h.onRawInput.isNil:
    h.onRawInput(ev)
  # Input mutated scene state: repaint on the next tick (loop always
  # repaints while running, so nothing to do here).

proc nvgResizeTrampoline(w, h: cdouble, ctx: pointer) {.cdecl.} =
  let viewId = cast[uint](ctx)
  let host = hosts.getOrDefault(uint32(viewId))
  if host.isNil:
    return
  host.pointW = float64(w)
  host.pointH = float64(h)

proc ensureInputArmed() =
  if not inputArmed:
    naNvgSetEventCallback(nvgEventTrampoline, nil)
    inputArmed = true

proc currentScale(viewPtr: pointer): float64 =
  let s = float64(naNvgViewScale(viewPtr))
  if s <= 0.0: 1.0 else: s

proc newNvgWindow*(title: string, w, h: float64,
    backendKind = nbCpu): NvgWindow =
  ## Creates a native window with an nvg pixel view mounted as root.
  ## Call `setRoot`, then `show`; the frame loop starts with `show`.
  ensureInputArmed()
  let win = newWindow()
  win.setTitle(title)
  win.setSize(size(w, h), false)
  let vid = allocate(typeTagGuiWidget).uint32
  let vp = naNvgViewCreate(vid)
  naWindowSetRootView(win.nativeKey, vp)
  result = NvgWindow(win: win, viewPtr: vp, viewId: vid,
    backendKind: backendKind, background: NvgColor(r: 0.94, g: 0.94,
      b: 0.96, a: 1.0), pointW: w, pointH: h, pixelRatio: 1.0)
  hosts[vid] = result
  result.pixelRatio = currentScale(vp)
  result.ensureCanvas(max(1, int(w * result.pixelRatio)),
    max(1, int(h * result.pixelRatio)))
  naNvgViewSetFrameCallback(vp, nvgResizeTrampoline,
    cast[pointer](cast[uint](vid)))

proc setRoot*(h: NvgWindow, root: NvgNode) =
  h.root = root

proc setBackground*(h: NvgWindow, c: NvgColor) =
  h.background = c

proc setBackground*(h: NvgWindow, c: KitColor) =
  h.background = c.toNvg()

proc setOnFrame*(h: NvgWindow, p: NvgFrameProc) =
  h.onFrame = p

proc setOnRawInput*(h: NvgWindow, p: NvgRawInputProc) =
  h.onRawInput = p

proc canvasSize*(h: NvgWindow): tuple[w, hp: int] =
  (h.canvas.width, h.canvas.height)

proc present(h: NvgWindow) =
  let s = h.canvas.surf
  if s.pixels.len == 0 or s.w <= 0 or s.h <= 0:
    return
  naNvgViewPresent(h.viewPtr, addr s.pixels[0], cint(s.w), cint(s.h),
    cdouble(h.pointW), cdouble(h.pointH))

proc tick(h: NvgWindow) =
  if not h.running:
    return
  let now = getMonoTime()
  let dt = inMilliseconds(now - h.lastTick).float64 / 1000.0
  h.lastTick = now
  h.pixelRatio = currentScale(h.viewPtr)
  h.ensureCanvas(max(1, int(h.pointW * h.pixelRatio)),
    max(1, int(h.pointH * h.pixelRatio)))
  if not h.root.isNil:
    h.canvas.clear(h.background)
    renderScene(h.canvas, h.root, h.pointW, h.pointH)
  if not h.onFrame.isNil:
    h.onFrame(h.canvas, dt)
  h.present()
  let self = h
  dispatchAfterMain(16) do ():
    self.tick()

proc show*(h: NvgWindow) =
  h.win.show()
  h.win.focus()
  if not h.running:
    h.running = true
    h.lastTick = getMonoTime()
    h.pixelRatio = currentScale(h.viewPtr)
    let self = h
    dispatchAfterMain(16) do ():
      self.tick()
    # Paint one frame immediately so the window never flashes empty.
    h.tick()

proc stop*(h: NvgWindow) =
  h.running = false

proc snapshot*(h: NvgWindow, path: string): bool =
  ## Renders the pixel view into a PNG file in-process (bypasses the
  ## window server: works headless and on any Space). Used for visual
  ## regression checks of the present path.
  naNvgViewSnapshot(h.viewPtr, path.cstring)

proc destroy*(h: NvgWindow) =
  ## Stops the loop and removes the pixel view. The native `Window`
  ## stays alive for the caller to `free`.
  h.running = false
  hosts.del(h.viewId)
  if not h.viewPtr.isNil:
    naNvgViewDestroy(h.viewPtr)
    h.viewPtr = nil
