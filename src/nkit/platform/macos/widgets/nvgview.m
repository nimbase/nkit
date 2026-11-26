#import <Cocoa/Cocoa.h>
#import <stdlib.h>
#import <string.h>
#import "gui_common.h"

// Flipped (y-down, top-left origin) pixel view for the nvgui backend.
// Nim owns the pixels: present copies RGBA8 bytes, drawRect blits them
// via CGImage. Input (mouse/key/scroll/tracking) forwards to one global
// Nim callback keyed by view id. Frame changes forward to the shared
// frame-changed slot so Nim can resize its Canvas.

typedef void (*na_nvg_event_fn)(uint32_t view_id, int kind, double a,
                                double b, uint32_t mods, void* ctx);
typedef void (*na_frame_changed_fn2)(double width, double height, void* ctx);

enum {
  NA_NVG_MOUSE_DOWN = 1,
  NA_NVG_MOUSE_UP = 2,
  NA_NVG_MOUSE_MOVE = 3,
  NA_NVG_MOUSE_DRAG = 4,
  NA_NVG_SCROLL = 5,
  NA_NVG_KEY_DOWN = 6,
  NA_NVG_KEY_UP = 7,
  NA_NVG_ENTER = 8,
  NA_NVG_EXIT = 9,
  NA_NVG_RMOUSE_DOWN = 10,
  NA_NVG_RMOUSE_UP = 11,
  NA_NVG_MMOUSE_DOWN = 12,
  NA_NVG_MMOUSE_UP = 13,
  NA_NVG_RMOUSE_DRAG = 14,
  NA_NVG_MMOUSE_DRAG = 15,
  NA_NVG_DOUBLE_CLICK = 16,
};

static na_nvg_event_fn g_nvg_fn = NULL;
static void* g_nvg_ctx = NULL;

void na_nvg_set_event_callback(na_nvg_event_fn fn, void* ctx) {
  g_nvg_fn = fn;
  g_nvg_ctx = ctx;
}

static uint32_t nvg_mods(NSEvent* e) {
  return (uint32_t)(e.modifierFlags & 0xFFFFFFFFu);
}

@interface NANvgView : NSView {
  uint8_t* _pixels;
  int _pw;
  int _ph;
  double _pointW;
  double _pointH;
  uint32_t _viewId;
  na_frame_changed_fn2 _frameCallback;
  void* _frameCtx;
  NSTrackingArea* _tracking;
}
- (instancetype)initWithViewId:(uint32_t)viewId frame:(NSRect)frame;
@end

@implementation NANvgView

- (instancetype)initWithViewId:(uint32_t)viewId frame:(NSRect)frame {
  self = [super initWithFrame:frame];
  if (self) {
    _viewId = viewId;
    _pixels = NULL;
    _pw = 0;
    _ph = 0;
    self.wantsLayer = YES;
    // Redraw the layer on every setFrame: step (not just on
    // setNeedsDisplay) so resize increments always repaint.
    self.layerContentsRedrawPolicy =
        NSViewLayerContentsRedrawDuringViewResize;
  }
  return self;
}

// Never bit-stretch stale pixels during a live resize: redraw every
// increment instead. (Default YES keeps stretching the old backing
// store and only redraws when the drag ends.)
- (BOOL)preservesContentDuringLiveResize {
  return NO;
}

- (void)dealloc {
  if (_pixels) {
    free(_pixels);
    _pixels = NULL;
  }
}

- (BOOL)isFlipped {
  return YES;
}

- (BOOL)acceptsFirstResponder {
  return YES;
}

- (BOOL)acceptsFirstMouse:(NSEvent*)event {
  return YES;
}

- (void)setFrame:(NSRect)newFrame {
  BOOL sizeChanged = newFrame.size.width != self.frame.size.width ||
                     newFrame.size.height != self.frame.size.height;
  [super setFrame:newFrame];
  if (sizeChanged && _frameCallback) {
    _frameCallback(newFrame.size.width, newFrame.size.height, _frameCtx);
  }
}

- (void)setNvgFrameCallback:(na_frame_changed_fn2)fn ctx:(void*)ctx {
  _frameCallback = fn;
  _frameCtx = ctx;
}

- (void)presentPixels:(const uint8_t*)rgba
                    w:(int)w
                    h:(int)h
               pointW:(double)pointW
               pointH:(double)pointH {
  if (w <= 0 || h <= 0 || !rgba) {
    return;
  }
  size_t n = (size_t)w * (size_t)h * 4;
  if (w != _pw || h != _ph) {
    free(_pixels);
    _pixels = (uint8_t*)malloc(n);
    if (!_pixels) {
      _pw = 0;
      _ph = 0;
      return;
    }
    _pw = w;
    _ph = h;
  }
  memcpy(_pixels, rgba, n);
  _pointW = pointW;
  _pointH = pointH;
  [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  if (!_pixels || _pw <= 0 || _ph <= 0) {
    [[NSColor windowBackgroundColor] setFill];
    NSRectFill(self.bounds);
    return;
  }
  // Tag bytes as sRGB so the display pipeline and PNG export treat
  // them identity (nvg works straight sRGB bytes, opaque in practice).
  CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
  // RGBA8 straight alpha from nvg Surface (alpha last, byte order default).
  CGDataProviderRef prov = CGDataProviderCreateWithData(
      NULL, _pixels, (size_t)_pw * (size_t)_ph * 4, NULL);
  CGImageRef img = CGImageCreate(
      _pw, _ph, 8, 32, (size_t)_pw * 4, cs,
      kCGImageAlphaLast | kCGBitmapByteOrderDefault, prov, NULL, false,
      kCGRenderingIntentDefault);
  CGColorSpaceRelease(cs);
  CGDataProviderRelease(prov);
  if (!img) {
    return;
  }
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  CGContextSaveGState(ctx);
  // Flipped view: CG draws y-up, so flip to fill bounds top-left.
  CGContextTranslateCTM(ctx, 0, self.bounds.size.height);
  CGContextScaleCTM(ctx, 1.0, -1.0);
  // The canvas maps 1:1 to device pixels when the host scale is
  // right (host sizes it at points*backingScale). If a mismatch ever
  // occurs (1x canvas on a 2x screen), smooth filtering degrades like
  // every other AppKit view instead of showing hard blocks: at exact
  // 1:1 the filter is a no-op, so crispness is unaffected.
  CGContextSetInterpolationQuality(ctx, kCGInterpolationDefault);
  CGContextDrawImage(ctx, CGRectMake(0, 0, self.bounds.size.width,
                                     self.bounds.size.height),
                     img);
  CGContextRestoreGState(ctx);
  CGImageRelease(img);
}

- (void)updateTrackingAreas {
  [super updateTrackingAreas];
  if (_tracking) {
    [self removeTrackingArea:_tracking];
    _tracking = nil;
  }
  _tracking = [[NSTrackingArea alloc]
      initWithRect:self.bounds
           options:NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved |
                   NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect
             owner:self
          userInfo:nil];
  [self addTrackingArea:_tracking];
}

- (NSPoint)localPoint:(NSEvent*)event {
  return [self convertPoint:event.locationInWindow fromView:nil];
}

- (void)fire:(int)kind a:(double)a b:(double)b mods:(uint32_t)mods {
  if (g_nvg_fn) {
    g_nvg_fn(_viewId, kind, a, b, mods, g_nvg_ctx);
  }
}

- (void)mouseDown:(NSEvent*)event {
  [[self window] makeFirstResponder:self];
  NSPoint p = [self localPoint:event];
  [self fire:NA_NVG_MOUSE_DOWN a:p.x b:p.y mods:nvg_mods(event)];
  if (event.clickCount == 2) {
    // Double-click rides along as its own event right after the second
    // down, so press visuals and tap counting behave like native
    // buttons (tap fires on each release-inside, double handlers once).
    [self fire:NA_NVG_DOUBLE_CLICK a:p.x b:p.y mods:nvg_mods(event)];
  }
}

- (void)mouseUp:(NSEvent*)event {
  NSPoint p = [self localPoint:event];
  [self fire:NA_NVG_MOUSE_UP a:p.x b:p.y mods:nvg_mods(event)];
}

- (void)mouseMoved:(NSEvent*)event {
  NSPoint p = [self localPoint:event];
  [self fire:NA_NVG_MOUSE_MOVE a:p.x b:p.y mods:nvg_mods(event)];
}

- (void)mouseDragged:(NSEvent*)event {
  NSPoint p = [self localPoint:event];
  [self fire:NA_NVG_MOUSE_DRAG a:p.x b:p.y mods:nvg_mods(event)];
}

- (void)rightMouseDown:(NSEvent*)event {
  [[self window] makeFirstResponder:self];
  NSPoint p = [self localPoint:event];
  [self fire:NA_NVG_RMOUSE_DOWN a:p.x b:p.y mods:nvg_mods(event)];
  if (event.clickCount == 2) {
    [self fire:NA_NVG_DOUBLE_CLICK a:p.x b:p.y mods:nvg_mods(event)];
  }
}

- (void)rightMouseUp:(NSEvent*)event {
  NSPoint p = [self localPoint:event];
  [self fire:NA_NVG_RMOUSE_UP a:p.x b:p.y mods:nvg_mods(event)];
}

- (void)rightMouseDragged:(NSEvent*)event {
  NSPoint p = [self localPoint:event];
  [self fire:NA_NVG_RMOUSE_DRAG a:p.x b:p.y mods:nvg_mods(event)];
}

- (void)otherMouseDown:(NSEvent*)event {
  [[self window] makeFirstResponder:self];
  NSPoint p = [self localPoint:event];
  [self fire:NA_NVG_MMOUSE_DOWN a:p.x b:p.y mods:nvg_mods(event)];
  if (event.clickCount == 2) {
    [self fire:NA_NVG_DOUBLE_CLICK a:p.x b:p.y mods:nvg_mods(event)];
  }
}

- (void)otherMouseUp:(NSEvent*)event {
  NSPoint p = [self localPoint:event];
  [self fire:NA_NVG_MMOUSE_UP a:p.x b:p.y mods:nvg_mods(event)];
}

- (void)otherMouseDragged:(NSEvent*)event {
  NSPoint p = [self localPoint:event];
  [self fire:NA_NVG_MMOUSE_DRAG a:p.x b:p.y mods:nvg_mods(event)];
}

- (void)scrollWheel:(NSEvent*)event {
  [self fire:NA_NVG_SCROLL a:event.scrollingDeltaX b:event.scrollingDeltaY
           mods:nvg_mods(event)];
}

- (void)mouseEntered:(NSEvent*)event {
  NSPoint p = [self localPoint:event];
  [self fire:NA_NVG_ENTER a:p.x b:p.y mods:nvg_mods(event)];
}

- (void)mouseExited:(NSEvent*)event {
  NSPoint p = [self localPoint:event];
  [self fire:NA_NVG_EXIT a:p.x b:p.y mods:nvg_mods(event)];
}

- (void)keyDown:(NSEvent*)event {
  [self fire:NA_NVG_KEY_DOWN a:(double)event.keyCode b:0
           mods:nvg_mods(event)];
}

- (void)keyUp:(NSEvent*)event {
  [self fire:NA_NVG_KEY_UP a:(double)event.keyCode b:0
           mods:nvg_mods(event)];
}

- (void)flagsChanged:(NSEvent*)event {
  // Modifier-only presses arrive here (no keyDown).
  [self fire:NA_NVG_KEY_DOWN a:(double)event.keyCode b:1
           mods:nvg_mods(event)];
}

@end

void* na_nvg_view_create(uint32_t view_id) {
  NANvgView* view = [[NANvgView alloc] initWithViewId:view_id
                                               frame:NSMakeRect(0, 0, 100, 40)];
  na_gui_register_view(view);
  return (__bridge void*)view;
}

void na_nvg_view_destroy(void* ptr) {
  NANvgView* view = (__bridge NANvgView*)ptr;
  if (!view) {
    return;
  }
  [view removeFromSuperview];
  na_gui_unregister_view(view);
}

void na_nvg_view_present(void* ptr, const uint8_t* rgba, int w, int h,
                         double pointW, double pointH) {
  NANvgView* view = (__bridge NANvgView*)ptr;
  if (view) {
    [view presentPixels:rgba w:w h:h pointW:pointW pointH:pointH];
  }
}

void na_nvg_view_set_frame_callback(void* ptr, na_frame_changed_fn2 fn,
                                     void* ctx) {
  NANvgView* view = (__bridge NANvgView*)ptr;
  if (view) {
    [view setNvgFrameCallback:fn ctx:ctx];
  }
}

double na_nvg_view_scale_dbg(void* ptr, int* hasWin, double* winScale,
    double* mainScale) {
  // Scale-source breakdown for -d:nvguiDebug: distinguishes "view has
  // no window yet" from "window reports 1.0" from "main screen is 1.0".
  NANvgView* view = (__bridge NANvgView*)ptr;
  *hasWin = 0;
  *winScale = -1.0;
  *mainScale = -1.0;
  NSScreen* screen = [NSScreen mainScreen];
  if (screen) {
    *mainScale = (double)screen.backingScaleFactor;
  }
  if (!view) {
    return 1.0;
  }
  NSWindow* win = view.window;
  if (win) {
    *hasWin = 1;
    *winScale = (double)win.backingScaleFactor;
    return *winScale;
  }
  if (screen) {
    return *mainScale;
  }
  return 1.0;
}

double na_nvg_view_scale(void* ptr) {
  NANvgView* view = (__bridge NANvgView*)ptr;
  if (!view) {
    return 1.0;
  }
  NSWindow* win = view.window;
  if (win) {
    return (double)win.backingScaleFactor;
  }
  NSScreen* screen = [NSScreen mainScreen];
  if (screen) {
    return (double)screen.backingScaleFactor;
  }
  return 1.0;
}

void na_nvg_view_display(void* ptr) {
  // Push a pending present to glass immediately instead of waiting
  // for the next display pass. Used after resize repaints: display
  // scheduling during a live resize drag can otherwise coalesce until
  // mouse-up, leaving stretched pixels on screen. No-op when clean.
  NANvgView* view = (__bridge NANvgView*)ptr;
  if (view) {
    [view displayIfNeeded];
  }
}

bool na_nvg_view_snapshot(void* ptr, const char* utf8Path) {
  NANvgView* view = (__bridge NANvgView*)ptr;
  if (!view || !utf8Path) {
    return false;
  }
  NSRect bounds = view.bounds;
  if (bounds.size.width < 1 || bounds.size.height < 1) {
    return false;
  }
  NSBitmapImageRep* rep =
      [view bitmapImageRepForCachingDisplayInRect:bounds];
  if (!rep) {
    return false;
  }
  [view cacheDisplayInRect:bounds toBitmapImageRep:rep];
  NSData* png = [rep representationUsingType:NSBitmapImageFileTypePNG
                                  properties:@{}];
  if (!png) {
    return false;
  }
  NSString* path = [NSString stringWithUTF8String:utf8Path];
  return [png writeToFile:path atomically:YES] ? true : false;
}
