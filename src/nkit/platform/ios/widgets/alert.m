#import <UIKit/UIKit.h>
#include <string.h>
#include <stdlib.h>

// UIAlertController-backed alerts + simple message dialogs, mirroring the
// macOS na_alert_*/na_dialog_* contracts. Presentation is synchronous from
// the caller's view: the controller is presented on the main thread and
// the current run loop is spun until a button fires or stop is requested.

typedef void (*na_alert_click_fn)(int64_t handle, uint32_t widget_id,
                                  void* ctx);

static NSMutableDictionary<NSNumber*, UIAlertController*>* g_alerts = nil;
static NSMutableDictionary<NSNumber*, NSMutableArray<NSNumber*>*>* g_alert_button_ids =
    nil;
static NSMutableDictionary<NSNumber*, NSMutableArray<NSString*>*>* g_alert_button_labels =
    nil;
static NSMutableDictionary<NSNumber*, NSNumber*>* g_alert_done = nil;
static NSMutableDictionary<NSNumber*, NSNumber*>* g_alert_ordinal = nil;
static na_alert_click_fn g_alert_click_fn = NULL;
static int64_t g_next_alert_handle = 1;

// --- simple dialog tables (na_dialog_*) ---

static NSMutableDictionary<NSNumber*, UIAlertController*>* g_dialogs = nil;
static NSMutableDictionary<NSNumber*, NSNumber*>* g_dialog_open = nil;
static int64_t g_next_dialog_handle = 1;

static void ensure_tables(void) {
  static BOOL initialized = NO;
  if (!initialized) {
    initialized = YES;
    g_alerts = [NSMutableDictionary dictionary];
    g_alert_button_ids = [NSMutableDictionary dictionary];
    g_alert_button_labels = [NSMutableDictionary dictionary];
    g_alert_done = [NSMutableDictionary dictionary];
    g_alert_ordinal = [NSMutableDictionary dictionary];
    g_dialogs = [NSMutableDictionary dictionary];
    g_dialog_open = [NSMutableDictionary dictionary];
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

static void spin_until_done(int64_t handle) {
  while (![g_alert_done[@(handle)] boolValue]) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate
                                            dateWithTimeIntervalSinceNow:0.05]];
  }
}

// --- alerts ---

int64_t na_alert_create(const char* title, const char* message, int style) {
  (void)style;
  ensure_tables();
  @autoreleasepool {
    UIAlertController* alert = [UIAlertController
        alertControllerWithTitle:[NSString stringWithUTF8String:title ? title : ""]
                         message:[NSString stringWithUTF8String:message ? message : ""]
                  preferredStyle:UIAlertControllerStyleAlert];
    int64_t handle = g_next_alert_handle++;
    g_alerts[@(handle)] = alert;
    g_alert_button_ids[@(handle)] = [NSMutableArray array];
    g_alert_button_labels[@(handle)] = [NSMutableArray array];
    g_alert_done[@(handle)] = @NO;
    g_alert_ordinal[@(handle)] = @(-1);
    return handle;
  }
}

void na_alert_destroy(int64_t handle) {
  ensure_tables();
  [g_alerts removeObjectForKey:@(handle)];
  [g_alert_button_ids removeObjectForKey:@(handle)];
  [g_alert_button_labels removeObjectForKey:@(handle)];
  [g_alert_done removeObjectForKey:@(handle)];
  [g_alert_ordinal removeObjectForKey:@(handle)];
}

void na_alert_set_click_callback(na_alert_click_fn fn) {
  g_alert_click_fn = fn;
}

void na_alert_add_button(int64_t handle, const char* label,
                         bool is_default, uint32_t widget_id) {
  (void)is_default;
  ensure_tables();
  if (!label) {
    return;
  }
  [g_alert_button_ids[@(handle)] addObject:@(widget_id)];
  [g_alert_button_labels[@(handle)]
      addObject:[NSString stringWithUTF8String:label]];
}

int na_alert_button_count(int64_t handle) {
  NSMutableArray* ids = g_alert_button_ids[@(handle)];
  return ids ? (int)ids.count : 0;
}

void na_alert_set_shows_input(int64_t handle, bool shows) {
  (void)handle;
  (void)shows;
}

void na_alert_set_input_text(int64_t handle, const char* text) {
  (void)handle;
  (void)text;
}

void na_alert_set_accessory_view(int64_t handle, void* view_ptr) {
  // Arbitrary accessory views have no UIAlertController equivalent.
  (void)handle;
  (void)view_ptr;
}

int na_alert_run_modal(int64_t handle) {
  ensure_tables();
  UIAlertController* base = g_alerts[@(handle)];
  if (!base) {
    return -1;
  }
  NSArray<NSNumber*>* ids = [g_alert_button_ids[@(handle)] copy];
  NSArray<NSString*>* labels = [g_alert_button_labels[@(handle)] copy];
  if (ids.count == 0) {
    return -1;
  }
  g_alert_done[@(handle)] = @NO;
  g_alert_ordinal[@(handle)] = @(-1);
  void (^work)(void) = ^{
    // Rebuild each run so repeated opens work after dismissal.
    UIAlertController* alert = [UIAlertController
        alertControllerWithTitle:base.title
                         message:base.message
                  preferredStyle:UIAlertControllerStyleAlert];
    g_alerts[@(handle)] = alert;
    for (NSUInteger i = 0; i < ids.count; i++) {
      uint32_t wid = ids[i].unsignedIntValue;
      NSString* title = labels[i];
      UIAlertActionStyle style = (i == 0) ? UIAlertActionStyleDefault
                                          : UIAlertActionStyleDefault;
      UIAlertAction* action =
          [UIAlertAction actionWithTitle:title
                                   style:style
                                 handler:^(UIAlertAction* a) {
                                   (void)a;
                                   g_alert_ordinal[@(handle)] = @(i);
                                   g_alert_done[@(handle)] = @YES;
                                   if (g_alert_click_fn) {
                                     g_alert_click_fn(handle, wid, NULL);
                                   }
                                 }];
      [alert addAction:action];
    }
    UIViewController* top = top_view_controller();
    if (top) {
      [top presentViewController:alert animated:YES completion:nil];
    } else {
      g_alert_done[@(handle)] = @YES;
    }
  };
  if ([NSThread isMainThread]) {
    work();
  } else {
    dispatch_sync(dispatch_get_main_queue(), work);
  }
  if ([NSThread isMainThread]) {
    spin_until_done(handle);
  } else {
    while (![g_alert_done[@(handle)] boolValue]) {
      [NSThread sleepForTimeInterval:0.05];
    }
  }
  return [g_alert_ordinal[@(handle)] intValue];
}

void na_alert_stop_modal(int64_t handle) {
  ensure_tables();
  dispatch_async(dispatch_get_main_queue(), ^{
    UIAlertController* alert = g_alerts[@(handle)];
    if (alert && alert.presentingViewController) {
      [alert dismissViewControllerAnimated:YES completion:nil];
    }
    g_alert_done[@(handle)] = @YES;
  });
}

// --- simple dialogs (single OK button) ---

int64_t na_dialog_create(const char* utf8_title,
                         const char* utf8_message) {
  ensure_tables();
  @autoreleasepool {
    UIAlertController* alert = [UIAlertController
        alertControllerWithTitle:[NSString
                                     stringWithUTF8String:utf8_title ? utf8_title
                                                                      : ""]
                         message:[NSString stringWithUTF8String:utf8_message
                                                                  ? utf8_message
                                                                  : ""]
                  preferredStyle:UIAlertControllerStyleAlert];
    int64_t handle = g_next_dialog_handle++;
    g_dialogs[@(handle)] = alert;
    g_dialog_open[@(handle)] = @NO;
    return handle;
  }
}

void na_dialog_destroy(int64_t handle) {
  ensure_tables();
  [g_dialogs removeObjectForKey:@(handle)];
  [g_dialog_open removeObjectForKey:@(handle)];
}

void na_dialog_set_title(int64_t handle, const char* utf8_title) {
  UIAlertController* alert = g_dialogs[@(handle)];
  if (!alert || !utf8_title) {
    return;
  }
  alert.title = [NSString stringWithUTF8String:utf8_title];
}

void na_dialog_set_message(int64_t handle, const char* utf8_message) {
  UIAlertController* alert = g_dialogs[@(handle)];
  if (!alert || !utf8_message) {
    return;
  }
  alert.message = [NSString stringWithUTF8String:utf8_message];
}

bool na_dialog_is_open(int64_t handle) {
  ensure_tables();
  NSNumber* open = g_dialog_open[@(handle)];
  return open ? open.boolValue : false;
}

void na_dialog_run_modal(int64_t handle) {
  UIAlertController* alert = g_dialogs[@(handle)];
  if (!alert) {
    return;
  }
  g_dialog_open[@(handle)] = @YES;
  __block BOOL done = NO;
  void (^work)(void) = ^{
    UIAlertController* fresh = [UIAlertController
        alertControllerWithTitle:alert.title
                         message:alert.message
                  preferredStyle:UIAlertControllerStyleAlert];
    g_dialogs[@(handle)] = fresh;
    [fresh addAction:[UIAlertAction actionWithTitle:@"OK"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction* a) {
                                              (void)a;
                                              done = YES;
                                            }]];
    UIViewController* top = top_view_controller();
    if (top) {
      [top presentViewController:fresh animated:YES completion:nil];
    } else {
      done = YES;
    }
  };
  if ([NSThread isMainThread]) {
    work();
  } else {
    dispatch_sync(dispatch_get_main_queue(), work);
  }
  if ([NSThread isMainThread]) {
    while (!done) {
      [[NSRunLoop currentRunLoop]
          runMode:NSDefaultRunLoopMode
       beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    }
  } else {
    while (!done) {
      [NSThread sleepForTimeInterval:0.05];
    }
  }
  g_dialog_open[@(handle)] = @NO;
}

bool na_dialog_close(int64_t handle) {
  ensure_tables();
  NSNumber* open = g_dialog_open[@(handle)];
  if (!open || !open.boolValue) {
    return false;
  }
  dispatch_async(dispatch_get_main_queue(), ^{
    UIAlertController* alert = g_dialogs[@(handle)];
    if (alert && alert.presentingViewController) {
      [alert dismissViewControllerAnimated:YES completion:nil];
    }
  });
  g_dialog_open[@(handle)] = @NO;
  return true;
}
