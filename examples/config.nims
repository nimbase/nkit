switch("path", "$projectDir/../src")

# Unbundled macOS executables run in low-resolution mode (backing
# scale 1.0) unless the binary carries an Info.plist. Retina dev
# windows would then rasterize at 1x and upscale, which reads as soft
# or pixelated text. Embed the plist so AppKit gives these examples a
# 2x backing store, matching shipped .app bundles.
when defined(macosx):
  switch("passL", "-Wl,-sectcreate,__TEXT,__info_plist," &
    thisDir() & "/../src/nkit/platform/macos/dev_info.plist")
