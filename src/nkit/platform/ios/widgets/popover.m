#import <UIKit/UIKit.h>
#include <string.h>

typedef void (*na_popover_close_fn)(int64_t handle, void* ctx);

static NSMutableDictionary<NSNumber*, UIViewController*>* g_popovers = nil;
static NSMutableDictionary<NSNumber*, NSNumber*>* g_popover_shown = nil;
static NSMutableDictionary<NSNumber*, NSValue*>* g_popover_sizes = nil;
static na_popover_close_fn g_close_fn = NULL;
static int64_t g_next_popover = 1;

static void ensure_popover_tables(void) {
  static BOOL initialized = NO;
  if (!initialized) {
    initialized = YES;
    g_popovers = [NSMutableDictionary dictionary];
    g_popover_shown = [NSMutableDictionary dictionary];
    g_popover_sizes = [NSMutableDictionary dictionary];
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

@interface NAPopoverDelegate : NSObject <UIPopoverPresentationControllerDelegate>
@end

@implementation NAPopoverDelegate

- (UIModalPresentationStyle)adaptivePresentationStyleForPresentationController:
    (UIPresentationController*)controller {
  (void)controller;
  // Force a real popover even on compact (iPhone) layouts.
  return UIModalPresentationNone;
}

- (void)popoverPresentationControllerDidDismissPopover:
    (UIPopoverPresentationController*)controller {
  UIViewController* vc = controller.presentedViewController;
  for (NSNumber* key in [g_popovers copy]) {
    if (g_popovers[key] == vc) {
      g_popover_shown[key] = @NO;
      if (g_close_fn) {
        g_close_fn(key.longLongValue, NULL);
      }
      break;
    }
  }
}

@end

int64_t na_popover_create(void) {
  ensure_popover_tables();
  UIViewController* vc = [[UIViewController alloc] init];
  vc.view.backgroundColor = [UIColor systemBackgroundColor];
  vc.modalPresentationStyle = UIModalPresentationPopover;
  int64_t handle = g_next_popover++;
  g_popovers[@(handle)] = vc;
  g_popover_shown[@(handle)] = @NO;
  g_popover_sizes[@(handle)] = [NSValue valueWithCGSize:CGSizeMake(240, 160)];
  return handle;
}

void na_popover_destroy(int64_t handle) {
  ensure_popover_tables();
  UIViewController* vc = g_popovers[@(handle)];
  if (vc && vc.presentingViewController) {
    [vc dismissViewControllerAnimated:NO completion:nil];
  }
  [g_popovers removeObjectForKey:@(handle)];
  [g_popover_shown removeObjectForKey:@(handle)];
  [g_popover_sizes removeObjectForKey:@(handle)];
}

void* na_popover_content_view(int64_t handle) {
  ensure_popover_tables();
  UIViewController* vc = g_popovers[@(handle)];
  return vc ? (__bridge void*)vc.view : NULL;
}

void na_popover_set_size(int64_t handle, double w, double h) {
  ensure_popover_tables();
  g_popover_sizes[@(handle)] = [NSValue valueWithCGSize:CGSizeMake(w, h)];
  UIViewController* vc = g_popovers[@(handle)];
  if (vc) {
    vc.preferredContentSize = CGSizeMake(w, h);
  }
}

void na_popover_show(int64_t handle, void* anchor_view, int edge) {
  ensure_popover_tables();
  UIViewController* vc = g_popovers[@(handle)];
  UIView* anchor = (__bridge UIView*)anchor_view;
  UIViewController* top = top_view_controller();
  if (!vc || !top || vc.presentingViewController) {
    return;
  }
  NSValue* sizeValue = g_popover_sizes[@(handle)];
  vc.preferredContentSize =
      sizeValue ? sizeValue.CGSizeValue : CGSizeMake(240, 160);
  UIPopoverArrowDirection dir = UIPopoverArrowDirectionUp;
  switch (edge) {
    case 0: dir = UIPopoverArrowDirectionDown; break; // peTop
    case 1: dir = UIPopoverArrowDirectionLeft; break; // peRight
    case 2: dir = UIPopoverArrowDirectionUp; break; // peBottom
    case 3: dir = UIPopoverArrowDirectionRight; break; // peLeft
    default: dir = UIPopoverArrowDirectionAny; break;
  }
  UIPopoverPresentationController* pop = vc.popoverPresentationController;
  static NAPopoverDelegate* delegate = nil;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    delegate = [[NAPopoverDelegate alloc] init];
  });
  pop.delegate = delegate;
  if (anchor && anchor.window) {
    pop.sourceView = anchor;
    pop.sourceRect = anchor.bounds;
  } else {
    pop.sourceView = top.view;
    pop.sourceRect = CGRectMake(top.view.bounds.size.width / 2.0,
                                top.view.bounds.size.height / 2.0, 1, 1);
  }
  pop.permittedArrowDirections = dir;
  g_popover_shown[@(handle)] = @YES;
  [top presentViewController:vc animated:YES completion:nil];
}

void na_popover_close(int64_t handle) {
  ensure_popover_tables();
  UIViewController* vc = g_popovers[@(handle)];
  if (vc && vc.presentingViewController) {
    [vc dismissViewControllerAnimated:YES
                           completion:^{
                             g_popover_shown[@(handle)] = @NO;
                             if (g_close_fn) {
                               g_close_fn(handle, NULL);
                             }
                           }];
  } else {
    g_popover_shown[@(handle)] = @NO;
  }
}

bool na_popover_is_shown(int64_t handle) {
  ensure_popover_tables();
  NSNumber* shown = g_popover_shown[@(handle)];
  return shown ? shown.boolValue : false;
}

void na_popover_set_close_callback(na_popover_close_fn fn) {
  g_close_fn = fn;
}
