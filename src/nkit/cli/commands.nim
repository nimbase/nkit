import std/[os, strutils]
import ./style
import ./project
import ./ios
import ./assets
import ./scaffold
import ./dmg
import ./pkg

## Implementations of the nkit CLI commands, loaded by src/nkit.nim
## inside its `when isMainModule` branch. std-only: no kapsis.

export style

proc platformFromValue(s: string): Platform =
  try:
    result = parsePlatform(s)
  except ValueError as e:
    displayError(e.msg, quitProcess = true)

proc resolvePlatform*(platform: string): Platform =
  ## Platform for build; omitted means the host desktop target.
  if platform.len > 0:
    platformFromValue(platform)
  else:
    defaultDesktopPlatform()

proc requirePlatform*(platform: string): Platform =
  ## Platform for run/logs; required, must be a known simulator target.
  if platform.len == 0:
    displayError("platform is required (expected ios|macos)",
      quitProcess = true)
  platformFromValue(platform)

proc packageManagerFromValue*(pkgr: string): string =
  ## Resolves --pkgr; falls back to clue when omitted
  result = if pkgr.len > 0: pkgr else: "clue"
  if result notin ["nimble", "clue"]:
    displayError("unsupported package manager: " & result, quitProcess = true)

proc forwardExtras*(extra: seq[string]): string =
  ## Rejoins unknown flags into a nimble argument suffix
  for e in extra:
    result.add(" " & e)

proc loadCurrentProject(): tuple[cfg: ProjectConfig, dir: string] =
  let cfgPath = findProjectConfig()
  result.cfg = loadProjectConfig(cfgPath)
  result.dir = parentDir(absolutePath(cfgPath))

proc initCommand*(name = "", here = false) =
  let interactive = stdinIsTty()
  var projectName = name
  if projectName.len == 0 and interactive:
    projectName = prompt("Project name")
  if projectName.len == 0:
    displayError("project name is required", quitProcess = true)

  let rootDir =
    if here: getCurrentDir()
    else: getCurrentDir() / projectName
  if here:
    projectName = splitFile(rootDir).name

  if dirExists(rootDir) and not here:
    displayError("directory already exists: " & rootDir, quitProcess = true)

  let description =
    if interactive:
      prompt("Description", default = "A native app built with nkit")
    else:
      "A native app built with nkit"
  let author =
    if interactive: prompt("Author")
    else: ""

  scaffoldProject(rootDir, projectName, "0.1.0", description, author)
  displaySuccess("created project " & projectName & " in " & rootDir)
  display("next steps:")
  display("  cd " & (if here: "." else: projectName))
  display("  nkit build ios")

proc removeLegacyFlatBundle(platform: Platform, outDir,
                              appName: string) =
  ## Drops leftovers of the pre-Contents macOS layout (Info.plist, binary
  ## and Resources at the bundle root) so stale files never shadow the new
  ## Contents/ payload.
  if platform != pfMacos:
    return
  let bundle = appBundlePath(platform, outDir, appName)
  let legacyPlist = bundle / "Info.plist"
  if fileExists(legacyPlist):
    removeFile(legacyPlist)
  let legacyExe = bundle / appName
  if fileExists(legacyExe):
    removeFile(legacyExe)
  let legacyRes = bundle / "Resources"
  if dirExists(legacyRes):
    removeDir(legacyRes)

proc buildCommand*(platform = "", pkgr = "clue", release = false,
                   extra: seq[string] = @[]) =
  let resolved = resolvePlatform(platform)
  let pkgman = packageManagerFromValue(pkgr)
  let (cfg, projectDir) = loadCurrentProject()
  setCurrentDir(projectDir)

  let outDir = "build"
  if resolved == pfLinux:
    createDir(outDirFor(resolved, outDir))
  elif resolved == pfMacos:
    # Standard Contents/ layout: the compiler target dir must exist before
    # clue appends the binary name inside it.
    createDir(parentDir(executablePath(resolved, outDir, cfg.name)))
    removeLegacyFlatBundle(resolved, outDir, cfg.name)
  else:
    createDir(appBundlePath(resolved, outDir, cfg.name))

  case resolved
  of pfIos:
    displayInfo("resolving iOS Simulator SDK")
    let sdk = resolveSimulatorSdk()
    upsertPlatformConfig(pfIos, cfg, sdk)
    displayInfo("building " & cfg.name & " for iOS Simulator")
    let nimArgs =
      if pkgman == "clue":
        @["-o:\"" & clueBuildTarget(pfIos, outDir, cfg.name) & "\""]
      else:
        composeNimArgs(pfIos, cfg, sdk, outDir, release)
    let cmd = pkgman & " build " & join(nimArgs, " ") & forwardExtras(extra)
    if runStreaming(cmd) != 0:
      displayError("build failed", quitProcess = true)
  of pfMacos:
    upsertPlatformConfig(pfMacos, cfg, "")
    displayInfo("building " & cfg.name & " for macOS")
    let nimArgs =
      if pkgman == "clue":
        @["-o:\"" & clueBuildTarget(pfMacos, outDir, cfg.name) & "\""]
      else:
        composeNimArgs(pfMacos, cfg, "", outDir, release)
    let cmd = pkgman & " build " &
      join(nimArgs, " ") &
      forwardExtras(extra)
    if runStreaming(cmd) != 0:
      displayError("build failed", quitProcess = true)
  of pfLinux:
    upsertPlatformConfig(pfLinux, cfg, "")
    displayInfo("building " & cfg.name & " for Linux")
    let nimArgs =
      if pkgman == "clue":
        @["-o:\"" & clueBuildTarget(pfLinux, outDir, cfg.name) & "\""]
      else:
        composeNimArgs(pfLinux, cfg, "", outDir, release)
    let cmd = pkgman & " build " & join(nimArgs, " ") & forwardExtras(extra)
    if runStreaming(cmd) != 0:
      displayError("build failed", quitProcess = true)

  if resolved != pfLinux:
    # Bundle resources (macOS/iOS only): assets land in Resources/
    # preserving their project-relative paths; an icon is installed at
    # the Resources root and published via CFBundleIconFile.
    var iconName = ""
    if cfg.assets.len > 0 or cfg.icon.len > 0:
      let resDir = resourcesDirFor(resolved, outDir, cfg.name)
      createDir(resDir)
      if cfg.assets.len > 0:
        try:
          let copied = copyAssets(projectDir, cfg.assets, resDir)
          displayInfo("bundled " & $copied & " asset file(s)")
        except ValueError as e:
          displayError(e.msg, quitProcess = true)
      if cfg.icon.len > 0:
        try:
          iconName = installIcon(projectDir, cfg.icon, resDir)
          displayInfo("set application icon: " & iconName)
        except ValueError as e:
          displayError(e.msg, quitProcess = true)
        except IOError as e:
          displayError(e.msg, quitProcess = true)
        except OSError as e:
          displayError(e.msg, quitProcess = true)
    writeFile(infoPlistPath(resolved, outDir, cfg.name),
      renderInfoPlist(cfg.name, cfg.ios.bundle_id, cfg.version, iconName,
        isiOS = resolved == pfIos))
    if resolved == pfMacos:
      # PkgInfo marks the bundle type/creator (APPL????), like Xcode builds.
      writeFile(contentsDirFor(resolved, outDir, cfg.name) / "PkgInfo",
        "APPL????")

  let bundleExe = executablePath(resolved, outDir, cfg.name)
  if not fileExists(bundleExe):
    # clue places binaries in a subdirectory under the -o: path;
    # relocate into the bundle ourselves.
    let nested = bundleExe / cfg.name
    if fileExists(nested):
      if dirExists(bundleExe):
        # clue treated the -o: path itself as a directory (macOS target);
        # collapse it so the bundle executable is a file, not a folder.
        let staged = bundleExe & ".bin"
        moveFile(nested, staged)
        removeDir(bundleExe)
        moveFile(staged, bundleExe)
      else:
        moveFile(nested, bundleExe)
    elif fileExists(cfg.name):
      moveFile(cfg.name, bundleExe)
    else:
      displayError("compiler exited 0 but no binary was produced",
        quitProcess = true)
  displaySuccess("built " & appBundlePath(resolved, outDir, cfg.name))

proc runCommand*(platform: string, device = "", udid = "") =
  let resolved = requirePlatform(platform)
  let (cfg, _) = loadCurrentProject()
  case resolved
  of pfIos:
    var target = udid
    if target.len == 0:
      if device.len > 0:
        try:
          target = resolveSimulatorUdid(device)
        except ValueError as e:
          displayError(e.msg &
            "; or install a runtime: nkit runtimes.install \"iOS 18\"",
            quitProcess = true)
      else:
        target = "booted"
    let bundle = appBundlePath(pfIos, "build", cfg.name)
    displayInfo("installing " & bundle & " on " & target)
    ensureBooted(target)
    if installAppBundle(target, bundle) != 0:
      displayError("failed to install " & bundle, quitProcess = true)
    if launchApp(target, cfg.ios.bundle_id) != 0:
      displayError("failed to launch " & cfg.ios.bundle_id,
        quitProcess = true)
    discard runStreaming("open -a Simulator")
    displaySuccess("launched " & cfg.ios.bundle_id &
      " (stream logs: nkit logs ios)")
  of pfMacos:
    openMacApp(appBundlePath(pfMacos, "build", cfg.name))
  of pfLinux:
    let bin = executablePath(pfLinux, "build", cfg.name)
    displayInfo("running " & bin)
    if runLinuxApp(bin) != 0:
      displayError("failed to run " & bin, quitProcess = true)

proc logsCommand*(platform: string, udid = "") =
  let resolved = requirePlatform(platform)
  if resolved != pfIos:
    displayError("log streaming is only available for the iOS simulator",
      quitProcess = true)
  let (cfg, _) = loadCurrentProject()
  let target = if udid.len > 0: udid else: "booted"
  discard streamLogs(target, cfg.name)

proc devicesCommand*(available = false) =
  ## Lists iOS Simulator devices known to Xcode
  discard listSimulatorDevices(available)

proc runtimesListCommand*() =
  ## Prints the simulator runtimes installed on this machine
  displayInfo("installed simulator runtimes:")
  if listSimulatorRuntimes() != 0:
    displayError("failed to list simulator runtimes", quitProcess = true)

proc runtimesInstallCommand*(name: string) =
  ## Downloads a runtime like "iOS 18" or "watchOS 10"; prefers xcodes
  ## and xcversion, falls back to `xcodebuild -downloadPlatform`
  displayInfo("downloading simulator runtime: " & name &
    (if runtimeInstallerTool().len == 0:
      " (via xcodebuild -downloadPlatform)" else: ""))
  if installSimulatorRuntime(name) != 0:
    displayError("runtime installation failed", quitProcess = true)
  displaySuccess("installed " & name & "; refresh with: nkit devices --available")

type BundleOpts* = object
  app*: string
  files*: seq[string]
  dirs*: seq[string]
  outPath*: string
  volname*: string
  format*: string
  fs*: string
  noApplications*: bool
  pkg*: bool
  sign*: string

proc bundleCommand*(o: BundleOpts) =
  when not defined(macosx):
    displayError("nkit bundle is only supported on macOS", quitProcess = true)
  else:
    # packaging is driven by an .app on disk rather than by nkit.yaml, so it
    # works in any directory holding a built app
    var appBundle = o.app
    var outPath, volName, imageFormat, fs: string
    var entries: seq[VolumeEntry]
    try:
      if appBundle.len == 0:
        appBundle = discoverAppBundle()
      if appBundle.len == 0:
        displayError("no app bundle found under " &
          outDirFor(pfMacos, "build") &
          "; run `nkit build macos` first, or name one: nkit bundle App.app",
          quitProcess = true)
      if not dirExists(appBundle):
        displayError("no app bundle at " & appBundle, quitProcess = true)
      outPath =
        if o.outPath.len > 0: o.outPath
        else: defaultDmgPath(appBundle)
      volName =
        if o.volname.len > 0: o.volname
        else: appNameFrom(appBundle)
      imageFormat = o.format
      fs = o.fs
      entries = volumeEntries(appBundle, o.files, o.dirs)
    except ValueError as e:
      displayError(e.msg, quitProcess = true)

    let
      appName = appNameFrom(appBundle)
      stageDir = stagePath(parentDir(outPath), appName)

    if o.pkg:
      # installer packaging is project-driven: identifier and version come
      # from nkit.yaml, so --pkg only works inside a project directory;
      # plain `nkit bundle` keeps working on any .app with no config
      var cfg = ProjectConfig()
      try:
        cfg = loadCurrentProject().cfg
      except IOError:
        displayError("nkit bundle --pkg needs a nkit.yaml for the " &
          "package identifier and version; run it inside a project " &
          "directory (see `nkit init`)", quitProcess = true)
      except ValueError as e:
        displayError(e.msg, quitProcess = true)
      let
        pkgPath = pkgPathFor(outPath, appName)
        signIdentity = o.sign
      displayInfo("building installer package " & pkgPath)
      if buildPkg(appBundle, cfg.ios.bundle_id, cfg.version, pkgPath,
                   signIdentity) != 0:
        displayError("pkgbuild failed to create " & pkgPath,
          quitProcess = true)
      let pkgLabel = pkgPath.splitPath.tail
      for e in entries:
        if e.label == pkgLabel:
          displayError(pkgLabel & " is provided twice (the installer " &
            "package and " & e.source &
            "); the volume root cannot hold both", quitProcess = true)
      entries.add VolumeEntry(source: pkgPath, label: pkgLabel)
      displayInfo("added " & pkgLabel & " to the volume")

    displayInfo("staging " & $entries.len & " items in " & stageDir)
    discard stageVolume(stageDir, entries, not o.noApplications)

    displayInfo("creating " & outPath)
    if createDmg(stageDir, volName, outPath, imageFormat, fs) != 0:
      displayError("hdiutil failed to create " & outPath, quitProcess = true)
    displaySuccess("created " & outPath)
    display("mount it with: open " & outPath)

proc cleanCommand*() =
  removeDir("build")
  displaySuccess("removed build directory")
