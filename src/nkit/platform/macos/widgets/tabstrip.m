#import <Cocoa/Cocoa.h>
#import "gui_common.h"

// Native tab strip: scrollable cell row, close buttons, + button,
// insertion marker, in-window drag reorder. Content-agnostic: cells are
// (title, id) pairs owned by Nim; only indices and ids cross the bridge.
//
// Drag payload is the tab id on pasteboard type "com.nkit.tab-id"
// (newline-joined, so a future pair/group travels the same way).
// Cross-window moves and drop-outside-to-new-window belong to the
// coordinator step; here a drag ending outside only cancels.

// Event kinds delivered to na_tabstrip_set_event_callback.
#define NA_TABSTRIP_SELECT 0
#define NA_TABSTRIP_CLOSE 1
#define NA_TABSTRIP_NEWTAB 2
#define NA_TABSTRIP_MOVE 3

typedef void (*na_tabstrip_event_fn)(uint32_t widget_id, int kind,
                                     int64_t a, int64_t b, void* ctx);

static na_tabstrip_event_fn g_tabstrip_fn = NULL;
static void* g_tabstrip_ctx = NULL;

static NSString* const kTabDragType = @"com.nkit.tab-id";

// Press-delivery counter: incremented by every cell mouseDown.
// Distinguishes "press never reached the cell" (drag region eats it)
// from "press arrived but click/drag handling dropped it".
static int g_cell_mousedown_count = 0;

static const CGFloat kStripHeight = 32.0;static const CGFloat kCellHeight = 24.0;
static const CGFloat kCellGap = 4.0;
static const CGFloat kCellMinWidth = 72.0;
static const CGFloat kCellMaxWidth = 220.0;
static const CGFloat kPlusWidth = 28.0;

static void tabstrip_emit(uint32_t widget_id, int kind, int64_t a,
                          int64_t b) {
  if (g_tabstrip_fn) {
    g_tabstrip_fn(widget_id, kind, a, b, g_tabstrip_ctx);
  }
}

void na_tabstrip_set_event_callback(na_tabstrip_event_fn fn, void* ctx) {
  g_tabstrip_fn = fn;
  g_tabstrip_ctx = ctx;
}

// Control-action thunks. Cell indexes ride in ctx; targets are rebuilt
// with the cells on every setTabs so they stay current.
static void tabstrip_close_thunk(uint32_t widget_id, void* ctx) {
  int64_t idx = (int64_t)(intptr_t)ctx;
  if (g_tabstrip_fn) {
    g_tabstrip_fn(widget_id, NA_TABSTRIP_CLOSE, idx, 0, g_tabstrip_ctx);
  }
}

static void tabstrip_newtab_thunk(uint32_t widget_id, void* ctx) {
  (void)ctx;
  tabstrip_emit(widget_id, NA_TABSTRIP_NEWTAB, 0, 0);
}

@class NATabStripView;

@interface NATabStripCell : NSView
@property(nonatomic, weak) NATabStripView* strip;
@property(nonatomic, assign) int64_t cellIndex;
@property(nonatomic, assign) uint64_t tabId;
@property(nonatomic, assign) BOOL selected;
@property(nonatomic, strong) NSTextField* label;
@property(nonatomic, strong) NSButton* closeButton;
- (instancetype)initWithIndex:(int64_t)index tabId:(uint64_t)tabId
                       title:(NSString*)title;
@end

@interface NATabStripView : NSView <NSDraggingSource, NSDraggingDestination>
@property(nonatomic, assign) uint32_t widgetId;
@property(nonatomic, strong) NSScrollView* scrollView;
@property(nonatomic, strong) NSView* docView;
@property(nonatomic, strong) NSButton* plusButton;
@property(nonatomic, strong) NSView* insertionMarker;
@property(nonatomic, strong) NSMutableArray<NATabStripCell*>* cells;
@property(nonatomic, strong) NSMutableArray* actionTargets;
@property(nonatomic, strong) NSArray<NSNumber*>* tabIds;
@property(nonatomic, assign) int64_t selectedIndex;
@property(nonatomic, strong) NSSet<NSNumber*>* draggedIds;
@property(nonatomic, assign) CGFloat leadingInset;
- (void)relayoutCells;
- (void)cellClicked:(NATabStripCell*)cell;
- (void)beginTabDragWithItems:(NSArray<NSDraggingItem*>*)items
                       tabIds:(NSSet<NSNumber*>*)tabIds
                        event:(NSEvent*)event;
- (int64_t)insertionIndexForPoint:(NSPoint)p
                   skippingIds:(NSSet<NSNumber*>*)skipped;
- (int64_t)indexOfTabId:(uint64_t)tabId;
@end

// --- Cell ---------------------------------------------------------------

@implementation NATabStripCell {
  NSEvent* _pressEvent;
  BOOL _dragging;
}

- (instancetype)initWithIndex:(int64_t)index tabId:(uint64_t)tabId
                       title:(NSString*)title {
  self = [super initWithFrame:NSMakeRect(0, 0, 100, kCellHeight)];
  if (self) {
    _cellIndex = index;
    _tabId = tabId;
    self.wantsLayer = YES;
    self.layer.cornerRadius = 6.0;

    _label = [NSTextField labelWithString:title ?: @""];
    _label.font = [NSFont systemFontOfSize:12.0];
    _label.textColor = NSColor.labelColor;
    _label.lineBreakMode = NSLineBreakByTruncatingTail;
    _label.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_label];

    _closeButton = [NSButton buttonWithTitle:@"\u00D7"
                                     target:nil
                                     action:nil];
    _closeButton.bezelStyle = NSBezelStyleInline;
    _closeButton.bordered = NO;
    _closeButton.font = [NSFont systemFontOfSize:11.0];
    _closeButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_closeButton];

    [NSLayoutConstraint activateConstraints:@[
      [_label.leadingAnchor constraintEqualToAnchor:self.leadingAnchor
                                           constant:8.0],
      [_label.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
      [_closeButton.leadingAnchor constraintEqualToAnchor:_label.trailingAnchor
                                                 constant:4.0],
      [_closeButton.trailingAnchor constraintEqualToAnchor:self.trailingAnchor
                                                  constant:-4.0],
      [_closeButton.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
      [_closeButton.widthAnchor constraintEqualToConstant:16.0],
      [_closeButton.heightAnchor constraintEqualToConstant:16.0],
    ]];
    [_label setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                   forOrientation:NSLayoutConstraintOrientationHorizontal];
  }
  return self;
}

- (void)setSelected:(BOOL)selected {
  _selected = selected;
  if (selected) {
    self.layer.backgroundColor =
        [[NSColor.controlAccentColor colorWithAlphaComponent:0.22] CGColor];
  } else {
    self.layer.backgroundColor = [[NSColor clearColor] CGColor];
  }
}

- (void)mouseDown:(NSEvent*)event {
  g_cell_mousedown_count++;
  _pressEvent = event;
  _dragging = NO;
}

- (void)mouseDragged:(NSEvent*)event {
  if (_dragging || !self.strip) {
    return;
  }
  NSPoint cur = [event locationInWindow];
  NSPoint first = [_pressEvent locationInWindow];
  if (hypot(cur.x - first.x, cur.y - first.y) < 3.0) {
    return;
  }
  _dragging = YES;
  NSString* payload =
      [NSString stringWithFormat:@"%llu", (unsigned long long)_tabId];
  NSPasteboardItem* item = [[NSPasteboardItem alloc] init];
  [item setString:payload forType:kTabDragType];
  NSDraggingItem* di =
      [[NSDraggingItem alloc] initWithPasteboardWriter:item];
  NSRect screenFrame =
      [self.window convertRectToScreen:[self convertRect:self.bounds
                                                 toView:nil]];
  di.draggingFrame = screenFrame;
  [self.strip beginTabDragWithItems:@[ di ]
                           tabIds:[NSSet setWithObject:@( _tabId )]
                              event:_pressEvent];
}

- (void)mouseUp:(NSEvent*)event {
  (void)event;
  if (!_dragging && self.strip) {
    [self.strip cellClicked:self];
  }
  _pressEvent = nil;
  _dragging = NO;
}

@end

// --- Strip --------------------------------------------------------------

@implementation NATabStripView

- (instancetype)initWithWidgetId:(uint32_t)widget_id {
  self = [super initWithFrame:NSMakeRect(0, 0, 200, kStripHeight)];
  if (self) {
    _widgetId = widget_id;
    _cells = [NSMutableArray array];
    _actionTargets = [NSMutableArray array];
    _tabIds = @[];
    _selectedIndex = -1;
    _leadingInset = 0;

    _scrollView = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _scrollView.hasHorizontalScroller = NO;
    _scrollView.hasVerticalScroller = NO;
    _scrollView.drawsBackground = NO;
    _scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_scrollView];

    _docView = [[NSView alloc] initWithFrame:NSZeroRect];
    _scrollView.documentView = _docView;

    _plusButton = [NSButton buttonWithTitle:@"+"
                                    target:nil
                                    action:nil];
    _plusButton.bezelStyle = NSBezelStyleInline;
    _plusButton.bordered = NO;
    _plusButton.font = [NSFont systemFontOfSize:16.0];
    _plusButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_plusButton];

    _insertionMarker = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 2, kCellHeight)];
    _insertionMarker.wantsLayer = YES;
    _insertionMarker.layer.backgroundColor =
        [NSColor.controlAccentColor CGColor];
    _insertionMarker.hidden = YES;
    [_docView addSubview:_insertionMarker];

    [NSLayoutConstraint activateConstraints:@[
      [_scrollView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
      [_scrollView.topAnchor constraintEqualToAnchor:self.topAnchor],
      [_scrollView.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
      [_scrollView.trailingAnchor constraintEqualToAnchor:_plusButton.leadingAnchor],
      [_plusButton.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
      [_plusButton.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
      [_plusButton.widthAnchor constraintEqualToConstant:kPlusWidth],
    ]];

    [self registerForDraggedTypes:@[ kTabDragType ]];
  }
  return self;
}

- (NSSize)intrinsicContentSize {
  return NSMakeSize(NSViewNoInstrinsicMetric, kStripHeight);
}

- (void)setTabsWithTitles:(NSArray<NSString*>*)titles
                      ids:(NSArray<NSNumber*>*)ids {
  for (NATabStripCell* cell in _cells) {
    [cell removeFromSuperview];
  }
  [_cells removeAllObjects];
  [_actionTargets removeAllObjects];
  // The clear above also drops the plus target (controls hold targets
  // weakly), so re-wire it every time or the first sync disarms `+`.
  NAGenericTarget* plusTarget =
      na_target_new(_widgetId, tabstrip_newtab_thunk, NULL);
  [_actionTargets addObject:plusTarget];
  _plusButton.target = plusTarget;
  _plusButton.action = @selector(fire:);
  // The plus target is rebuilt with the cells so indexes stay current.
  _tabIds = [ids copy];
  for (NSUInteger i = 0; i < titles.count; i++) {
    NSString* title = titles[i];
    uint64_t tabId =
        (i < ids.count) ? [ids[i] unsignedLongLongValue] : 0;
    NATabStripCell* cell =
        [[NATabStripCell alloc] initWithIndex:(int64_t)i
                                        tabId:tabId
                                        title:title];
    cell.strip = self;
    NAGenericTarget* closeTarget = na_target_new(
        _widgetId, tabstrip_close_thunk, (void*)(intptr_t)i);
    [_actionTargets addObject:closeTarget];
    cell.closeButton.target = closeTarget;
    cell.closeButton.action = @selector(fire:);
    [_docView addSubview:cell positioned:NSWindowBelow relativeTo:_insertionMarker];
    [_cells addObject:cell];
  }
  if (_selectedIndex >= (int64_t)_cells.count) {
    _selectedIndex = (int64_t)_cells.count - 1;
  }
  [self relayoutCells];
}

- (void)relayoutCells {
  // Cells start after leadingInset so a host can clear floating window
  // controls (traffic lights) without padding the whole strip: the `+`
  // button stays pinned trailing and only the tabs (not the strip)
  // shift right.
  //
  // Frames are rounded to whole points: fractional origins render text
  // off the pixel grid and blur it.
  CGFloat x = round(_leadingInset);
  NSDictionary* attrs = @{NSFontAttributeName : [NSFont systemFontOfSize:12.0]};
  for (NATabStripCell* cell in _cells) {
    CGFloat tw = [cell.label.stringValue sizeWithAttributes:attrs].width;
    CGFloat w = ceil(tw + 8.0 + 4.0 + 16.0 + 8.0);
    w = fmin(fmax(w, kCellMinWidth), kCellMaxWidth);
    CGFloat y = round((kStripHeight - kCellHeight) / 2.0);
    cell.frame = NSMakeRect(round(x), y, w, kCellHeight);
    cell.cellIndex = [_cells indexOfObject:cell];
    cell.selected = (cell.cellIndex == _selectedIndex);
    x += w + kCellGap;
  }
  CGFloat contentW = (_cells.count > 0) ? (x - kCellGap) : 0;
  CGFloat visibleW = _scrollView.contentSize.width;
  _docView.frame =
      NSMakeRect(0, 0, fmax(contentW, visibleW), kStripHeight);
}

- (void)layout {
  [super layout];
  [self relayoutCells];
}

- (void)selectIndex:(int64_t)index {
  if (index < -1 || index >= (int64_t)_cells.count) {
    return;
  }
  _selectedIndex = index;
  [self relayoutCells];
  // Keep the selection visible.
  if (index >= 0 && (NSUInteger)index < _cells.count) {
    [_cells[(NSUInteger)index] scrollRectToVisible:_cells[(NSUInteger)index].bounds];
  }
}

- (int64_t)indexOfTabId:(uint64_t)tabId {
  for (NSUInteger i = 0; i < _tabIds.count; i++) {
    if ([_tabIds[i] unsignedLongLongValue] == tabId) {
      return (int64_t)i;
    }
  }
  return -1;
}

- (void)cellClicked:(NATabStripCell*)cell {
  int64_t idx = [_cells indexOfObject:cell];
  if (idx != NSNotFound) {
    tabstrip_emit(_widgetId, NA_TABSTRIP_SELECT, (int64_t)idx, 0);
  }
}

// --- Drag source ---

- (void)beginTabDragWithItems:(NSArray<NSDraggingItem*>*)items
                       tabIds:(NSSet<NSNumber*>*)tabIds
                        event:(NSEvent*)event {
  _draggedIds = tabIds;
  [self beginDraggingSessionWithItems:items event:event source:self];
}

- (NSDragOperation)draggingSession:(NSDraggingSession*)session
    sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
  (void)session;
  if (context == NSDraggingContextWithinApplication) {
    return NSDragOperationMove;
  }
  // Outside the app cancels in this step; the coordinator step will
  // turn an outside drop into a new window instead.
  return NSDragOperationNone;
}

- (void)draggingSession:(NSDraggingSession*)session
           endedAtPoint:(NSPoint)screenPoint
              operation:(NSDragOperation)operation {
  (void)session;
  (void)screenPoint;
  (void)operation;
  _draggedIds = nil;
  _insertionMarker.hidden = YES;
}

// --- Drag destination ---

- (NSArray<NSNumber*>*)draggedTabIds:(id<NSDraggingInfo>)sender {
  NSString* s =
      [[sender draggingPasteboard] stringForType:kTabDragType];
  if (!s || s.length == 0) {
    return @[];
  }
  NSMutableArray<NSNumber*>* out = [NSMutableArray array];
  for (NSString* part in [s componentsSeparatedByString:@"\n"]) {
    unsigned long long v = [part longLongValue];
    if (v != 0) {
      [out addObject:@(v)];
    }
  }
  return out;
}

- (int64_t)insertionIndexForPoint:(NSPoint)p
                   skippingIds:(NSSet<NSNumber*>*)skipped {
  for (NSUInteger i = 0; i < _cells.count; i++) {
    uint64_t tabId =
        (i < _tabIds.count) ? [_tabIds[i] unsignedLongLongValue] : 0;
    if (skipped && [skipped containsObject:@(tabId)]) {
      continue;
    }
    NSRect f = _cells[i].frame;
    if (p.x < NSMidX(f)) {
      return (int64_t)i;
    }
  }
  // Count positions past skipped cells as the end, matching the
  // reference strip: dropping back where the dragged cell sits is a
  // no-op after the remove-then-insert rule.
  if (skipped.count > 0) {
    return (int64_t)_cells.count - (int64_t)skipped.count;
  }
  return (int64_t)_cells.count;
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
  return [self draggingUpdated:sender];
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)sender {
  NSArray<NSNumber*>* ids = [self draggedTabIds:sender];
  if (ids.count == 0) {
    _insertionMarker.hidden = YES;
    return NSDragOperationNone;
  }
  NSSet<NSNumber*>* set = [NSSet setWithArray:ids];
  NSPoint p = [_docView convertPoint:[sender draggingLocation] fromView:nil];
  int64_t idx = [self insertionIndexForPoint:p skippingIds:set];
  // Marker x: leading edge of the cell at idx, or content end.
  CGFloat mx = 0;
  if (idx < (int64_t)_cells.count) {
    // Skip over dragged cells when placing the marker.
    NSUInteger j = (NSUInteger)idx;
    while (j < _cells.count) {
      uint64_t tabId = (j < _tabIds.count)
          ? [_tabIds[j] unsignedLongLongValue]
          : 0;
      if (![set containsObject:@(tabId)]) {
        break;
      }
      j++;
    }
    mx = (j < _cells.count) ? _cells[j].frame.origin.x
                            : NSMaxX(_cells.lastObject.frame);
  } else if (_cells.count > 0) {
    mx = NSMaxX(_cells.lastObject.frame) + kCellGap;
  }
  _insertionMarker.frame = NSMakeRect(mx - 1, (kStripHeight - kCellHeight) / 2.0,
                                      2, kCellHeight);
  _insertionMarker.hidden = NO;
  NSEvent* e = [NSApplication sharedApplication].currentEvent;
  if (e) {
    [_scrollView autoscroll:e];
  }
  return NSDragOperationMove;
}

- (void)draggingExited:(id<NSDraggingInfo>)sender {
  (void)sender;
  _insertionMarker.hidden = YES;
}

- (void)draggingEnded:(id<NSDraggingInfo>)sender {
  (void)sender;
  _insertionMarker.hidden = YES;
  _draggedIds = nil;
}

- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)sender {
  return [self draggedTabIds:sender].count > 0;
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
  _insertionMarker.hidden = YES;
  NSArray<NSNumber*>* ids = [self draggedTabIds:sender];
  if (ids.count == 0) {
    return NO;
  }
  // Single-tab drags in this step; the first id wins.
  int64_t from = [self indexOfTabId:[ids[0] unsignedLongLongValue]];
  if (from < 0) {
    return NO;
  }
  NSPoint p = [_docView convertPoint:[sender draggingLocation] fromView:nil];
  int64_t to = [self insertionIndexForPoint:p
                                skippingIds:[NSSet setWithArray:ids]];
  tabstrip_emit(_widgetId, NA_TABSTRIP_MOVE, from, to);
  _draggedIds = nil;
  return YES;
}

@end

// --- C API --------------------------------------------------------------

void* na_tabstrip_create(uint32_t widget_id) {
  NATabStripView* view = [[NATabStripView alloc] initWithWidgetId:widget_id];
  // Wire the plus button to the newtab thunk.
  NAGenericTarget* plusTarget =
      na_target_new(widget_id, tabstrip_newtab_thunk, NULL);
  [view.actionTargets addObject:plusTarget];
  view.plusButton.target = plusTarget;
  view.plusButton.action = @selector(fire:);
  na_gui_register_view(view);
  return (__bridge void*)view;
}

void na_tabstrip_free(uint32_t widget_id, void* ptr) {
  (void)widget_id;
  NATabStripView* view = (__bridge NATabStripView*)ptr;
  if (view) {
    [view removeFromSuperview];
    na_gui_unregister_view(view);
  }
}

void na_tabstrip_set_tabs(void* ptr, const char** titles,
                           const uint64_t* ids, int count) {
  NATabStripView* view = (__bridge NATabStripView*)ptr;
  if (!view) {
    return;
  }
  NSMutableArray<NSString*>* names = [NSMutableArray array];
  NSMutableArray<NSNumber*>* idNums = [NSMutableArray array];
  for (int i = 0; i < count; i++) {
    [names addObject:titles[i] ? [NSString stringWithUTF8String:titles[i]]
                               : @""];
    [idNums addObject:@(ids ? ids[i] : 0)];
  }
  [view setTabsWithTitles:names ids:idNums];
}

void na_tabstrip_select(void* ptr, int64_t index) {
  NATabStripView* view = (__bridge NATabStripView*)ptr;
  if (view) {
    [view selectIndex:index];
  }
}

int64_t na_tabstrip_selected(void* ptr) {
  NATabStripView* view = (__bridge NATabStripView*)ptr;
  return view ? view.selectedIndex : -1;
}

int na_tabstrip_count(void* ptr) {
  NATabStripView* view = (__bridge NATabStripView*)ptr;
  return view ? (int)view.cells.count : 0;
}

const char* na_tabstrip_title(void* ptr, int index) {
  NATabStripView* view = (__bridge NATabStripView*)ptr;
  if (!view || index < 0 || (NSUInteger)index >= view.cells.count) {
    return "";
  }
  return na_gui_copy_string(view.cells[(NSUInteger)index].label.stringValue);
}

bool na_tabstrip_plus_armed(void* ptr) {
  // Regression pin: setTabs rebuilds action targets; the plus button
  // must stay wired afterwards (controls hold targets weakly).
  NATabStripView* view = (__bridge NATabStripView*)ptr;
  return view && view.plusButton.target != nil &&
         view.plusButton.action != nil;
}

void na_tabstrip_set_leading_inset(void* ptr, double points) {
  // Shifts only the tab cells right (e.g. clear of traffic lights);
  // the strip itself and the pinned `+` button do not move.
  NATabStripView* view = (__bridge NATabStripView*)ptr;
  if (view) {
    view.leadingInset = points;
    [view relayoutCells];
  }
}

void na_tabstrip_cell_frame(void* ptr, int index, double* outX,
                            double* outW) {
  NATabStripView* view = (__bridge NATabStripView*)ptr;
  if (!view || index < 0 || (NSUInteger)index >= view.cells.count) {
    return;
  }
  NSRect f = view.cells[(NSUInteger)index].frame;
  if (outX) *outX = f.origin.x;
  if (outW) *outW = f.size.width;
}

void na_tabstrip_close_frame(void* ptr, int index, double* outX,
                             double* outY, double* outW, double* outH) {
  // Close-button frame in strip coordinates. Forces layout first so a
  // zero frame here means genuinely broken constraints, not a pending
  // pass — headless has no display-driven layout otherwise.
  NATabStripView* view = (__bridge NATabStripView*)ptr;
  if (!view || index < 0 || (NSUInteger)index >= view.cells.count) {
    return;
  }
  [view layoutSubtreeIfNeeded];
  NATabStripCell* cell = view.cells[(NSUInteger)index];
  NSRect f = [cell.closeButton convertRect:cell.closeButton.bounds toView:view];
  if (outX) *outX = f.origin.x;
  if (outY) *outY = f.origin.y;
  if (outW) *outW = f.size.width;
  if (outH) *outH = f.size.height;
}

void na_tabstrip_fire(uint32_t widget_id, int kind, int64_t a, int64_t b) {
  // Headless test hook: routes straight to the Nim trampoline.
  tabstrip_emit(widget_id, kind, a, b);
}

void na_tabstrip_test_click(void* ptr, int index, bool is_close) {
  // Click simulation: drives the real control path (button target /
  // action or cell click) without AppKit event routing, so wiring
  // regressions fail headless instead of only in a live window.
  NATabStripView* view = (__bridge NATabStripView*)ptr;
  if (!view || index < 0 || (NSUInteger)index >= view.cells.count) {
    return;
  }
  NATabStripCell* cell = view.cells[(NSUInteger)index];
  if (is_close) {
    [cell.closeButton performClick:nil];
  } else {
    [view cellClicked:cell];
  }
}

// Hit-test seam: which cell (if any) owns a point in strip coordinates.
// Returns the cell index, -10 for a close button, -11 for the `+`
// button, -2 for any other view in the subtree, -1 for nothing.
int64_t na_tabstrip_hit_test(void* ptr, double x, double y) {
  NATabStripView* view = (__bridge NATabStripView*)ptr;
  if (!view) {
    return -1;
  }
  [view layoutSubtreeIfNeeded];
  NSView* hit = [view hitTest:NSMakePoint(x, y)];
  if (!hit) {
    return -1;
  }
  NSView* cur = hit;
  while (cur && cur != (NSView*)view) {
    if ([cur isKindOfClass:[NATabStripCell class]]) {
      NATabStripCell* cell = (NATabStripCell*)cur;
      if (hit == cell.closeButton) {
        return -10;
      }
      return cell.cellIndex;
    }
    if (cur == view.plusButton) {
      return -11;
    }
    cur = cur.superview;
  }
  return -2;
}

int na_tabstrip_mousedown_count(void) {
  return g_cell_mousedown_count;
}

void na_tabstrip_mousedown_reset(void) {
  g_cell_mousedown_count = 0;
}

// Self-click: posts a real down+up pair at a strip point through the
// NSApp queue, exercising the full live path (hit test, drag-region
// arbitration, control tracking). Used by the app's own diagnostics.
void na_tabstrip_test_real_click(void* ptr, double x, double y) {
  NATabStripView* view = (__bridge NATabStripView*)ptr;
  if (!view || !view.window) {
    return;
  }
  NSWindow* win = view.window;
  NSPoint wp = [view convertPoint:NSMakePoint(x, y) toView:nil];
  NSTimeInterval t = [NSProcessInfo processInfo].systemUptime;
  NSEvent* down = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown
                                     location:wp
                                modifierFlags:0
                                    timestamp:t
                                 windowNumber:win.windowNumber
                                      context:nil
                                  eventNumber:100
                                   clickCount:1
                                     pressure:1.0];
  NSEvent* up = [NSEvent mouseEventWithType:NSEventTypeLeftMouseUp
                                   location:wp
                              modifierFlags:0
                                  timestamp:t + 0.05
                               windowNumber:win.windowNumber
                                    context:nil
                                eventNumber:101
                                 clickCount:1
                                   pressure:0.0];
  [NSApp postEvent:down atStart:NO];
  [NSApp postEvent:up atStart:NO];
}

// Full press path: routes a synthetic mouseDown through the window's
// real sendEvent: (drag-region arbitration included), without entering
// any control tracking loop. Safe to call directly; no runloop needed.
void na_tabstrip_test_send_down(void* ptr, double x, double y) {
  NATabStripView* view = (__bridge NATabStripView*)ptr;
  if (!view || !view.window) {
    return;
  }
  NSWindow* win = view.window;
  NSPoint wp = [view convertPoint:NSMakePoint(x, y) toView:nil];
  NSEvent* down = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown
                                     location:wp
                                modifierFlags:0
                                    timestamp:[NSProcessInfo processInfo].systemUptime
                                 windowNumber:win.windowNumber
                                      context:nil
                                  eventNumber:1
                                   clickCount:1
                                     pressure:1.0];
  [win sendEvent:down];
}

static void tabstrip_describe(NSView* v, int depth, NSMutableString* out) {
  for (int i = 0; i < depth; i++) {
    [out appendString:@"  "];
  }
  [out appendFormat:@"%@ %@ hidden=%d\n", NSStringFromClass([v class]),
                    NSStringFromRect(v.frame), v.hidden];
  for (NSView* sub in [v subviews]) {
    tabstrip_describe(sub, depth + 1, out);
  }
}

const char* na_tabstrip_debug_tree(void* ptr) {
  static char buf[8192];
  buf[0] = '\0';
  NATabStripView* view = (__bridge NATabStripView*)ptr;
  if (!view) {
    return buf;
  }
  [view layoutSubtreeIfNeeded];
  NSMutableString* s = [NSMutableString string];
  tabstrip_describe(view, 0, s);
  strncpy(buf, [s UTF8String] ?: "", sizeof(buf) - 1);
  buf[sizeof(buf) - 1] = '\0';
  return buf;
}

// Window-level hit test: which view owns a strip point once the whole
// window (theme frame, titlebar, content) is in the loop. Answers the
// hidden-titlebar question: does the drag region eat clicks that hit
// fine inside the strip subtree?
const char* na_tabstrip_window_hit_class(void* ptr, double x, double y) {
  static char buf[512];
  buf[0] = '\0';
  NATabStripView* view = (__bridge NATabStripView*)ptr;
  if (!view || !view.window) {
    return buf;
  }
  NSPoint wp = [view convertPoint:NSMakePoint(x, y) toView:nil];
  NSView* root = view.window.contentView.superview;
  if (!root) {
    root = view.window.contentView;
  }
  NSView* hit = [root hitTest:wp];
  NSMutableString* chain = [NSMutableString string];
  NSView* cur = hit;
  int inStrip = 0;
  while (cur && cur != root) {
    if (cur == (NSView*)view) {
      inStrip = 1;
    }
    [chain appendFormat:@"%@/", NSStringFromClass([cur class])];
    cur = cur.superview;
  }
  if (!hit) {
    [chain appendString:@"(nil)/"];
  }
  snprintf(buf, sizeof(buf), "inStrip=%d %s", inStrip,
           [chain UTF8String] ?: "");
  return buf;
}
