# A unified access to native system APIs across multiple
# platforms for Nim language.
# 
# This is an adaptation of the libnativeapi, written by LiJianying
# https://github.com/libnativeapi/nativeapi
#
# (c) 2025 George Lemon, LiJianying | MIT License
#          https://github.com/nimbase/nativeapi 

when isMainModule:
  import std/[os, strutils, tables]
  import nkit/cli/commands

  ## std-only CLI (no kapsis). Raw-arg parsing keeps unknown `build`
  ## flags byte-for-byte so they forward to the package manager.

  const nkitVersion = "0.1.0"

  proc printHelp() =
    echo grey("nkit " & nkitVersion &
      " - unified system APIs for Android, iOS, Linux, macOS and Windows") & "\n"
    echo grey("MIT | Made by Humans from NimBase\n  https://github.com/nimbase/nkit")
    echo ""
    echo "usage: nkit <command> [args] [options]"
    echo ""
    echo label("Development:")
    echo "  " & alignLeft("init [name]", 24) &
      grey("scaffold nkit.yaml, a nimble file and a starter app")
    echo "    " & alignLeft("--here", 22) &
      grey("scaffold in the current directory")
    echo "  " & alignLeft("build [platform]", 24) &
      grey("produce an .app bundle under build/")
    echo "    " & alignLeft("--pkgr:<nimble|clue>", 22) &
      grey("package manager to drive the build (default: clue)")
    echo "    " & alignLeft("--release", 22) &
      grey("optimized release build")
    echo "  " & alignLeft("run <platform> [device]", 24) &
      grey("target the booted simulator, or a device by name")
    echo "    " & alignLeft("--udid:<id>", 22) &
      grey("target simulator by UDID instead of name")
    echo ""
    echo label("Diagnostics:")
    echo "  " & alignLeft("devices", 24) &
      grey("list iOS Simulator devices known to Xcode")
    echo "    " & alignLeft("--available", 22) &
      grey("only simulators available for install/launch")
    echo ""
    echo label("Simulator runtimes:")
    echo "  " & alignLeft("runtimes list", 24) &
      grey("show the runtimes installed on this machine")
    echo "  " & alignLeft("runtimes install <name>", 24) &
      grey("download e.g. \"iOS 18\" or \"watchOS 10\"")
    echo "  " & alignLeft("logs <platform>", 24) &
      grey("stream simulator logs for the app process")
    echo "    " & alignLeft("--udid:<id>", 22) &
      grey("target simulator by UDID (default: booted)")
    echo ""
    echo label("Distribution:")
    echo "  " & alignLeft("bundle [app]", 24) &
      grey("package a macOS .app into a .dmg (macOS only)")
    echo "    " & alignLeft("--file:<file>, -f", 22) &
      grey("add a file to the volume root (repeatable)")
    echo "    " & alignLeft("--dir:<dir>, -d", 22) &
      grey("add a directory to the volume root (repeatable)")
    echo "    " & alignLeft("--out:<out>, -o", 22) &
      grey("where to write the image (default: beside the app, <name>.dmg)")
    echo "    " & alignLeft("--volname:<name>", 22) &
      grey("name the mounted volume (default: app name)")
    echo "    " & alignLeft("--format:<fmt>", 22) &
      grey("ULFO (lzfse), UDZO (zlib) or UDBZ")
    echo "    " & alignLeft("--fs:<HFS+|APFS>", 22) &
      grey("HFS+ or APFS")
    echo "    " & alignLeft("--no-applications", 22) &
      grey("leave out the /Applications shortcut")
    echo "    " & alignLeft("--pkg", 22) &
      grey("also build a pkg installer (needs nkit.yaml)")
    echo "    " & alignLeft("--sign:<id>", 22) &
      grey("installer identity pkgbuild signs it with")
    echo "  " & alignLeft("clean", 24) & grey("remove the build directory")
    echo ""
    echo label("options:")
    echo "  " & alignLeft("-h, --help", 24) & grey("show this help")
    echo "  " & alignLeft("-v, --version", 24) & grey("show version")

  proc printCommandHelp(cmd: string) =
    case cmd
    of "init":
      echo "usage: nkit init [name] [--here]"
      echo ""
      echo "  " & grey("scaffold nkit.yaml, a nimble file and a starter app")
      echo "  --here   " & grey("scaffold in the current directory")
    of "build":
      echo "usage: nkit build [ios|macos] [--pkgr:<nimble|clue>] [--release] [extra nimble flags]"
      echo ""
      echo "  " & grey("produce an .app bundle under build/, including nkit.yaml")
      echo "  " & grey("assets and icon (Apple platforms). Omitting the platform")
      echo "  " & grey("builds for the host desktop target (macOS on Mac, Linux on Linux)")
      echo "  --pkgr:<nimble|clue>   " & grey("package manager to drive the build (default: clue)")
      echo "  --release            " & grey("optimized release build")
    of "run":
      echo "usage: nkit run <ios|macos> [device] [--udid:<id>]"
      echo ""
      echo "  " & grey("target the booted simulator, or a device by name")
      echo "  --udid:<id>   " & grey("target simulator by UDID instead of name")
    of "devices":
      echo "usage: nkit devices [--available]"
      echo ""
      echo "  " & grey("list iOS Simulator devices known to Xcode")
      echo "  --available   " & grey("only simulators available for install/launch")
    of "runtimes":
      echo "usage: nkit runtimes <list|install <name>>"
      echo ""
      echo "  " & grey("manage simulator runtimes")
      echo "  list            " & grey("show the runtimes installed on this machine")
      echo "  install <name>  " & grey("download e.g. \"iOS 18\" or \"watchOS 10\"")
    of "logs":
      echo "usage: nkit logs <ios|macos> [--udid:<id>]"
      echo ""
      echo "  " & grey("stream simulator logs for the app process")
      echo "  --udid:<id>   " & grey("target simulator by UDID (default: booted)")
    of "bundle":
      echo "usage: nkit bundle [app] [--file:<file>, -f]... [--dir:<dir>, -d]... [--out:<out>, -o] [--volname:<name>]"
      echo "       [--format:<ULFO|UDZO|UDBZ>] [--fs:<HFS+|APFS>] [--no-applications] [--pkg] [--sign:<id>]"
      echo ""
      echo "  " & grey("package a macOS .app into a .dmg (macOS only)")
      echo "  --file:<file>, -f   " & grey("add a file to the volume root (repeatable)")
      echo "  --dir:<dir>, -d     " & grey("add a directory to the volume root (repeatable)")
      echo "  --out:<out>, -o     " & grey("where to write the image (default: beside the app, <name>.dmg)")
      echo "  --volname:<name>    " & grey("name the mounted volume (default: app name)")
      echo "  --format:<fmt>   " & grey("ULFO (lzfse), UDZO (zlib) or UDBZ")
      echo "  --fs:<HFS+|APFS>    " & grey("HFS+ or APFS")
      echo "  --no-applications   " & grey("leave out the /Applications shortcut")
      echo "  --pkg             " & grey("also build a pkg installer (needs nkit.yaml)")
      echo "  --sign:<id>         " & grey("installer identity pkgbuild signs it with")
    of "clean":
      echo "usage: nkit clean"
      echo ""
      echo "  " & grey("remove the build directory")
    else:
      printHelp()

  type CliParsed = object
    positionals: seq[string]
    values: Table[string, string]
    flags: Table[string, bool]
    extras: seq[string]

  const singleValueOpts = ["pkgr", "udid", "volname", "format", "fs",
    "sign", "out", "o"]
  const listOpts = ["f", "file", "d", "dir"]
  const knownFlags = ["here", "release", "available", "no-applications",
    "pkg", "h", "help"]

  proc parseCli(args: seq[string], allowExtras: bool): CliParsed =
    ## Raw-arg parser. Known options are consumed; unknown `--opt`s go
    ## to extras only when `allowExtras` (build), else they are errors.
    result = CliParsed(positionals: @[],
      values: initTable[string, string](),
      flags: initTable[string, bool](), extras: @[])
    var i = 0
    var endOfOpts = false
    template nextValue(raw: string): string =
      if i + 1 >= args.len or args[i + 1] == "--":
        displayError("option " & raw & " requires a value",
          quitProcess = true)
      inc i
      args[i]
    while i < args.len:
      let tok = args[i]
      if endOfOpts:
        result.positionals.add(tok)
      elif tok == "--":
        endOfOpts = true
      elif tok.startsWith("--"):
        let body = tok[2 .. ^1]
        var key, val: string
        let eq = body.find({'=', ':'})
        if eq >= 0:
          key = body[0 ..< eq]
          val = body[eq + 1 .. ^1]
        else:
          key = body
          val = ""
        if key in knownFlags:
          if val.len > 0:
            displayError("option --" & key & " takes no value",
              quitProcess = true)
          result.flags[key] = true
        elif key in singleValueOpts:
          if val.len > 0:
            result.values[key] = val
          else:
            result.values[key] = nextValue("--" & key)
        elif key in listOpts:
          let v = if val.len > 0: val else: nextValue("--" & key)
          result.values[key] = result.values.getOrDefault(key, "") &
            "\0" & v
        elif allowExtras:
          result.extras.add(tok)
          if val.len == 0 and i + 1 < args.len and
              not args[i + 1].startsWith("-"):
            inc i
            result.extras.add(args[i])
        else:
          displayError("unknown option --" & key, quitProcess = true)
      elif tok.len > 1 and tok[0] == '-' and tok != "-":
        let letter = $tok[1]
        let rest = if tok.len > 2: tok[2 .. ^1] else: ""
        if letter == "h":
          result.flags["help"] = true
        elif letter in ["f", "d", "o"]:
          let v =
            if rest.len > 0 and rest[0] in {'=', ':'}:
              rest[1 .. ^1]
            elif rest.len > 0:
              rest
            else:
              nextValue("-" & letter)
          result.values[letter] = result.values.getOrDefault(letter,
            "") & "\0" & v
        elif allowExtras:
          result.extras.add(tok)
          if rest.len == 0 and i + 1 < args.len and
              not args[i + 1].startsWith("-") and args[i + 1] != "--":
            inc i
            result.extras.add(args[i])
        else:
          displayError("unknown option -" & letter, quitProcess = true)
      else:
        result.positionals.add(tok)
      inc i

  proc listValues(p: CliParsed, keys: openArray[string]): seq[string] =
    for k in keys:
      if k in p.values:
        for v in p.values[k].split('\0'):
          if v.len > 0:
            result.add(v)

  proc singleValue(p: CliParsed, keys: openArray[string]): string =
    let all = p.listValues(keys)
    if all.len > 0:
      result = all[^1]

  proc checkPlatform(p: string): string =
    ## Explicit platforms are ios|macos only; "" means host default.
    if p.len == 0:
      return ""
    if p notin ["ios", "macos"]:
      displayError("invalid platform \"" & p & "\" (expected ios|macos)",
        quitProcess = true)
    p

  proc main() =
    let args = commandLineParams()
    if args.len == 0:
      printHelp()
      return
    if args[0] in ["--version", "-V", "-v"]:
      echo nkitVersion
      return
    if args[0] in ["--help", "-h", "help", "version"] and args.len == 1:
      if args[0] == "version":
        echo nkitVersion
      else:
        printHelp()
      return
    var cmd = args[0]
    var rest = args[1 .. ^1]
    if cmd == "help" and rest.len > 0:
      printCommandHelp(rest[0])
      return
    if cmd == "runtimes.list":
      cmd = "runtimes"
      rest = @["list"] & rest
    elif cmd == "runtimes.install":
      cmd = "runtimes"
      rest = @["install"] & rest
    let allowExtras = cmd == "build"
    var p = parseCli(rest, allowExtras)
    if p.flags.getOrDefault("help", false) or p.flags.getOrDefault("h", false):
      printCommandHelp(cmd)
      return
    case cmd
    of "init":
      if p.positionals.len > 1:
        displayError("init takes at most one project name",
          quitProcess = true)
      initCommand(
        name = if p.positionals.len > 0: p.positionals[0] else: "",
        here = p.flags.getOrDefault("here", false))
    of "build":
      if p.positionals.len > 1:
        displayError("build takes at most one platform",
          quitProcess = true)
      if "pkgr" in p.values and p.values["pkgr"] notin ["nimble", "clue"]:
        displayError("invalid package manager \"" & p.values["pkgr"] &
          "\" (expected nimble|clue)", quitProcess = true)
      buildCommand(
        platform = if p.positionals.len > 0: checkPlatform(p.positionals[0]) else: "",
        pkgr = p.values.getOrDefault("pkgr", "clue"),
        release = p.flags.getOrDefault("release", false),
        extra = p.extras)
    of "run":
      if p.positionals.len < 1 or p.positionals.len > 2:
        displayError("usage: nkit run <ios|macos> [device] [--udid id]",
          quitProcess = true)
      runCommand(
        platform = checkPlatform(p.positionals[0]),
        device = if p.positionals.len > 1: p.positionals[1] else: "",
        udid = p.values.getOrDefault("udid", ""))
    of "devices":
      if p.positionals.len > 0:
        displayError("usage: nkit devices [--available]",
          quitProcess = true)
      devicesCommand(available = p.flags.getOrDefault("available", false))
    of "runtimes":
      if p.positionals.len < 1:
        displayError("usage: nkit runtimes <list|install <name>>",
          quitProcess = true)
      case p.positionals[0]
      of "list":
        if p.positionals.len > 1:
          displayError("usage: nkit runtimes list", quitProcess = true)
        runtimesListCommand()
      of "install":
        if p.positionals.len != 2:
          displayError("usage: nkit runtimes install <name>",
            quitProcess = true)
        runtimesInstallCommand(p.positionals[1])
      else:
        displayError("unknown runtimes command \"" & p.positionals[0] &
          "\" (expected list|install)", quitProcess = true)
    of "logs":
      if p.positionals.len != 1:
        displayError("usage: nkit logs <ios|macos> [--udid id]",
          quitProcess = true)
      logsCommand(platform = checkPlatform(p.positionals[0]),
        udid = p.values.getOrDefault("udid", ""))
    of "bundle":
      if p.positionals.len > 1:
        displayError("usage: nkit bundle [app] [options]",
          quitProcess = true)
      if "format" in p.values and
          p.values["format"] notin ["ULFO", "UDZO", "UDBZ"]:
        displayError("invalid format \"" & p.values["format"] &
          "\" (expected ULFO|UDZO|UDBZ)", quitProcess = true)
      if "fs" in p.values and p.values["fs"] notin ["HFS+", "APFS"]:
        displayError("invalid filesystem \"" & p.values["fs"] &
          "\" (expected HFS+|APFS)", quitProcess = true)
      bundleCommand(BundleOpts(
        app: if p.positionals.len > 0: p.positionals[0] else: "",
        files: p.listValues(["f", "file"]),
        dirs: p.listValues(["d", "dir"]),
        outPath: p.singleValue(["out", "o"]),
        volname: p.values.getOrDefault("volname", ""),
        format: p.values.getOrDefault("format", ""),
        fs: p.values.getOrDefault("fs", ""),
        noApplications: p.flags.getOrDefault("no-applications", false),
        pkg: p.flags.getOrDefault("pkg", false),
        sign: p.values.getOrDefault("sign", "")))
    of "clean":
      if p.positionals.len > 0:
        displayError("usage: nkit clean", quitProcess = true)
      cleanCommand()
    of "version":
      if p.positionals.len > 0 or p.extras.len > 0:
        displayError("usage: nkit version", quitProcess = true)
      echo nkitVersion
    else:
      displayError("unknown command \"" & cmd &
        "\" (see 'nkit --help')", quitProcess = true)

  main()

else:
  import nkit/foundation/geometry
  import nkit/foundation/color
  import nkit/foundation/keyboard
  import nkit/foundation/event
  import nkit/foundation/dispatcher
  import nkit/foundation/id_allocator
  import nkit/foundation/object_registry
  import nkit/foundation/event_emitter
  import nkit/placement
  import nkit/positioning_strategy
  import nkit/application
  import nkit/window
  import nkit/window_registry
  import nkit/window_manager
  import nkit/display
  import nkit/display_manager
  import nkit/app_info
  import nkit/device_info
  import nkit/url_opener
  import nkit/storage
  import nkit/preferences
  import nkit/secure_storage
  import nkit/accessibility_manager
  import nkit/launch_at_login
  import nkit/dialog
  import nkit/message_dialog
  import nkit/menu
  import nkit/tray_icon
  import nkit/tray_manager
  import nkit/image
  import nkit/keyboard_monitor
  import nkit/mouse_monitor
  import nkit/clipboard
  import nkit/file_dialog
  import nkit/alert
  import nkit/drag_drop
  import nkit/notifications
  import nkit/shortcut
  import nkit/shortcut_manager
  when defined(macosx) and not defined(ios):
    import nkit/dock
    import nkit/menubar
    import nkit/gui/table
    import nkit/gui/outline
  import nkit/gui/view
  import nkit/gui/theme
  import nkit/gui/button
  import nkit/gui/label
  import nkit/gui/separator
  import nkit/gui/input
  import nkit/gui/textarea
  import nkit/gui/switch_widget
  import nkit/gui/slider
  import nkit/gui/progress
  import nkit/gui/segmented
  import nkit/gui/select
  import nkit/gui/datepicker
  import nkit/gui/colorwell
  import nkit/gui/imageview
  import nkit/gui/stack
  import nkit/gui/scroll
  import nkit/gui/webview
  import nkit/gui/card
  import nkit/gui/badge
  import nkit/gui/tabs
  import nkit/gui/tabbed
  import nkit/gui/tabstrip
  import nkit/gui/avatar
  import nkit/gui/accordion
  import nkit/gui/appdsl
  import nkit/gui/appdsl_cocoa
  import nkit/gui/hover_router
  import nkit/gui/sidebar
  import nkit/gui/sugar
  import nkit/gui/toast
  import nkit/gui/layout
  import nkit/gui/popover
  import nkit/gui/split_view
  import nkit/gui/toolbar
  import nkit/gui/animate

  export geometry, color, keyboard, event, dispatcher
  export id_allocator, object_registry, event_emitter
  export placement, positioning_strategy
  export application
  export window, window_registry, window_manager
  export display, display_manager
  export app_info, device_info, url_opener
  export storage, preferences, secure_storage
  export accessibility_manager, launch_at_login
  export dialog, message_dialog
  export menu, tray_icon, tray_manager
  export image, keyboard_monitor, mouse_monitor
  export clipboard, file_dialog, drag_drop, notifications, alert
  export shortcut, shortcut_manager
  when defined(macosx) and not defined(ios):
    export dock
    export menubar
    export table
    export outline
  export view, theme
  export button, label, separator
  export input, textarea, switch_widget, slider
  export progress, segmented, select, datepicker, imageview
  export colorwell
  export stack, scroll, webview, card, badge, tabs, tabbed, tabstrip, avatar
  export accordion
  export hover_router
  export sidebar, sugar, toast
  export popover, split_view, toolbar, animate
  export layout

  when defined(ios):
    import nkit/platform/ios/uifunctions
    import nkit/platform/ios/dispatcher_ios
    export uifunctions, dispatcher_ios
  elif defined(macosx):
    import nkit/platform/macos/nsfunctions
    import nkit/platform/macos/dispatcher_macos
    export nsfunctions, dispatcher_macos
