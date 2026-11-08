#import <Foundation/Foundation.h>
#import <Security/Security.h>
#include <string.h>

// Keychain-backed secure storage. Service = scope string, account = key.
// Mirrors the prefs snapshot pattern so secure_storage.nim can offer
// getKeys/getSize/getAll without a Nim-side mirror.

static NSArray<NSString*>* g_keychain_snapshot = nil;

static NSString* service_for(const char* utf8_scope) {
  NSString* scope = [NSString stringWithUTF8String:utf8_scope ? utf8_scope : "default"];
  if (scope.length == 0) {
    scope = @"default";
  }
  return [@"com.nkit.secure." stringByAppendingString:scope];
}

bool na_keychain_set(const char* utf8_scope, const char* utf8_key,
                     const char* utf8_value) {
  if (!utf8_key || !utf8_value) {
    return false;
  }
  @autoreleasepool {
    NSString* service = service_for(utf8_scope);
    NSString* account = [NSString stringWithUTF8String:utf8_key];
    NSData* data = [[NSString stringWithUTF8String:utf8_value]
        dataUsingEncoding:NSUTF8StringEncoding];
    if (!data) {
      return false;
    }
    NSDictionary* query = @{
      (__bridge id)kSecClass : (__bridge id)kSecClassGenericPassword,
      (__bridge id)kSecAttrService : service,
      (__bridge id)kSecAttrAccount : account,
    };
    NSDictionary* update = @{(__bridge id)kSecValueData : data};
    OSStatus st = SecItemUpdate((__bridge CFDictionaryRef)query,
                                (__bridge CFDictionaryRef)update);
    if (st == errSecSuccess) {
      return true;
    }
    if (st != errSecItemNotFound) {
      NSLog(@"nkit keychain update failed: %d", (int)st);
      return false;
    }
    NSMutableDictionary* add = [query mutableCopy];
    add[(__bridge id)kSecValueData] = data;
    add[(__bridge id)kSecAttrAccessible] =
        (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    OSStatus addSt = SecItemAdd((__bridge CFDictionaryRef)add, NULL);
    if (addSt != errSecSuccess) {
      NSLog(@"nkit keychain set failed: %d", (int)addSt);
    }
    return addSt == errSecSuccess;
  }
}

bool na_keychain_get(const char* utf8_scope, const char* utf8_key,
                     char* out, int out_max) {
  if (!utf8_key || !out || out_max <= 0) {
    return false;
  }
  @autoreleasepool {
    NSString* service = service_for(utf8_scope);
    NSString* account = [NSString stringWithUTF8String:utf8_key];
    NSDictionary* query = @{
      (__bridge id)kSecClass : (__bridge id)kSecClassGenericPassword,
      (__bridge id)kSecAttrService : service,
      (__bridge id)kSecAttrAccount : account,
      (__bridge id)kSecReturnData : @YES,
      (__bridge id)kSecMatchLimit : (__bridge id)kSecMatchLimitOne,
    };
    CFTypeRef result = NULL;
    OSStatus st = SecItemCopyMatching((__bridge CFDictionaryRef)query,
                                      &result);
    if (st != errSecSuccess || !result) {
      return false;
    }
    NSData* data = (__bridge_transfer NSData*)result;
    NSString* value = [[NSString alloc] initWithData:data
                                            encoding:NSUTF8StringEncoding];
    if (!value) {
      return false;
    }
    const char* utf8 = value.UTF8String;
    if (!utf8) {
      return false;
    }
    strncpy(out, utf8, (size_t)out_max - 1);
    out[out_max - 1] = '\0';
    return true;
  }
}

bool na_keychain_remove(const char* utf8_scope, const char* utf8_key) {
  if (!utf8_key) {
    return false;
  }
  @autoreleasepool {
    NSDictionary* query = @{
      (__bridge id)kSecClass : (__bridge id)kSecClassGenericPassword,
      (__bridge id)kSecAttrService : service_for(utf8_scope),
      (__bridge id)kSecAttrAccount :
          [NSString stringWithUTF8String:utf8_key],
    };
    return SecItemDelete((__bridge CFDictionaryRef)query) == errSecSuccess;
  }
}

bool na_keychain_contains(const char* utf8_scope, const char* utf8_key) {
  if (!utf8_key) {
    return false;
  }
  @autoreleasepool {
    NSDictionary* query = @{
      (__bridge id)kSecClass : (__bridge id)kSecClassGenericPassword,
      (__bridge id)kSecAttrService : service_for(utf8_scope),
      (__bridge id)kSecAttrAccount :
          [NSString stringWithUTF8String:utf8_key],
      (__bridge id)kSecReturnData : @NO,
      (__bridge id)kSecMatchLimit : (__bridge id)kSecMatchLimitOne,
    };
    return SecItemCopyMatching((__bridge CFDictionaryRef)query,
                               NULL) == errSecSuccess;
  }
}

bool na_keychain_clear(const char* utf8_scope) {
  @autoreleasepool {
    NSDictionary* query = @{
      (__bridge id)kSecClass : (__bridge id)kSecClassGenericPassword,
      (__bridge id)kSecAttrService : service_for(utf8_scope),
    };
    OSStatus st = SecItemDelete((__bridge CFDictionaryRef)query);
    return st == errSecSuccess || st == errSecItemNotFound;
  }
}

void na_keychain_refresh_keys(const char* utf8_scope) {
  @autoreleasepool {
    NSDictionary* query = @{
      (__bridge id)kSecClass : (__bridge id)kSecClassGenericPassword,
      (__bridge id)kSecAttrService : service_for(utf8_scope),
      (__bridge id)kSecReturnAttributes : @YES,
      (__bridge id)kSecMatchLimit : (__bridge id)kSecMatchLimitAll,
    };
    CFTypeRef result = NULL;
    OSStatus st = SecItemCopyMatching((__bridge CFDictionaryRef)query,
                                      &result);
    if (st != errSecSuccess || !result) {
      g_keychain_snapshot = nil;
      return;
    }
    id items = (__bridge_transfer id)result;
    NSMutableArray<NSString*>* keys = [NSMutableArray array];
    if ([items isKindOfClass:[NSArray class]]) {
      for (NSDictionary* attrs in (NSArray*)items) {
        NSString* acct = attrs[(__bridge id)kSecAttrAccount];
        if ([acct isKindOfClass:[NSString class]]) {
          [keys addObject:acct];
        }
      }
    } else if ([items isKindOfClass:[NSDictionary class]]) {
      NSString* acct = ((NSDictionary*)items)[(__bridge id)kSecAttrAccount];
      if ([acct isKindOfClass:[NSString class]]) {
        [keys addObject:acct];
      }
    }
    g_keychain_snapshot = [keys copy];
  }
}

int na_keychain_snapshot_count(void) {
  return g_keychain_snapshot ? (int)g_keychain_snapshot.count : 0;
}

bool na_keychain_snapshot_key(int index, char* out, int out_max) {
  if (!g_keychain_snapshot || index < 0 ||
      index >= (int)g_keychain_snapshot.count) {
    return false;
  }
  NSString* key = [g_keychain_snapshot objectAtIndex:index];
  const char* utf8 = key.UTF8String;
  if (!utf8) {
    return false;
  }
  strncpy(out, utf8, (size_t)out_max - 1);
  out[out_max - 1] = '\0';
  return true;
}

int na_keychain_size(const char* utf8_scope) {
  na_keychain_refresh_keys(utf8_scope);
  return na_keychain_snapshot_count();
}
