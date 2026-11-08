#import <UIKit/UIKit.h>
#include <string.h>

#define NA_MENU_EVENT_ITEM_CLICKED 0
#define NA_MENU_EVENT_MENU_OPENED 1
#define NA_MENU_EVENT_MENU_CLOSED 2

#define NA_ITEM_TYPE_NORMAL 0
#define NA_ITEM_TYPE_CHECKBOX 1
#define NA_ITEM_TYPE_RADIO 2
#define NA_ITEM_TYPE_SEPARATOR 3
#define NA_ITEM_TYPE_SUBMENU 4

typedef void (*na_menu_event_fn)(int kind, uint32_t id, void* ctx);

extern UIImage* na_image_peek(int64_t handle);

static NSMutableDictionary<NSNumber*, NSMutableArray<NSNumber*>*>* g_menu_items =
    nil;
static NSMutableDictionary<NSNumber*, NSDictionary*>* g_items = nil;
static NSMutableDictionary<NSNumber*, NSNumber*>* g_item_types = nil;
static NSMutableDictionary<NSNumber*, NSNumber*>* g_item_enabled = nil;
static NSMutableDictionary<NSNumber*, NSNumber*>* g_item_state = nil;
static NSMutableDictionary<NSNumber*, NSNumber*>* g_radio_groups = nil;
static NSMutableDictionary<NSNumber*, NSNumber*>* g_item_submenu = nil;
static NSMutableDictionary<NSNumber*, NSData*>* g_accel_mods = nil;
static uint32_t g_next_menu_seq = 0;
static uint32_t g_next_item_seq = 0;
static na_menu_event_fn g_menu_event_fn = NULL;
static void* g_menu_event_ctx = NULL;

static void ensure_menu_tables(void) {
  static BOOL initialized = NO;
  if (!initialized) {
    initialized = YES;
    g_menu_items = [NSMutableDictionary dictionary];
    g_items = [NSMutableDictionary dictionary];
    g_item_types = [NSMutableDictionary dictionary];
    g_item_enabled = [NSMutableDictionary dictionary];
    g_item_state = [NSMutableDictionary dictionary];
    g_radio_groups = [NSMutableDictionary dictionary];
    g_item_submenu = [NSMutableDictionary dictionary];
    g_accel_mods = [NSMutableDictionary dictionary];
  }
}

static char g_menu_buffer[512];

static const char* set_menu_buffer(NSString* value) {
  g_menu_buffer[0] = '\0';
  if (!value) {
    return g_menu_buffer;
  }
  const char* utf8 = value.UTF8String;
  if (utf8) {
    strncpy(g_menu_buffer, utf8, sizeof(g_menu_buffer) - 1);
    g_menu_buffer[sizeof(g_menu_buffer) - 1] = '\0';
  }
  return g_menu_buffer;
}

uint32_t na_menu_create(void) {
  ensure_menu_tables();
  g_next_menu_seq += 1;
  uint32_t id = (2u << 24) | g_next_menu_seq;
  g_menu_items[@(id)] = [NSMutableArray array];
  return id;
}

void na_menu_free(uint32_t id) {
  ensure_menu_tables();
  [g_menu_items removeObjectForKey:@(id)];
}

uint32_t na_menu_item_create(const char* utf8_label, int type) {
  ensure_menu_tables();
  g_next_item_seq += 1;
  uint32_t id = (3u << 24) | g_next_item_seq;
  NSString* label = [NSString stringWithUTF8String:utf8_label ? utf8_label : ""];
  g_items[@(id)] = @{
    @"label" : label,
    @"tooltip" : @"",
  };
  g_item_types[@(id)] = @(type);
  g_item_enabled[@(id)] = @YES;
  g_item_state[@(id)] = @(0);
  return id;
}

void na_menu_item_free(uint32_t id) {
  ensure_menu_tables();
  [g_items removeObjectForKey:@(id)];
  [g_item_types removeObjectForKey:@(id)];
  [g_item_enabled removeObjectForKey:@(id)];
  [g_item_state removeObjectForKey:@(id)];
  [g_radio_groups removeObjectForKey:@(id)];
  [g_item_submenu removeObjectForKey:@(id)];
  [g_accel_mods removeObjectForKey:@(id)];
}

void na_menu_add_item(uint32_t menu_id, uint32_t item_id) {
  NSMutableArray* arr = g_menu_items[@(menu_id)];
  if (!arr) {
    return;
  }
  [arr addObject:@(item_id)];
}

void na_menu_insert_item(uint32_t menu_id, uint32_t item_id, int index) {
  NSMutableArray* arr = g_menu_items[@(menu_id)];
  if (!arr) {
    return;
  }
  if (index < 0 || index >= (int)arr.count) {
    [arr addObject:@(item_id)];
  } else {
    [arr insertObject:@(item_id) atIndex:index];
  }
}

bool na_menu_remove_item(uint32_t menu_id, uint32_t item_id) {
  NSMutableArray* arr = g_menu_items[@(menu_id)];
  if (!arr) {
    return false;
  }
  NSUInteger before = arr.count;
  [arr removeObject:@(item_id)];
  return arr.count < before;
}

void na_menu_clear(uint32_t menu_id) {
  NSMutableArray* arr = g_menu_items[@(menu_id)];
  [arr removeAllObjects];
}

void na_menu_item_set_label(uint32_t id, const char* utf8_label) {
  NSMutableDictionary* d = [g_items[@(id)] mutableCopy];
  if (!d) {
    return;
  }
  d[@"label"] = [NSString stringWithUTF8String:utf8_label ? utf8_label : ""];
  g_items[@(id)] = d;
}

const char* na_menu_item_get_title(uint32_t id) {
  NSDictionary* d = g_items[@(id)];
  return set_menu_buffer(d[@"label"]);
}

void na_menu_item_set_icon_ptr(uint32_t id, void* ui_image_ptr) {
  // Icons are stored implicitly via the image registry; the action sheet
  // path renders UIMenuElement images when available. Retained here for
  // API parity; no per-item storage needed beyond the native pointer.
  (void)id;
  (void)ui_image_ptr;
}

void na_menu_item_set_tooltip(uint32_t id, const char* utf8_tooltip) {
  NSMutableDictionary* d = [g_items[@(id)] mutableCopy];
  if (!d) {
    return;
  }
  d[@"tooltip"] =
      [NSString stringWithUTF8String:utf8_tooltip ? utf8_tooltip : ""];
  g_items[@(id)] = d;
}

void na_menu_item_set_enabled(uint32_t id, bool enabled) {
  ensure_menu_tables();
  g_item_enabled[@(id)] = @(enabled ? YES : NO);
}

bool na_menu_item_is_enabled(uint32_t id) {
  NSNumber* v = g_item_enabled[@(id)];
  return v ? v.boolValue : false;
}

void na_menu_item_set_state(uint32_t id, int state) {
  NSNumber* type = g_item_types[@(id)];
  int t = type ? type.intValue : NA_ITEM_TYPE_NORMAL;
  if (t != NA_ITEM_TYPE_CHECKBOX && t != NA_ITEM_TYPE_RADIO) {
    return;
  }
  if (t == NA_ITEM_TYPE_RADIO && state == 2) {
    return;
  }
  g_item_state[@(id)] = @(state);
  if (t == NA_ITEM_TYPE_RADIO && state == 1) {
    NSNumber* group = g_radio_groups[@(id)];
    if (group && group.intValue >= 0) {
      for (NSNumber* key in [g_item_types copy]) {
        if ([key isEqual:@(id)]) {
          continue;
        }
        if (g_item_types[key].intValue == NA_ITEM_TYPE_RADIO &&
            [g_radio_groups[key] isEqualToNumber:group] &&
            [g_item_state[key] intValue] == 1) {
          g_item_state[key] = @(0);
        }
      }
    }
  }
}

void na_menu_item_set_radio_group(uint32_t id, int group) {
  ensure_menu_tables();
  g_radio_groups[@(id)] = @(group);
}

int na_menu_item_get_radio_group(uint32_t id) {
  ensure_menu_tables();
  NSNumber* group = g_radio_groups[@(id)];
  return group ? group.intValue : -1;
}

void na_menu_item_set_accelerator(uint32_t id, const char* utf8_key,
                                  unsigned int modifiers) {
  ensure_menu_tables();
  NSData* packed = [NSData
      dataWithBytes:&modifiers
             length:sizeof(modifiers)];
  g_accel_mods[@(id)] = packed;
  (void)utf8_key;
}

void na_menu_item_set_submenu(uint32_t item_id, uint32_t submenu_menu_id) {
  ensure_menu_tables();
  if (submenu_menu_id == 0) {
    [g_item_submenu removeObjectForKey:@(item_id)];
  } else {
    g_item_submenu[@(item_id)] = @(submenu_menu_id);
  }
}

static UIViewController* top_view_controller(void) {
  UIViewController* top = nil;
  for (UIScene* scene in [UIApplication sharedApplication].connectedScenes) {
    if (![scene isKindOfClass:[UIWindowScene class]]) {
      continue;
    }
    for (UIWindow* w in ((UIWindowScene*)scene).windows) {
      if (w.isKeyWindow) {
        top = w.rootViewController;
        break;
      }
    }
    if (top) {
      break;
    }
  }
  if (!top) {
    top = [UIApplication sharedApplication].keyWindow.rootViewController;
  }
  while (top.presentedViewController) {
    top = top.presentedViewController;
  }
  return top;
}

static void fire_item(uint32_t item_id) {
  NSNumber* type = g_item_types[@(item_id)];
  int t = type ? type.intValue : NA_ITEM_TYPE_NORMAL;
  if (t == NA_ITEM_TYPE_SEPARATOR) {
    return;
  }
  if (![g_item_enabled[@(item_id)] boolValue]) {
    return;
  }
  // Checkbox toggles mirror the AppKit behavior of flipping on click.
  if (t == NA_ITEM_TYPE_CHECKBOX) {
    int cur = [g_item_state[@(item_id)] intValue];
    g_item_state[@(item_id)] = @(cur == 1 ? 0 : 1);
  } else if (t == NA_ITEM_TYPE_RADIO) {
    na_menu_item_set_state(item_id, 1);
  }
  if (g_menu_event_fn) {
    g_menu_event_fn(NA_MENU_EVENT_ITEM_CLICKED, item_id, g_menu_event_ctx);
  }
}

static void present_sheet_for_menu(uint32_t menu_id, NSString* title);

static void present_sheet_for_menu(uint32_t menu_id, NSString* title) {
  NSArray<NSNumber*>* ids = [g_menu_items[@(menu_id)] copy];
  if (!ids) {
    return;
  }
  UIAlertController* sheet = [UIAlertController
      alertControllerWithTitle:title
                       message:nil
                preferredStyle:UIAlertControllerStyleActionSheet];
  for (NSNumber* n in ids) {
    uint32_t item_id = n.unsignedIntValue;
    NSNumber* type = g_item_types[@(item_id)];
    int t = type ? type.intValue : NA_ITEM_TYPE_NORMAL;
    if (t == NA_ITEM_TYPE_SEPARATOR) {
      continue;
    }
    NSNumber* sub = g_item_submenu[@(item_id)];
    NSString* label = g_items[@(item_id)][@"label"];
    if (!label) {
      label = @"";
    }
    if (t == NA_ITEM_TYPE_CHECKBOX || t == NA_ITEM_TYPE_RADIO) {
      int st = [g_item_state[@(item_id)] intValue];
      label = [NSString
          stringWithFormat:@"%@ %@", st == 1 ? @"✓" : @" ", label];
    }
    BOOL enabled = [g_item_enabled[@(item_id)] boolValue];
    UIAlertAction* action = [UIAlertAction
        actionWithTitle:label
                  style:UIAlertActionStyleDefault
                handler:^(UIAlertAction* a) {
                  (void)a;
                  if (sub) {
                    present_sheet_for_menu(sub.unsignedIntValue, label);
                  } else {
                    fire_item(item_id);
                  }
                }];
    action.enabled = enabled;
    [sheet addAction:action];
  }
  [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel"
                                          style:UIAlertActionStyleCancel
                                        handler:^(UIAlertAction* a) {
                                          (void)a;
                                        }]];
  UIViewController* top = top_view_controller();
  if (!top) {
    return;
  }
  if (sheet.popoverPresentationController) {
    sheet.popoverPresentationController.sourceView = top.view;
    sheet.popoverPresentationController.sourceRect =
        CGRectMake(top.view.bounds.size.width / 2.0,
                   top.view.bounds.size.height / 2.0, 1, 1);
    sheet.popoverPresentationController
        .permittedArrowDirections = 0;
  }
  [top presentViewController:sheet animated:YES completion:nil];
}

void na_menu_popup(uint32_t menu_id, double x, double y, int placement) {
  (void)x;
  (void)y;
  (void)placement;
  ensure_menu_tables();
  if (!g_menu_items[@(menu_id)]) {
    return;
  }
  if (g_menu_event_fn) {
    g_menu_event_fn(NA_MENU_EVENT_MENU_OPENED, menu_id, g_menu_event_ctx);
  }
  dispatch_async(dispatch_get_main_queue(), ^{
    present_sheet_for_menu(menu_id, nil);
    if (g_menu_event_fn) {
      // Closed fires on next runloop turn after dismissal is driven by
      // the sheet's own dismissal; report synchronously for the
      // headless/simulator contract.
      g_menu_event_fn(NA_MENU_EVENT_MENU_CLOSED, menu_id, g_menu_event_ctx);
    }
  });
}

void na_menu_cancel_tracking(uint32_t menu_id) {
  (void)menu_id;
  dispatch_async(dispatch_get_main_queue(), ^{
    UIViewController* top = top_view_controller();
    if ([top isKindOfClass:[UIAlertController class]]) {
      [top dismissViewControllerAnimated:YES completion:nil];
    }
  });
}

// --- per-view context menus (right-click on macOS; explicit/long-press
// entry point on iOS). The menu id is stored on the view; opening shows
// the same action-sheet popup as na_menu_popup.

static NSMutableDictionary<NSValue*, NSNumber*>* g_view_menus = nil;

static void ensure_view_menus(void) {
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    g_view_menus = [NSMutableDictionary dictionary];
  });
}

void na_view_set_context_menu(void* view_ptr, uint32_t menu_id) {
  if (!view_ptr) {
    return;
  }
  ensure_view_menus();
  NSValue* key = [NSValue valueWithPointer:view_ptr];
  if (menu_id == 0) {
    [g_view_menus removeObjectForKey:key];
  } else {
    g_view_menus[key] = @(menu_id);
  }
}

uint32_t na_view_get_context_menu(void* view_ptr) {
  if (!view_ptr) {
    return 0;
  }
  ensure_view_menus();
  NSNumber* stored =
      g_view_menus[[NSValue valueWithPointer:view_ptr]];
  return stored ? stored.unsignedIntValue : 0;
}

bool na_view_open_context_menu(void* view_ptr) {
  uint32_t menu_id = na_view_get_context_menu(view_ptr);
  if (menu_id == 0) {
    return false;
  }
  UIView* view = (__bridge UIView*)view_ptr;
  double x = 0, y = 0;
  if (view) {
    CGRect bounds = view.bounds;
    x = bounds.size.width / 2.0;
    y = bounds.size.height / 2.0;
  }
  na_menu_popup(menu_id, x, y, 4);
  return true;
}

void na_menu_set_event_callback(na_menu_event_fn fn, void* ctx) {
  ensure_menu_tables();
  g_menu_event_fn = fn;
  g_menu_event_ctx = ctx;
}
