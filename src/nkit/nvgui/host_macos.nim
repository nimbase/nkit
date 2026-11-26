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
when defined(nvguiDebug):
  import std/syncio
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
import ./theme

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
    firstFrame*: bool
    inputDirty*: bool
    lastPaint*: MonoTime
    lastTick*: MonoTime
    pointW*, pointH*: float64
    pixelRatio*: float64
    lastLoggedScale*: float64
      ## Last ratio emitted by the scale debug line; tick only logs on
      ## change so steady state stays quiet.

var hosts = initTable[uint32, NvgWindow]()
var inputArmed = false

var lastNvgWindow: NvgWindow = nil

proc mostRecentNvgWindow*(): NvgWindow =
  ## Window returned by the last newNvgWindow() call; the default mount
  ## target for the `layout do:` template.
  lastNvgWindow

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
  when defined(nvguiDebug):
    stderr.writeLine("[nvgui] canvas ", wpx, "x", hpxi, " points ",
      h.pointW, "x", h.pointH, " scale ", h.pixelRatio)
  if not old.isNil:
    copyRegistries(h.canvas, old)

proc currentScale(viewPtr: pointer): float64 =
  let s = float64(naNvgViewScale(viewPtr))
  if s <= 0.0: 1.0 else: s

when defined(nvguiDebug):
  proc logScaleDbg(h: NvgWindow, why: string) =
    ## Scale-source breakdown: distinguishes "view has no window yet"
    ## from "window reports 1.0" from "main screen is 1.0". Called at
    ## show and whenever tick observes a ratio change.
    var hw: cint = 0
    var ws, ms: cdouble = -1.0
    discard naNvgViewScaleDbg(h.viewPtr, addr hw, addr ws, addr ms)
    let cw = if h.canvas.isNil: -1 else: h.canvas.width
    let ch = if h.canvas.isNil: -1 else: h.canvas.height
    stderr.writeLine("[nvgui] scale(", why, ") ratio=", h.pixelRatio,
      " hasWin=", hw, " win=", ws, " main=", ms,
      " canvas=", cw, "x", ch, " points=", h.pointW, "x", h.pointH)

proc present(h: NvgWindow) =
  let s = h.canvas.surf
  if s.pixels.len == 0 or s.w <= 0 or s.h <= 0:
    return
  naNvgViewPresent(h.viewPtr, addr s.pixels[0], cint(s.w), cint(s.h),
    cdouble(h.pointW), cdouble(h.pointH))

proc paintFrame(h: NvgWindow): bool =
  ## Synchronous clear+render+present+display on the main thread.
  ## Called by the frame loop and directly by the resize trampoline:
  ## setFrame: fires inside the tracking loop, where scheduled GCD
  ## ticks may stall, so waiting for the next tick leaves stretched
  ## pixels on screen through the whole drag. Pure CPU work plus a
  ## blit; no AppKit layout calls, so re-entrancy from layout is safe.
  ## Rate-limited to one paint per 16 ms across all callers: setFrame:
  ## storms during a fast drag would otherwise rasterize far past
  ## display rate (the first frame bypasses the limit). Throttled
  ## callers keep their dirty state, so the next tick picks them up.
  ## Returns true when a paint happened.
  if h.viewPtr.isNil or h.canvas.isNil:
    return false
  let now = getMonoTime()
  if not h.firstFrame and inMilliseconds(now - h.lastPaint) < 16:
    return false
  h.lastPaint = now
  let dt = inMilliseconds(now - h.lastTick).float64 / 1000.0
  h.lastTick = now
  let animate = not h.onFrame.isNil
  if not h.root.isNil:
    h.canvas.clear(h.background)
    renderScene(h.canvas, h.root, h.pointW, h.pointH, h.pixelRatio)
  elif animate:
    h.canvas.clear(h.background)
  if animate:
    h.onFrame(h.canvas, dt)
  h.firstFrame = false
  h.inputDirty = false
  h.present()
  naNvgViewDisplay(h.viewPtr)
  true

proc nvgEventTrampoline(viewId: uint32, kind: cint, a, b: cdouble,
    mods: uint32, ctx: pointer) {.cdecl.} =
  let h = hosts.getOrDefault(viewId)
  if h.isNil or h.root.isNil:
    return
  # Any input may change visuals (hover states, custom drawProcs):
  # repaint on the next tick even if no node marked itself dirty.
  h.inputDirty = true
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
    of naNvgRMouseDown: nekRightPress
    of naNvgRMouseUp: nekRightRelease
    of naNvgMMouseDown: nekMiddlePress
    of naNvgMMouseUp: nekMiddleRelease
    of naNvgRMouseDrag: nekRightDrag
    of naNvgMMouseDrag: nekMiddleDrag
    of naNvgDoubleClick: nekDoubleClick
    else: nekMove
  var ev = NvgInputEvent(kind: evKind, x: float64(a), y: float64(b),
    mods: modsFromBits(mods))
  if evKind == nekScroll:
    ev.dx = float64(a)
    ev.dy = float64(b)
    # Scroll keeps the last pointer pos for hit-testing.
    let hovered = h.root.findById(nvgHoveredId())
    if not hovered.isNil:
      ev.x = hovered.absX + hovered.frame.width * 0.5
      ev.y = hovered.absY + hovered.frame.height * 0.5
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
  if host.isNil or host.viewPtr.isNil:
    return
  host.pointW = float64(w)
  host.pointH = float64(h)
  # Paint synchronously: this fires inside the tracking loop where
  # scheduled ticks may stall. Without this the drag shows stretched
  # pixels until mouse-up even though the size is already known here.
  host.pixelRatio = currentScale(host.viewPtr)
  host.ensureCanvas(max(1, int(host.pointW * host.pixelRatio)),
    max(1, int(host.pointH * host.pixelRatio)))
  if host.root.isNil:
    return
  host.root.dirty = true
  discard host.paintFrame()

proc ensureInputArmed() =
  if not inputArmed:
    naNvgSetEventCallback(nvgEventTrampoline, nil)
    inputArmed = true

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
  # The window server stretches the whole window backing store during a
  # live resize unless the window opts out (the per-view
  # preservesContent flag alone does not stop it). This window exists
  # solely to host the pixel view. Native windows keep the default.
  naWindowSetPreservesContentDuringLiveResize(win.nativeKey, false)
  when defined(nvguiDebug):
    stderr.writeLine("[nvgui] window live-resize stretch disabled")
  result = NvgWindow(win: win, viewPtr: vp, viewId: vid,
    backendKind: backendKind, background: nvgWindowBg(), pointW: w,
    pointH: h, pixelRatio: 1.0, firstFrame: true)
  hosts[vid] = result
  result.pixelRatio = currentScale(vp)
  result.ensureCanvas(max(1, int(w * result.pixelRatio)),
    max(1, int(h * result.pixelRatio)))
  naNvgViewSetFrameCallback(vp, nvgResizeTrampoline,
    cast[pointer](cast[uint](vid)))
  lastNvgWindow = result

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

proc tick(h: NvgWindow) =
  if not h.running or h.viewPtr.isNil:
    return
  h.pixelRatio = currentScale(h.viewPtr)
  when defined(nvguiDebug):
    if h.pixelRatio != h.lastLoggedScale:
      h.lastLoggedScale = h.pixelRatio
      logScaleDbg(h, "tick")
  # Poll the live view bounds every frame: the constructor size is the
  # window frame (includes title bar). naViewGetFrame works on any NSView.
  var fx, fy, fw, fh: float64
  naViewGetFrame(h.viewPtr, addr fx, addr fy, addr fw, addr fh)
  if fw > 0.0 and fh > 0.0 and (fw != h.pointW or fh != h.pointH):
    when defined(nvguiDebug):
      stderr.writeLine("[nvgui] view bounds ", fw, "x", fh,
        " (was ", h.pointW, "x", h.pointH, ")")
    h.pointW = fw
    h.pointH = fh
    # Layout depends on size: a resize alone must repaint even with
    # no other dirty state, or the gated loop would keep presenting
    # the stale canvas stretched into the new bounds.
    if not h.root.isNil:
      h.root.dirty = true
  h.ensureCanvas(max(1, int(h.pointW * h.pixelRatio)),
    max(1, int(h.pointH * h.pixelRatio)))
  # Retained mode paints only when dirty: a clean tree with no
  # immediate hook costs one bounds query per tick (~0% CPU). An
  # installed onFrame hook implies animation and repaints every tick.
  # (Resize increments paint synchronously in nvgResizeTrampoline;
  # by the time the tick runs the tree is usually clean again.)
  let animate = not h.onFrame.isNil
  if animate or h.firstFrame or h.inputDirty or
      (not h.root.isNil and isDirtyTree(h.root)):
    discard h.paintFrame()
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
    when defined(nvguiDebug):
      h.lastLoggedScale = h.pixelRatio
      logScaleDbg(h, "show")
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
