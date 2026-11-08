#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <string.h>
#include <stdlib.h>

// UIDropInteraction-backed file drops onto any UIView, mirroring the
// macOS na_drop_*/na_view_set_drop_enabled contract. Dropped file URLs
// are copied into NSTemporaryDirectory so Nim can read them after the
// interaction finishes.

typedef void (*na_drop_event_fn)(uint32_t widget_id, const char** paths,
                                 int count, void* ctx);

static na_drop_event_fn g_drop_fn = NULL;
static void* g_drop_ctx = NULL;

void na_drop_set_event_callback(na_drop_event_fn fn, void* ctx) {
  g_drop_fn = fn;
  g_drop_ctx = ctx;
}

@interface NAIOSDropDelegate : NSObject <UIDropInteractionDelegate>
@property(nonatomic, assign) uint32_t widgetId;
@end

@implementation NAIOSDropDelegate

- (BOOL)dropInteraction:(UIDropInteraction*)interaction
       canHandleSession:(id<UIDropSession>)session {
  (void)interaction;
  return [session hasItemsConformingToTypeIdentifiers:@[ @"public.file-url" ]];
}

- (UIDropProposal*)dropInteraction:(UIDropInteraction*)interaction
                  sessionDidUpdate:(id<UIDropSession>)session {
  (void)interaction;
  (void)session;
  return [[UIDropProposal alloc]
      initWithDropOperation:UIDropOperationCopy];
}

- (void)dropInteraction:(UIDropInteraction*)interaction
            performDrop:(id<UIDropSession>)session {
  (void)interaction;
  NSMutableArray<NSString*>* collected = [NSMutableArray array];
  dispatch_group_t group = dispatch_group_create();
  for (UIDragItem* item in session.items) {
    NSItemProvider* provider = item.itemProvider;
    if (![provider
            hasItemConformingToTypeIdentifier:@"public.file-url"]) {
      continue;
    }
    dispatch_group_enter(group);
    [provider loadItemForTypeIdentifier:@"public.file-url"
                               options:nil
                     completionHandler:^(id<NSSecureCoding> item,
                                         NSError* error) {
                       (void)error;
                       NSURL* url = nil;
                       if ([(NSObject*)item isKindOfClass:[NSURL class]]) {
                         url = (NSURL*)item;
                       } else if ([(NSObject*)item
                                      isKindOfClass:[NSData class]]) {
                         url = [NSURL
                             URLByResolvingBookmarkData:(NSData*)item
                                                options:0
                                          relativeToURL:nil
                                    bookmarkDataIsStale:nil
                                                  error:nil];
                       }
                       if (url) {
                         BOOL scoped =
                             [url startAccessingSecurityScopedResource];
                         NSString* name = url.lastPathComponent;
                         if (name.length == 0) {
                           name = [[NSUUID UUID] UUIDString];
                         }
                         NSString* dst = [NSTemporaryDirectory()
                             stringByAppendingPathComponent:name];
                         [[NSFileManager defaultManager]
                             removeItemAtPath:dst
                                        error:nil];
                         [[NSFileManager defaultManager]
                             copyItemAtURL:url
                                     toURL:[NSURL fileURLWithPath:dst]
                                     error:nil];
                         if (scoped) {
                           [url stopAccessingSecurityScopedResource];
                         }
                         @synchronized(collected) {
                           [collected addObject:dst];
                         }
                       }
                       dispatch_group_leave(group);
                     }];
  }
  dispatch_group_notify(group, dispatch_get_main_queue(), ^{
    if (g_drop_fn && collected.count > 0) {
      const char** cstrs =
          (const char**)malloc(sizeof(char*) * collected.count);
      for (NSUInteger i = 0; i < collected.count; i++) {
        cstrs[i] = strdup(collected[i].UTF8String);
      }
      g_drop_fn(self.widgetId, cstrs, (int)collected.count, g_drop_ctx);
      for (NSUInteger i = 0; i < collected.count; i++) {
        free((void*)cstrs[i]);
      }
      free((void*)cstrs);
    } else if (g_drop_fn) {
      g_drop_fn(self.widgetId, NULL, 0, g_drop_ctx);
    }
  });
}

@end

void na_view_set_drop_enabled(void* view_ptr, bool enabled,
                              uint32_t widget_id) {
  UIView* view = (__bridge UIView*)view_ptr;
  if (!view) {
    return;
  }
  // Remove any previous drop interaction owned by us.
  for (id<UIInteraction> inter in [view.interactions copy]) {
    if ([inter isKindOfClass:[UIDropInteraction class]]) {
      UIDropInteraction* drop = (UIDropInteraction*)inter;
      if ([drop.delegate isKindOfClass:[NAIOSDropDelegate class]]) {
        [view removeInteraction:inter];
      }
    }
  }
  if (!enabled) {
    return;
  }
  NAIOSDropDelegate* delegate = [[NAIOSDropDelegate alloc] init];
  delegate.widgetId = widget_id;
  UIDropInteraction* drop =
      [[UIDropInteraction alloc] initWithDelegate:delegate];
  [view addInteraction:drop];
  // Keep the delegate alive with the interaction.
  objc_setAssociatedObject(drop, @selector(description), delegate,
                           OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
