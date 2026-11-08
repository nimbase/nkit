#import <UIKit/UIKit.h>
#import "gui_common.h"

typedef void (*na_hover_event_fn)(uint32_t widget_id, void* ctx);

static na_hover_event_fn g_hover_fn = NULL;
static void* g_hover_ctx = NULL;

static NSMutableDictionary<NSNumber*, NAGenericTarget*>* g_hover_targets = nil;

static void ensure_hover_tables(void) {
  static BOOL initialized = NO;
  if (!initialized) {
    initialized = YES;
    g_hover_targets = [NSMutableDictionary dictionary];
  }
}

static void hover_action_thunk(uint32_t widget_id, void* ctx) {
  (void)ctx;
  if (g_hover_fn) {
    g_hover_fn(widget_id, g_hover_ctx);
  }
}

void na_hover_set_event_callback(na_hover_event_fn fn, void* ctx) {
  g_hover_fn = fn;
  g_hover_ctx = ctx;
}

@interface NAHoverView : UIView
@property(nonatomic, assign) BOOL hoverHighlighted;
@property(nonatomic, assign) BOOL selectedState;
- (void)refreshBackground;
@end

@implementation NAHoverView

- (void)refreshBackground {
  UIColor* accent = self.tintColor ?: [UIColor systemBlueColor];
  UIColor* color = nil;
  if (_selectedState || _hoverHighlighted) {
    CGFloat alpha = (_selectedState && !_hoverHighlighted) ? 0.85 : 0.35;
    color = [accent colorWithAlphaComponent:alpha];
  }
  self.backgroundColor = color;
}

- (void)hoverChanged:(UIHoverGestureRecognizer*)recognizer API_AVAILABLE(ios(13.4)) {
  switch (recognizer.state) {
    case UIGestureRecognizerStateBegan:
    case UIGestureRecognizerStateChanged:
      _hoverHighlighted = YES;
      break;
    default:
      _hoverHighlighted = NO;
      break;
  }
  [self refreshBackground];
}

@end

void* na_hover_view_create(uint32_t widget_id) {
  ensure_hover_tables();
  NAHoverView* view = [[NAHoverView alloc] initWithFrame:CGRectMake(0, 0, 200, 32)];
  view.layer.cornerRadius = 6.0;
  view.layer.masksToBounds = YES;

  NAGenericTarget* target = na_target_new(widget_id, hover_action_thunk, NULL);
  g_hover_targets[@(widget_id)] = target;

  UITapGestureRecognizer* tap =
      [[UITapGestureRecognizer alloc] initWithTarget:target
                                              action:@selector(fire:)];
  [view addGestureRecognizer:tap];
  if (@available(iOS 13.4, *)) {
    UIHoverGestureRecognizer* hover =
        [[UIHoverGestureRecognizer alloc] initWithTarget:view
                                                  action:@selector(hoverChanged:)];
    [view addGestureRecognizer:hover];
  }

  na_gui_register_view(view);
  return (__bridge_retained void*)view;
}

void na_hover_view_free(uint32_t widget_id, void* ptr) {
  ensure_hover_tables();
  NAHoverView* view = (__bridge_transfer NAHoverView*)ptr;
  if (view) {
    [view removeFromSuperview];
    na_gui_unregister_view(view);
  }
  [g_hover_targets removeObjectForKey:@(widget_id)];
}

void na_hover_view_fire(uint32_t widget_id) {
  ensure_hover_tables();
  NAGenericTarget* target = g_hover_targets[@(widget_id)];
  if (target) {
    [target fire:nil];
  }
}

void na_hover_view_set_selected(void* ptr, bool selected) {
  NAHoverView* view = (__bridge NAHoverView*)ptr;
  if (view) {
    view.selectedState = selected ? YES : NO;
    [view refreshBackground];
  }
}

bool na_hover_view_is_selected(void* ptr) {
  NAHoverView* view = (__bridge NAHoverView*)ptr;
  return view && view.selectedState == YES;
}
