import std/tables
import ./storage

when defined(ios):
  import ./platform/ios/uifunctions
elif defined(macosx):
  import ./platform/macos/nsfunctions
elif defined(linux):
  import ./platform/linux/gfunctions

const keyBufferSize = 512

type SecureStorage* = ref object of Storage
  scope*: string

proc newSecureStorage*(scope = "default"): SecureStorage =
  SecureStorage(scope: scope)

proc isAvailable*(): bool =
  ## Keychain-backed on iOS; stub on other platforms.
  when defined(ios):
    true
  else:
    false

method set*(s: SecureStorage, key, value: string): bool =
  when defined(ios):
    naKeychainSet(s.scope.cstring, key.cstring, value.cstring)
  else:
    false

method get*(s: SecureStorage, key: string, defaultValue = ""): string =
  when defined(ios):
    var buf: array[keyBufferSize * 4, char]
    if naKeychainGet(s.scope.cstring, key.cstring,
                     cast[cstring](addr buf[0]), cint(buf.len)):
      $cast[cstring](addr buf[0])
    else:
      defaultValue
  else:
    defaultValue

method remove*(s: SecureStorage, key: string): bool =
  when defined(ios):
    naKeychainRemove(s.scope.cstring, key.cstring)
  else:
    false

method clear*(s: SecureStorage): bool =
  when defined(ios):
    naKeychainClear(s.scope.cstring)
  else:
    false

method contains*(s: SecureStorage, key: string): bool =
  when defined(ios):
    naKeychainContains(s.scope.cstring, key.cstring)
  else:
    false

method getKeys*(s: SecureStorage): seq[string] =
  when defined(ios):
    naKeychainRefreshKeys(s.scope.cstring)
    let count = int(naKeychainSnapshotCount())
    result = newSeqOfCap[string](count)
    for i in 0 ..< count:
      var buf: array[keyBufferSize, char]
      if naKeychainSnapshotKey(cint(i), cast[cstring](addr buf[0]),
                               cint(keyBufferSize)):
        result.add($cast[cstring](addr buf[0]))
  else:
    @[]

method getSize*(s: SecureStorage): int =
  when defined(ios):
    int(naKeychainSize(s.scope.cstring))
  else:
    0

method getAll*(s: SecureStorage): Table[string, string] =
  when defined(ios):
    result = initTable[string, string]()
    for k in s.getKeys():
      result[k] = s.get(k)
  else:
    initTable[string, string]()

proc getScope*(s: SecureStorage): string =
  s.scope
