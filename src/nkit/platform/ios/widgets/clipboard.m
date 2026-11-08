#import <UIKit/UIKit.h>
#include <string.h>
#include <stdlib.h>

extern UIImage* na_image_peek(int64_t handle);
extern int64_t na_image_register(UIImage* image, const char* source,
                                 const char* format);

void na_clipboard_set_text(const char* text) {
  UIPasteboard* pb = [UIPasteboard generalPasteboard];
  if (text) {
    pb.string = [NSString stringWithUTF8String:text];
  } else {
    pb.string = nil;
  }
}

const char* na_clipboard_get_text(void) {
  UIPasteboard* pb = [UIPasteboard generalPasteboard];
  NSString* value = pb.string;
  return value ? strdup(value.UTF8String) : NULL;
}

void na_clipboard_clear(void) {
  UIPasteboard* pb = [UIPasteboard generalPasteboard];
  pb.items = @[];
}

int na_clipboard_change_count(void) {
  return (int)[UIPasteboard generalPasteboard].changeCount;
}

void na_clipboard_set_image_handle(int64_t handle) {
  UIImage* image = na_image_peek(handle);
  UIPasteboard* pb = [UIPasteboard generalPasteboard];
  if (!image) {
    pb.image = nil;
    return;
  }
  @autoreleasepool {
    pb.image = image;
  }
}

int64_t na_clipboard_get_image_handle(void) {
  UIPasteboard* pb = [UIPasteboard generalPasteboard];
  UIImage* image = pb.image;
  if (!image && pb.images.count > 0) {
    image = pb.images.firstObject;
  }
  if (!image) {
    return 0;
  }
  return na_image_register(image, "clipboard", "png");
}

void na_clipboard_set_file_paths(const char* const* paths, int count) {
  UIPasteboard* pb = [UIPasteboard generalPasteboard];
  if (!paths || count <= 0) {
    pb.URLs = nil;
    return;
  }
  NSMutableArray<NSURL*>* urls = [NSMutableArray arrayWithCapacity:count];
  for (int i = 0; i < count; i++) {
    if (paths[i]) {
      NSURL* url = [NSURL fileURLWithPath:
          [NSString stringWithUTF8String:paths[i]]];
      if (url) {
        [urls addObject:url];
      }
    }
  }
  pb.URLs = urls;
}

char** na_clipboard_get_file_paths(int* out_count) {
  if (out_count) {
    *out_count = 0;
  }
  UIPasteboard* pb = [UIPasteboard generalPasteboard];
  NSArray<NSURL*>* urls = pb.URLs;
  if (!urls) {
    return NULL;
  }
  NSMutableArray<NSString*>* paths = [NSMutableArray array];
  for (NSURL* url in urls) {
    if (url.isFileURL) {
      [paths addObject:url.path];
    }
  }
  if (paths.count == 0) {
    return NULL;
  }
  char** list = (char**)malloc(sizeof(char*) * (paths.count + 1));
  for (NSUInteger i = 0; i < paths.count; i++) {
    list[i] = strdup(paths[i].UTF8String);
  }
  list[paths.count] = NULL;
  if (out_count) {
    *out_count = (int)paths.count;
  }
  return list;
}

void na_clipboard_free_string(const char* text) {
  free((void*)text);
}

void na_clipboard_free_string_list(char** list, int count) {
  if (!list) {
    return;
  }
  for (int i = 0; i < count; i++) {
    free(list[i]);
  }
  free(list);
}
