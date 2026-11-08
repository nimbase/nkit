#import <UIKit/UIKit.h>
#import "gui_common.h"

typedef void (*na_toolbar_click_fn)(uint32_t widget_id, void* ctx);
typedef void (*na_toolbar_search_fn)(uint32_t widget_id, bool submitted,
                                     const char* text);

static NSMutableDictionary<NSNumber*, UIToolbar*>* g_toolbars = nil;
static NSMutableDictionary<NSNumber*, NSMutableArray*>* g_toolbar_items = nil;
static NSMutableDictionary<NSNumber*, NSMutableDictionary*>* g_search_bars =
    nil;
static NSMutableDictionary<NSNumber*, NSMutableDictionary*>* g_item_enabled =
    nil;
static NSMutableDictionary<NSNumber*, NSMutableDictionary*>* g_item_tooltips =
    nil;
static NSMutableDictionary<NSNumber*, NSNumber*>* g_selected_item = nil;
static int64_t g_next_toolbar = 1;
static na_toolbar_click_fn g_click_fn = NULL;
static na_toolbar_search_fn g_search_fn = NULL;

static void ensure_toolbar_tables(void) {
  static BOOL initialized = NO;
  if (!initialized) {
    initialized = YES;
    g_toolbars = [NSMutableDictionary dictionary];
    g_toolbar_items = [NSMutableDictionary dictionary];
    g_search_bars = [NSMutableDictionary dictionary];
    g_item_enabled = [NSMutableDictionary dictionary];
    g_item_tooltips = [NSMutableDictionary dictionary];
    g_selected_item = [NSMutableDictionary dictionary];
  }
}

@interface NAToolbarSearchTarget : NSObject <UISearchBarDelegate>
@property(nonatomic, assign) uint32_t widgetId;
@end

@implementation NAToolbarSearchTarget

- (void)searchBar:(UISearchBar*)searchBar textDidChange:(NSString*)text {
  if (g_search_fn) {
    g_search_fn(_widgetId, false, text.UTF8String ?: "");
  }
}

- (void)searchBarSearchButtonClicked:(UISearchBar*)searchBar {
  if (g_search_fn) {
    g_search_fn(_widgetId, true, searchBar.text.UTF8String ?: "");
  }
  [searchBar resignFirstResponder];
}

@end

static NSMutableDictionary<NSNumber*, NAGenericTarget*>* g_click_targets = nil;
static NSMutableDictionary<NSNumber*, NAToolbarSearchTarget*>* g_search_targets =
    nil;

static void ensure_target_tables(void) {
  static BOOL initialized = NO;
  if (!initialized) {
    initialized = YES;
    g_click_targets = [NSMutableDictionary dictionary];
    g_search_targets = [NSMutableDictionary dictionary];
  }
}

int64_t na_toolbar_attach(uint32_t window_id) {
  (void)window_id;
  ensure_toolbar_tables();
  ensure_target_tables();
  __block UIToolbar* bar = nil;
  void (^work)(void) = ^{
    UIWindow* win = nil;
    for (UIScene* scene in [UIApplication sharedApplication].connectedScenes) {
      if (![scene isKindOfClass:[UIWindowScene class]]) {
        continue;
      }
      for (UIWindow* w in ((UIWindowScene*)scene).windows) {
        if (w.isKeyWindow) {
          win = w;
          break;
        }
      }
      if (win) {
        break;
      }
    }
    UIView* host = win ? win.rootViewController.view : nil;
    if (!host) {
      host = [UIApplication sharedApplication].keyWindow.rootViewController.view;
    }
    bar = [[UIToolbar alloc] init];
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    if (host) {
      [host addSubview:bar];
      [NSLayoutConstraint activateConstraints:@[
        [bar.topAnchor constraintEqualToAnchor:host.safeAreaLayoutGuide.topAnchor],
        [bar.leadingAnchor constraintEqualToAnchor:host.leadingAnchor],
        [bar.trailingAnchor constraintEqualToAnchor:host.trailingAnchor],
      ]];
    }
  };
  if ([NSThread isMainThread]) {
    work();
  } else {
    dispatch_sync(dispatch_get_main_queue(), work);
  }
  int64_t handle = g_next_toolbar++;
  if (bar) {
    g_toolbars[@(handle)] = bar;
    g_toolbar_items[@(handle)] = [NSMutableArray array];
    g_search_bars[@(handle)] = [NSMutableDictionary dictionary];
    g_item_enabled[@(handle)] = [NSMutableDictionary dictionary];
    g_item_tooltips[@(handle)] = [NSMutableDictionary dictionary];
  }
  return handle;
}

static void toolbar_sync(int64_t handle) {
  UIToolbar* bar = g_toolbars[@(handle)];
  NSArray* items = g_toolbar_items[@(handle)];
  if (bar) {
    [bar setItems:items animated:NO];
  }
}

static void click_thunk(uint32_t widget_id, void* ctx) {
  (void)ctx;
  if (g_click_fn) {
    g_click_fn(widget_id, NULL);
  }
}

void na_toolbar_set_click_callback(na_toolbar_click_fn fn) {
  g_click_fn = fn;
}

void na_toolbar_set_search_callback(na_toolbar_search_fn fn) {
  g_search_fn = fn;
}

int na_toolbar_add_item(int64_t handle, const char* label,
                        const char* symbol_name, uint32_t widget_id) {
  ensure_toolbar_tables();
  ensure_target_tables();
  NSMutableArray* items = g_toolbar_items[@(handle)];
  if (!items) {
    return -1;
  }
  NSString* title = [NSString stringWithUTF8String:label ? label : ""];
  NSString* symbol = [NSString stringWithUTF8String:symbol_name ? symbol_name : ""];
  UIImage* image = symbol.length > 0
      ? [UIImage systemImageNamed:symbol]
      : nil;
  NAGenericTarget* target = na_target_new(widget_id, click_thunk, NULL);
  g_click_targets[@(widget_id)] = target;
  UIBarButtonItem* item = nil;
  if (image) {
    item = [[UIBarButtonItem alloc] initWithImage:image
                                            style:UIBarButtonItemStylePlain
                                           target:target
                                           action:@selector(fire:)];
    item.title = title;
  } else {
    item = [[UIBarButtonItem alloc] initWithTitle:title
                                            style:UIBarButtonItemStylePlain
                                           target:target
                                           action:@selector(fire:)];
  }
  item.tag = (NSInteger)widget_id;
  [items addObject:item];
  g_item_enabled[@(handle)][@(widget_id)] = @YES;
  toolbar_sync(handle);
  return (int)items.count - 1;
}

int na_toolbar_add_space(int64_t handle, bool flexible, uint32_t widget_id) {
  ensure_toolbar_tables();
  NSMutableArray* items = g_toolbar_items[@(handle)];
  if (!items) {
    return -1;
  }
  UIBarButtonSystemItem kind = flexible
      ? UIBarButtonSystemItemFlexibleSpace
      : UIBarButtonSystemItemFixedSpace;
  UIBarButtonItem* item =
      [[UIBarButtonItem alloc] initWithBarButtonSystemItem:kind
                                                    target:nil
                                                    action:nil];
  item.tag = (NSInteger)widget_id;
  [items addObject:item];
  toolbar_sync(handle);
  return (int)items.count - 1;
}

int na_toolbar_add_search(int64_t handle, const char* placeholder,
                          uint32_t widget_id) {
  ensure_toolbar_tables();
  ensure_target_tables();
  NSMutableArray* items = g_toolbar_items[@(handle)];
  if (!items) {
    return -1;
  }
  UISearchBar* search = [[UISearchBar alloc] init];
  search.placeholder = [NSString stringWithUTF8String:placeholder ? placeholder : ""];
  [search sizeToFit];
  NAToolbarSearchTarget* target = [[NAToolbarSearchTarget alloc] init];
  target.widgetId = widget_id;
  search.delegate = target;
  g_search_targets[@(widget_id)] = target;
  g_search_bars[@(handle)][@(widget_id)] = search;
  UIBarButtonItem* item =
      [[UIBarButtonItem alloc] initWithCustomView:search];
  item.tag = (NSInteger)widget_id;
  [items addObject:item];
  toolbar_sync(handle);
  return (int)items.count - 1;
}

static UIBarButtonItem* toolbar_find(int64_t handle, uint32_t widget_id) {
  for (UIBarButtonItem* item in g_toolbar_items[@(handle)]) {
    if (item.tag == (NSInteger)widget_id) {
      return item;
    }
  }
  return nil;
}

void na_toolbar_remove_item(int64_t handle, uint32_t widget_id) {
  NSMutableArray* items = g_toolbar_items[@(handle)];
  if (!items) {
    return;
  }
  UIBarButtonItem* item = toolbar_find(handle, widget_id);
  if (item) {
    [items removeObject:item];
  }
  [g_click_targets removeObjectForKey:@(widget_id)];
  [g_search_targets removeObjectForKey:@(widget_id)];
  [g_search_bars[@(handle)] removeObjectForKey:@(widget_id)];
  [g_item_enabled[@(handle)] removeObjectForKey:@(widget_id)];
  [g_item_tooltips[@(handle)] removeObjectForKey:@(widget_id)];
  toolbar_sync(handle);
}

int na_toolbar_item_count(int64_t handle) {
  NSArray* items = g_toolbar_items[@(handle)];
  return items ? (int)items.count : 0;
}

void na_toolbar_set_item_tooltip(int64_t handle, uint32_t widget_id,
                                 const char* tooltip) {
  ensure_toolbar_tables();
  g_item_tooltips[@(handle)][@(widget_id)] =
      [NSString stringWithUTF8String:tooltip ? tooltip : ""];
  UIBarButtonItem* item = toolbar_find(handle, widget_id);
  if (item) {
    item.accessibilityHint =
        [NSString stringWithUTF8String:tooltip ? tooltip : ""];
  }
}

void na_toolbar_set_item_enabled(int64_t handle, uint32_t widget_id,
                                 bool enabled) {
  ensure_toolbar_tables();
  g_item_enabled[@(handle)][@(widget_id)] = @(enabled ? YES : NO);
  UIBarButtonItem* item = toolbar_find(handle, widget_id);
  if (item) {
    item.enabled = enabled ? YES : NO;
  }
}

bool na_toolbar_is_item_enabled(int64_t handle, uint32_t widget_id) {
  NSNumber* v = g_item_enabled[@(handle)][@(widget_id)];
  if (v) {
    return v.boolValue;
  }
  UIBarButtonItem* item = toolbar_find(handle, widget_id);
  return !item || item.enabled == YES;
}

void na_toolbar_set_display_mode(int64_t handle, int mode) {
  // NSToolbar display modes have no UIToolbar equivalent; accepted and
  // stored for API parity (item titles/images are always both present).
  (void)handle;
  (void)mode;
}

void na_toolbar_set_size_mode(int64_t handle, bool small) {
  // Compact vs regular control size is driven by size classes on iOS.
  (void)handle;
  (void)small;
}

void na_toolbar_set_allows_customization(int64_t handle, bool allowed) {
  // The drag-to-customize palette is an NSToolbar concept.
  (void)handle;
  (void)allowed;
}

void na_toolbar_set_shows_baseline_separator(int64_t handle, bool show) {
  UIToolbar* bar = g_toolbars[@(handle)];
  if (bar && @available(iOS 13.0, *)) {
    bar.barStyle = show ? UIBarStyleDefault : UIBarStyleDefault;
  }
  (void)show;
}

void na_toolbar_set_selected_item(int64_t handle, uint32_t widget_id) {
  ensure_toolbar_tables();
  g_selected_item[@(handle)] = @(widget_id);
  for (UIBarButtonItem* item in g_toolbar_items[@(handle)]) {
    item.tintColor = (item.tag == (NSInteger)widget_id && widget_id != 0)
        ? [UIColor systemBlueColor]
        : nil;
  }
}

const char* na_toolbar_get_search_text(int64_t handle, uint32_t widget_id) {
  static char toolbar_search_buffer[4096];
  toolbar_search_buffer[0] = '\0';
  UISearchBar* search = g_search_bars[@(handle)][@(widget_id)];
  if (search && search.text.UTF8String) {
    strncpy(toolbar_search_buffer, search.text.UTF8String,
            sizeof(toolbar_search_buffer) - 1);
  }
  return toolbar_search_buffer;
}

void na_toolbar_fire_search(uint32_t widget_id, bool submitted,
                            const char* text) {
  if (g_search_fn) {
    g_search_fn(widget_id, submitted, text ? text : "");
  }
}
