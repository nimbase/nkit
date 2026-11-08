import std/[unittest, os, strutils]
import nkit/cli/ios
import nkit/cli/assets

## Unit tests for CLI platform resolution and clue output targets.
## Pure filesystem-free checks; nothing here shells out to xcrun or nimble.

suite "default desktop platform":
  test "omitted platform falls back to the host desktop target":
    when defined(linux):
      check parsePlatform("") == pfLinux
      check defaultDesktopPlatform() == pfLinux
    else:
      check parsePlatform("") == pfMacos
      check defaultDesktopPlatform() == pfMacos

suite "parse platform":
  test "explicit values map to their targets":
    check parsePlatform("ios") == pfIos
    check parsePlatform("macos") == pfMacos
    check parsePlatform("linux") == pfLinux

  test "unknown values raise ValueError":
    var raised = false
    try:
      discard parsePlatform("windows")
    except ValueError:
      raised = true
    check raised

suite "clue build target":
  test "macos receives Contents/MacOS (clue appends the binary)":
    check clueBuildTarget(pfMacos, "build", "demo") ==
      "build" / "macos" / "demo.app" / "Contents" / "MacOS"

  test "ios receives the bundle path (clue appends the binary)":
    check clueBuildTarget(pfIos, "build", "demo") ==
      "build" / "ios-simulator" / "demo.app"

  test "linux receives the plain output dir":
    check clueBuildTarget(pfLinux, "build", "demo") ==
      "build" / "linux"

suite "macos bundle layout":
  test "executable, plist and resources live under Contents":
    check executablePath(pfMacos, "build", "demo") ==
      "build" / "macos" / "demo.app" / "Contents" / "MacOS" / "demo"
    check infoPlistPath(pfMacos, "build", "demo") ==
      "build" / "macos" / "demo.app" / "Contents" / "Info.plist"
    check resourcesDirFor(pfMacos, "build", "demo") ==
      "build" / "macos" / "demo.app" / "Contents" / "Resources"

  test "ios bundle stays flat":
    check executablePath(pfIos, "build", "demo") ==
      "build" / "ios-simulator" / "demo.app" / "demo"
    check infoPlistPath(pfIos, "build", "demo") ==
      "build" / "ios-simulator" / "demo.app" / "Info.plist"
    check resourcesDirFor(pfIos, "build", "demo") ==
      "build" / "ios-simulator" / "demo.app" / "Resources"

suite "info plist":
  test "macos plist has icon entry and no iOS-only keys":
    let plist = renderInfoPlist("demo", "com.example.demo", "1.0",
      "demo", isiOS = false)
    check "CFBundleIconFile" in plist
    check "LSRequiresIPhoneOS" notin plist

  test "ios plist keeps the iOS-only keys":
    let plist = renderInfoPlist("demo", "com.example.demo", "1.0", "demo")
    check "LSRequiresIPhoneOS" in plist

suite "simulator device lookup":
  const simctlSample = """
== Devices ==
-- iOS 18.3 --
    iPhone 16 Pro (95DBB692-9518-4D45-A317-0BA488665BAF) (Shutdown)
    iPhone 16 (69E8B4DD-682C-4F81-AF0F-5181BD94EDA6) (Shutdown)
    iPad mini (A17 Pro) (CDF4120C-EF94-4C03-B39E-8B5129A3364A) (Shutdown)
-- Unavailable: com.apple.CoreSimulator.SimRuntime.iOS-15-2 --
    iPhone 12 (AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE) (Unavailable)
"""

  test "exact case-insensitive name wins":
    check findDeviceUdid(simctlSample, "iphone 16") ==
      "69E8B4DD-682C-4F81-AF0F-5181BD94EDA6"
    check findDeviceUdid(simctlSample, "IPHONE 16 PRO") ==
      "95DBB692-9518-4D45-A317-0BA488665BAF"

  test "substring resolves when unambiguous":
    check findDeviceUdid(simctlSample, "mini") ==
      "CDF4120C-EF94-4C03-B39E-8B5129A3364A"

  test "ambiguous substring raises":
    var raised = false
    try:
      discard findDeviceUdid(simctlSample, "iphone")
    except ValueError as e:
      raised = true
      check "multiple devices match" in e.msg
    check raised

  test "unknown name raises with a hint":
    var raised = false
    try:
      discard findDeviceUdid(simctlSample, "pixel 9")
    except ValueError as e:
      raised = true
      check "no simulator matches" in e.msg
    check raised
