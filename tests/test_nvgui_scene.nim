import unittest
import nvg
import nkit/nvgui
import nkit/foundation/geometry as kitgeo

suite "nvgui scene: layout + retained paint + immediate hook":
  test "row of two boxes places side by side and paints fills":
    let left = nvgLeaf(100, 60)
    discard left.setFill(rgb(255u8, 0u8, 0u8))
    let right = nvgLeaf(80, 60)
    discard right.setFill(rgb(0u8, 0u8, 255u8))
    let root = nvgRow(left, right)
    discard root.spacing(10.0)

    let headless = newNvgHeadless(200, 80, root)
    headless.clear(rgb(255u8, 255u8, 255u8))
    headless.frame()

    check left.frame.x == 0.0
    check left.frame.width == 100.0
    check right.frame.x == 110.0
    check right.frame.width == 80.0

    # Spot-check interior pixels (y-down, no flip in headless host).
    let pl = headless.getPixel(50, 30)
    check pl.r > 0.9 and pl.g < 0.1 and pl.b < 0.1
    let pr = headless.getPixel(150, 30)
    check pr.b > 0.9 and pr.r < 0.1
    let bg = headless.getPixel(195, 70)
    check bg.r > 0.9 and bg.g > 0.9 and bg.b > 0.9

  test "immediate drawProc runs inside retained node":
    var ran = false
    let box = nvgLeaf(120, 40)
    discard box.setFill(rgb(0u8, 0u8, 0u8))
    discard box.onDraw(proc(c: Canvas, r: kitgeo.Rectangle) =
      ran = true
      c.fillCircle(r.x + 10.0, r.y + 20.0, 8.0, rgb(0u8, 255u8, 0u8)))
    let headless = newNvgHeadless(140, 60, box)
    headless.clear(rgb(255u8, 255u8, 255u8))
    headless.frame()
    check ran
    let dot = headless.getPixel(10, 20)
    check dot.g > 0.9 and dot.r < 0.1

  test "hitTest returns topmost deepest node":
    let a = nvgLeaf(100, 100)
    let b = nvgLeaf(50, 50)
    let root = nvgRow(a, b)
    let headless = newNvgHeadless(200, 120, root)
    headless.frame()
    # b starts at x=100 (no spacing)
    check root.hitTest(10, 10) == a
    check root.hitTest(120, 10) == b
    check root.hitTest(199, 119).isNil == false
    check root.hitTest(199, 119) == root or
      root.hitTest(199, 119) == b or
      root.hitTest(199, 119) == a

  test "retina scale paints layout points at device pixels":
    # Simulates a 2x backing store: layout runs in points (200x80),
    # paint scales to the 400x160 device canvas. A point rect must
    # land on device pixels at 2x coordinates.
    let left = nvgLeaf(100, 60)
    discard left.setFill(rgb(255u8, 0u8, 0u8))
    let root = nvgRow(left)
    var c = newCanvas(400, 160)
    c.setPixelRatio(2.0)
    c.clear(rgb(255u8, 255u8, 255u8))
    renderScene(c, root, 200.0, 80.0, 2.0)
    # Point rect (0,0,100,60) -> device (0,0,200,120).
    let inside = c.surface.getPixel(150, 90)
    check inside.r > 0.9 and inside.g < 0.1 and inside.b < 0.1
    let outside = c.surface.getPixel(250, 90)
    check outside.r > 0.9 and outside.g > 0.9 and outside.b > 0.9
    # Frames stay in points (hit-testing uses view coordinates).
    check left.frame.width == 100.0

  test "dirty flag tracks subtree mutations":
    let leaf = nvgLeaf(10, 10)
    let root = nvgRow(leaf)
    check isDirtyTree(root) # fresh nodes start dirty
    let headless = newNvgHeadless(100, 60, root)
    headless.frame()
    check not isDirtyTree(root)
    discard leaf.setFill(rgb(255u8, 0u8, 0u8))
    check isDirtyTree(root)
    check isDirtyTree(leaf)
    headless.frame()
    check not isDirtyTree(root)
