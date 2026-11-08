#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
#include <string.h>
#include <stdlib.h>

// UIDocumentPicker-backed open/save panels with the same synchronous
// runModal contract as the macOS NSOpenPanel/NSSavePanel shims.
// Picked files are copied into NSTemporaryDirectory so the returned
// paths stay readable after the picker dismisses.

@interface NAOpenPanelConfig : NSObject
@property(nonatomic, copy) NSString* title;
@property(nonatomic, assign) BOOL allowsMultiple;
@property(nonatomic, assign) BOOL canChooseDirectories;
@property(nonatomic, copy) NSArray<NSString*>* filters;
@property(nonatomic, copy) NSString* initialDirectory;
@end
@implementation NAOpenPanelConfig
@end

@interface NASavePanelConfig : NSObject
@property(nonatomic, copy) NSString* title;
@property(nonatomic, copy) NSString* defaultName;
@property(nonatomic, copy) NSArray<NSString*>* filters;
@end
@implementation NASavePanelConfig
@end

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

static NSArray<UTType*>* content_types_for(NSArray<NSString*>* filters,
                                           BOOL directories) {
  NSMutableArray<UTType*>* types = [NSMutableArray array];
  if (directories) {
    if (@available(iOS 14.0, *)) {
      [types addObject:UTTypeFolder];
    }
  }
  for (NSString* ext in filters) {
    UTType* t = nil;
    if (@available(iOS 14.0, *)) {
      t = [UTType typeWithFilenameExtension:ext];
    }
    if (t) {
      [types addObject:t];
    }
  }
  if (types.count == 0) {
    if (@available(iOS 14.0, *)) {
      [types addObject:UTTypeData];
    }
  }
  return types;
}

// ---- Open panel ----

void* na_open_panel_create(const char* title) {
  NAOpenPanelConfig* cfg = [[NAOpenPanelConfig alloc] init];
  cfg.title = [NSString stringWithUTF8String:title ? title : ""];
  cfg.allowsMultiple = NO;
  cfg.canChooseDirectories = NO;
  cfg.filters = @[];
  return (__bridge_retained void*)cfg;
}

void na_open_panel_set_can_choose_directories(void* ptr, bool value) {
  ((__bridge NAOpenPanelConfig*)ptr).canChooseDirectories =
      value ? YES : NO;
}

void na_open_panel_set_allows_multiple(void* ptr, bool value) {
  ((__bridge NAOpenPanelConfig*)ptr).allowsMultiple = value ? YES : NO;
}

void na_open_panel_set_filters(void* ptr, const char* const* extensions,
                               int count) {
  NSMutableArray<NSString*>* arr = [NSMutableArray array];
  for (int i = 0; i < count; i++) {
    if (extensions[i]) {
      [arr addObject:[NSString stringWithUTF8String:extensions[i]]];
    }
  }
  ((__bridge NAOpenPanelConfig*)ptr).filters = arr;
}

void na_open_panel_set_initial_directory(void* ptr, const char* path) {
  ((__bridge NAOpenPanelConfig*)ptr).initialDirectory =
      [NSString stringWithUTF8String:path ? path : ""];
}

@interface NAOpenDelegate : NSObject <UIDocumentPickerDelegate>
@property(nonatomic, copy) void (^completion)(NSArray<NSURL*>*);
@end
@implementation NAOpenDelegate
- (void)documentPicker:(UIDocumentPickerViewController*)controller
    didPickDocumentsAtURLs:(NSArray<NSURL*>*)urls {
  if (self.completion) {
    self.completion(urls);
  }
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController*)c {
  if (self.completion) {
    self.completion(@[]);
  }
}
@end

static NSString* copy_to_tmp(NSURL* url) {
  if (!url.isFileURL) {
    return nil;
  }
  BOOL scoped = [url startAccessingSecurityScopedResource];
  NSString* name = url.lastPathComponent;
  if (name.length == 0) {
    name = [[NSUUID UUID] UUIDString];
  }
  NSString* dst =
      [NSTemporaryDirectory() stringByAppendingPathComponent:name];
  [[NSFileManager defaultManager] removeItemAtPath:dst error:nil];
  NSError* err = nil;
  BOOL ok = [[NSFileManager defaultManager] copyItemAtURL:url
                                                   toURL:[NSURL
                                                              fileURLWithPath:
                                                                  dst]
                                                   error:&err];
  if (scoped) {
    [url stopAccessingSecurityScopedResource];
  }
  return ok ? dst : nil;
}

int na_open_panel_run_modal(void* ptr, char*** out_paths) {
  NAOpenPanelConfig* cfg = (__bridge NAOpenPanelConfig*)ptr;
  *out_paths = NULL;
  __block NSArray<NSURL*>* picked = nil;
  __block BOOL done = NO;
  void (^work)(void) = ^{
    NSArray<UTType*>* types =
        content_types_for(cfg.filters, cfg.canChooseDirectories);
    UIDocumentPickerViewController* picker =
        [[UIDocumentPickerViewController alloc]
            initForOpeningContentTypes:types];
    picker.allowsMultipleSelection = cfg.allowsMultiple;
    NAOpenDelegate* delegate = [[NAOpenDelegate alloc] init];
    // Retain the delegate for the picker's lifetime.
    objc_setAssociatedObject(picker, @selector(description), delegate,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    delegate.completion = ^(NSArray<NSURL*>* urls) {
      picked = urls;
      done = YES;
      [picker dismissViewControllerAnimated:YES completion:nil];
    };
    picker.delegate = delegate;
    UIViewController* top = top_view_controller();
    if (top) {
      [top presentViewController:picker animated:YES completion:nil];
    } else {
      done = YES;
    }
  };
  if ([NSThread isMainThread]) {
    work();
  } else {
    dispatch_sync(dispatch_get_main_queue(), work);
  }
  while (!done) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate
                                            dateWithTimeIntervalSinceNow:0.05]];
  }
  if (!picked || picked.count == 0) {
    return 0;
  }
  NSMutableArray<NSString*>* paths = [NSMutableArray array];
  for (NSURL* url in picked) {
    NSString* local = copy_to_tmp(url);
    if (local) {
      [paths addObject:local];
    }
  }
  if (paths.count == 0) {
    return 0;
  }
  char** list = (char**)malloc(sizeof(char*) * paths.count);
  for (NSUInteger i = 0; i < paths.count; i++) {
    list[i] = strdup(paths[i].UTF8String);
  }
  *out_paths = list;
  return (int)paths.count;
}

// ---- Save panel (directory picker + default name) ----

void* na_save_panel_create(const char* title, const char* default_name) {
  NASavePanelConfig* cfg = [[NASavePanelConfig alloc] init];
  cfg.title = [NSString stringWithUTF8String:title ? title : ""];
  cfg.defaultName =
      [NSString stringWithUTF8String:default_name ? default_name : ""];
  cfg.filters = @[];
  return (__bridge_retained void*)cfg;
}

void na_save_panel_set_name_field(void* ptr, const char* name) {
  ((__bridge NASavePanelConfig*)ptr).defaultName =
      [NSString stringWithUTF8String:name ? name : ""];
}

void na_save_panel_set_filters(void* ptr, const char* const* extensions,
                               int count) {
  NSMutableArray<NSString*>* arr = [NSMutableArray array];
  for (int i = 0; i < count; i++) {
    if (extensions[i]) {
      [arr addObject:[NSString stringWithUTF8String:extensions[i]]];
    }
  }
  ((__bridge NASavePanelConfig*)ptr).filters = arr;
}

char* na_save_panel_run_modal(void* ptr) {
  NASavePanelConfig* cfg = (__bridge NASavePanelConfig*)ptr;
  __block NSURL* pickedDir = nil;
  __block BOOL done = NO;
  void (^work)(void) = ^{
    NSArray<UTType*>* types = nil;
    if (@available(iOS 14.0, *)) {
      types = @[ UTTypeFolder ];
    }
    UIDocumentPickerViewController* picker =
        [[UIDocumentPickerViewController alloc]
            initForOpeningContentTypes:types];
    picker.allowsMultipleSelection = NO;
    NAOpenDelegate* delegate = [[NAOpenDelegate alloc] init];
    objc_setAssociatedObject(picker, @selector(description), delegate,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    delegate.completion = ^(NSArray<NSURL*>* urls) {
      pickedDir = urls.firstObject;
      done = YES;
      [picker dismissViewControllerAnimated:YES completion:nil];
    };
    picker.delegate = delegate;
    UIViewController* top = top_view_controller();
    if (top) {
      [top presentViewController:picker animated:YES completion:nil];
    } else {
      done = YES;
    }
  };
  if ([NSThread isMainThread]) {
    work();
  } else {
    dispatch_sync(dispatch_get_main_queue(), work);
  }
  while (!done) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate
                                            dateWithTimeIntervalSinceNow:0.05]];
  }
  NSString* name = cfg.defaultName.length > 0 ? cfg.defaultName : @"untitled";
  NSString* result = nil;
  if (pickedDir) {
    BOOL scoped = [pickedDir startAccessingSecurityScopedResource];
    // Copy into tmp (writable sandbox) rather than the picked container,
    // which may be read-only without a security scope held across calls.
    NSString* dst =
        [NSTemporaryDirectory() stringByAppendingPathComponent:name];
    [[NSFileManager defaultManager] removeItemAtPath:dst error:nil];
    [[NSData data] writeToFile:dst atomically:YES];
    result = dst;
    if (scoped) {
      [pickedDir stopAccessingSecurityScopedResource];
    }
  } else {
    NSString* dst =
        [NSTemporaryDirectory() stringByAppendingPathComponent:name];
    [[NSFileManager defaultManager] removeItemAtPath:dst error:nil];
    [[NSData data] writeToFile:dst atomically:YES];
    result = dst;
  }
  return result ? strdup(result.UTF8String) : NULL;
}
