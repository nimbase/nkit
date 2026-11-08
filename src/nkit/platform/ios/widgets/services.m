#import <UIKit/UIKit.h>
#include <string.h>

static void set_error(char* out, int out_max, const char* message) {
  if (!out || out_max <= 0) {
    return;
  }
  strncpy(out, message, (size_t)out_max - 1);
  out[out_max - 1] = '\0';
}

// UIApplication.openURL is async; for the synchronous Nim contract we
// report success when the URL can be opened and the open call is issued
// on the main thread. Failures to parse or a negative canOpen check
// return false with a message.
bool na_url_open(const char* utf8_url, char* err_out, int err_max) {
  if (!utf8_url || utf8_url[0] == '\0') {
    set_error(err_out, err_max, "Failed to build NSURL from UTF-8 input.");
    return false;
  }
  __block BOOL ok = NO;
  __block NSString* parseError = nil;
  void (^work)(void) = ^{
    NSString* nsUrl = [NSString stringWithUTF8String:utf8_url];
    NSURL* target = nsUrl ? [NSURL URLWithString:nsUrl] : nil;
    if (!target) {
      parseError = @"Failed to parse URL.";
      return;
    }
    UIApplication* app = [UIApplication sharedApplication];
    if (![app canOpenURL:target]) {
      parseError = @"UIApplication cannot open the URL.";
      return;
    }
    if (@available(iOS 10.0, *)) {
      [app openURL:target options:@{} completionHandler:nil];
    } else {
      [app openURL:target];
    }
    ok = YES;
  };
  if ([NSThread isMainThread]) {
    work();
  } else {
    dispatch_sync(dispatch_get_main_queue(), work);
  }
  if (!ok) {
    set_error(err_out, err_max,
              parseError.UTF8String ?: "UIApplication could not open the URL.");
    return false;
  }
  return true;
}

void na_accessibility_enable(void) {
  // iOS has no equivalent of the macOS trusted-access prompt; enabling
  // is a no-op. VoiceOver status is still queryable below.
}

bool na_accessibility_is_enabled(void) {
  return UIAccessibilityIsVoiceOverRunning() ? true : false;
}

static char g_services_buffer[1024];

static const char* info_from_string(NSString* value) {
  g_services_buffer[0] = '\0';
  if (!value) {
    return g_services_buffer;
  }
  const char* utf8 = value.UTF8String;
  if (utf8) {
    strncpy(g_services_buffer, utf8, sizeof(g_services_buffer) - 1);
    g_services_buffer[sizeof(g_services_buffer) - 1] = '\0';
  }
  return g_services_buffer;
}

const char* na_lal_default_id(void) {
  @autoreleasepool {
    NSString* bundleId = [NSBundle mainBundle].bundleIdentifier;
    if (bundleId.length > 0) {
      return info_from_string(bundleId);
    }
    return info_from_string(@"app");
  }
}

const char* na_lal_default_display_name(void) {
  @autoreleasepool {
    NSString* name = [[NSBundle mainBundle]
        objectForInfoDictionaryKey:@"CFBundleName"];
    if (![name isKindOfClass:[NSString class]] || name.length == 0) {
      name = @"Application";
    }
    return info_from_string(name);
  }
}

const char* na_lal_default_program_path(void) {
  @autoreleasepool {
    NSString* exe = [NSBundle mainBundle].executablePath;
    if (exe.length == 0) {
      exe = [[NSProcessInfo processInfo].arguments firstObject];
    }
    return info_from_string(exe ?: @"");
  }
}

bool na_lal_is_supported(void) {
  // iOS sandboxes have no login-item concept.
  return false;
}

bool na_lal_enable(const char* utf8_id) {
  (void)utf8_id;
  return false;
}

bool na_lal_disable(const char* utf8_id) {
  (void)utf8_id;
  return false;
}

bool na_lal_is_enabled(const char* utf8_id) {
  (void)utf8_id;
  return false;
}
