import AppKit

/// Every icon in the maker's menubar apps, drawn in code on one grid so they read as one family:
/// a 24-unit square with a 2-unit margin, one 1.75-unit stroke with round caps and joins, and
/// rounded corners. Outline at rest; a filled form only shows a state. Images are templates, so
/// macOS tints them for light, dark and tinted menu bars. The same file ships in each app; change them together.
enum Glyph: String, CaseIterable {
  case moonStar, horizon, horizonPaused, viewfinderBubble
  case gear, cup, eye, bell, pauseCircle, keyboard, viewfinder, shareUp, saveDown, copy, pencil, dragHandle, move
  case check, warning, info, close, lockShield, arrowUp, cursorRays, screenRecord
  case undo, redo, arrowUpRight, box, highlighter, marker, text, redact, menuBarSections, windowHalves
  case play, speaker, speakerWave, posture, plug
  case sun, sunDimmed, location, sunHorizon, stop

  static let grid: CGFloat = 24
  static let stroke: CGFloat = 1.75
  /// A status item's image is this many points square, and every icon's ink fills the same `menuBarInk` square
  /// inside it with the same `menuBarStroke`, so the maker's icons sit in the menu bar at one size and one weight.
  static let menuBarSide: CGFloat = 18
  static let menuBarInk: CGFloat = 15
  static let menuBarStroke: CGFloat = 1.5

  /// The icon as a square template image `size` points wide.
  func image(_ size: CGFloat, filled: Bool = false, label: String? = nil) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
      self.draw(in: rect, filled: filled)
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = label
    return image
  }

  /// The icon for a status item: its ink scaled to `menuBarInk` and centered, with a `menuBarStroke` line.
  func menuBarImage(filled: Bool = false, label: String? = nil) -> NSImage {
    let ink = inkBounds(filled)
    let scale = Self.menuBarInk / max(ink.width, ink.height)
    let image = NSImage(size: NSSize(width: Self.menuBarSide, height: Self.menuBarSide), flipped: false) { rect in
      NSGraphicsContext.saveGraphicsState()
      let transform = NSAffineTransform()
      transform.translateX(by: rect.midX - ink.midX * scale, yBy: rect.midY - ink.midY * scale)
      transform.scale(by: scale)
      transform.concat()
      NSColor.black.set()
      self.shape(filled, Self.menuBarStroke / scale)
      NSGraphicsContext.restoreGraphicsState()
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = label
    return image
  }

  /// The part of the 24-unit grid the icon inks, found by drawing it once into a small bitmap.
  private func inkBounds(_ filled: Bool) -> NSRect {
    let perUnit = 4
    let side = Int(Self.grid) * perUnit
    let whole = NSRect(x: 0, y: 0, width: Self.grid, height: Self.grid)
    guard let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: side * 4, bitsPerPixel: 32),
      let context = NSGraphicsContext(bitmapImageRep: bitmap), let pixels = bitmap.bitmapData
    else { return whole }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    draw(in: NSRect(x: 0, y: 0, width: side, height: side), filled: filled)
    context.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    var (top, bottom, left, right) = (side, -1, side, -1)
    for row in 0..<side {
      for column in 0..<side where pixels[(row * side + column) * 4 + 3] > 0 {
        (top, bottom) = (min(top, row), max(bottom, row))
        (left, right) = (min(left, column), max(right, column))
      }
    }
    guard bottom >= 0 else { return whole }
    let unit = CGFloat(perUnit)
    return NSRect(x: CGFloat(left) / unit, y: CGFloat(side - 1 - bottom) / unit,
                  width: CGFloat(right - left + 1) / unit, height: CGFloat(bottom - top + 1) / unit)
  }

  /// Draws the icon in black, scaled to fill `rect`, into the current context.
  func draw(in rect: NSRect, filled: Bool = false) {
    NSGraphicsContext.saveGraphicsState()
    let scale = min(rect.width, rect.height) / Self.grid
    let transform = NSAffineTransform()
    transform.translateX(by: rect.midX - Self.grid * scale / 2, yBy: rect.midY - Self.grid * scale / 2)
    transform.scale(by: scale)
    transform.concat()
    NSColor.black.set()
    shape(filled, Self.stroke)
    NSGraphicsContext.restoreGraphicsState()
  }

  private func shape(_ filled: Bool, _ weight: CGFloat) {
    switch self {
    case .moonStar, .horizon, .horizonPaused, .viewfinderBubble, .gear, .cup, .eye, .bell:
      drawTime(filled, weight)
    case .pauseCircle, .keyboard, .viewfinder, .shareUp, .saveDown, .copy, .pencil, .dragHandle, .move:
      drawTool(filled, weight)
    case .check, .warning, .info, .close, .lockShield, .arrowUp, .cursorRays, .screenRecord:
      drawSignal(filled, weight)
    case .undo, .redo, .arrowUpRight, .box, .highlighter, .marker, .text, .redact, .menuBarSections, .windowHalves:
      drawEdit(filled, weight)
    case .play, .speaker, .speakerWave, .posture, .plug, .sun, .sunDimmed, .location, .sunHorizon, .stop:
      drawMedia(filled, weight)
    }
  }

  /// The prayer, break and eye marks.
  private func drawTime(_ filled: Bool, _ weight: CGFloat) {
    switch self {
    case .moonStar:
      let moon = crescent(NSPoint(x: 11, y: 12), 8.5, NSPoint(x: 15.5, y: 14.5), 6.8)
      filled ? moon.fill() : pen(moon, weight)
      star(NSPoint(x: 17.2, y: 17.6), 3.4)
    case .horizon:
      pen(arc(NSPoint(x: 12, y: 12), 9, from: 90, to: 360), weight)
      pen(line(7.5, 12, 16.5, 12), weight)
    case .horizonPaused:
      pen(arc(NSPoint(x: 12, y: 12), 9, from: 90, to: 360), weight)
      pen(line(9.75, 8.5, 9.75, 15.5), weight)
      pen(line(14.25, 8.5, 14.25, 15.5), weight)
    case .viewfinderBubble:
      corners(NSRect(x: 2.5, y: 2.5, width: 19, height: 19), leg: 5, weight)
      let bubble = rounded([(7, 9.5), (7, 17), (17, 17), (17, 9.5), (11.5, 9.5), (8.5, 6.5), (9, 9.5)], 2,
                           radii: [2, 2, 2, 2, 0.6, 0.6, 0.6])
      filled ? bubble.fill() : pen(bubble, weight)
    case .gear:
      var points: [(CGFloat, CGFloat)] = []
      for tooth in 0..<8 {
        let base = CGFloat(tooth) * 45
        for (angle, radius) in [(base - 17, 7.2), (base - 9, 9.6), (base + 9, 9.6), (base + 17, 7.2)] {
          points.append(polar(NSPoint(x: 12, y: 12), radius, angle))
        }
      }
      let body = rounded(points, 0.8)
      if filled {
        body.append(circle(12, 12, 3))
        body.windingRule = .evenOdd
        body.fill()
      } else {
        pen(body, weight)
        pen(circle(12, 12, 3), weight)
      }
    case .cup:
      let body = rounded([(4.5, 17), (16.5, 17), (15.5, 7), (5.5, 7)], 0.6, radii: [0.6, 0.6, 2.5, 2.5])
      filled ? body.fill() : pen(body, weight)
      pen(arc(NSPoint(x: 16.2, y: 13), 2.8, from: 90, to: -60, clockwise: true), weight)
      pen(line(3.5, 3.5, 17.5, 3.5), weight)
    case .eye:
      let lid = NSBezierPath()
      lid.move(to: NSPoint(x: 2, y: 12))
      lid.curve(to: NSPoint(x: 22, y: 12), controlPoint1: NSPoint(x: 6.5, y: 19.5), controlPoint2: NSPoint(x: 17.5, y: 19.5))
      lid.curve(to: NSPoint(x: 2, y: 12), controlPoint1: NSPoint(x: 17.5, y: 4.5), controlPoint2: NSPoint(x: 6.5, y: 4.5))
      lid.close()
      pen(lid, weight)
      filled ? circle(12, 12, 3.4).fill() : pen(circle(12, 12, 3.2), weight)
    case .bell:
      let bell = NSBezierPath()
      bell.move(to: NSPoint(x: 4, y: 7.5))
      bell.line(to: NSPoint(x: 20, y: 7.5))
      bell.curve(to: NSPoint(x: 17.5, y: 11.5), controlPoint1: NSPoint(x: 18.4, y: 8.8), controlPoint2: NSPoint(x: 17.5, y: 10))
      bell.line(to: NSPoint(x: 17.5, y: 14))
      bell.curve(to: NSPoint(x: 12, y: 20), controlPoint1: NSPoint(x: 17.5, y: 17.4), controlPoint2: NSPoint(x: 15.2, y: 20))
      bell.curve(to: NSPoint(x: 6.5, y: 14), controlPoint1: NSPoint(x: 8.8, y: 20), controlPoint2: NSPoint(x: 6.5, y: 17.4))
      bell.line(to: NSPoint(x: 6.5, y: 11.5))
      bell.curve(to: NSPoint(x: 4, y: 7.5), controlPoint1: NSPoint(x: 6.5, y: 10), controlPoint2: NSPoint(x: 5.6, y: 8.8))
      bell.close()
      filled ? bell.fill() : pen(bell, weight)
      pen(arc(NSPoint(x: 12, y: 6), 2.2, from: 200, to: 340), weight)
      pen(line(12, 20, 12, 21.5), weight)
    default:
      preconditionFailure("shape never sends \(self) to drawTime")
    }
  }

  /// Capture and file tools.
  private func drawTool(_ filled: Bool, _ weight: CGFloat) {
    switch self {
    case .pauseCircle:
      ring(filled, weight) { pen(line(9.75, 8.5, 9.75, 15.5), weight); pen(line(14.25, 8.5, 14.25, 15.5), weight) }
    case .keyboard:
      let frame = rounded([(2.5, 5.5), (2.5, 18.5), (21.5, 18.5), (21.5, 5.5)], 2.5)
      pen(frame, weight)
      for y in [15.0, 12.0] { for x in stride(from: 6.25, through: 17.75, by: 2.875) { circle(x, y, 1.05).fill() } }
      pen(line(8, 8.75, 16, 8.75), weight)
    case .viewfinder:
      corners(NSRect(x: 2.5, y: 2.5, width: 19, height: 19), leg: 5, weight)
      filled ? circle(12, 12, 3.5).fill() : pen(circle(12, 12, 3.5), weight)
    case .shareUp:
      pen(rounded([(8.5, 14.5), (4.5, 14.5), (4.5, 3), (19.5, 3), (19.5, 14.5), (15.5, 14.5)], 2.5, open: true), weight)
      pen(line(12, 8.5, 12, 21), weight)
      pen(polyline([(8, 17), (12, 21), (16, 17)]), weight)
    case .saveDown:
      pen(rounded([(8.5, 14.5), (4.5, 14.5), (4.5, 3), (19.5, 3), (19.5, 14.5), (15.5, 14.5)], 2.5, open: true), weight)
      pen(line(12, 21, 12, 8.5), weight)
      pen(polyline([(8, 12.5), (12, 8.5), (16, 12.5)]), weight)
    case .copy:
      pen(rounded([(8.5, 2.5), (8.5, 16.5), (20.5, 16.5), (20.5, 2.5)], 2.5), weight)
      pen(rounded([(3.5, 8.5), (3.5, 21.5), (15.5, 21.5), (15.5, 19.5)], 2.5, open: true, radii: [0, 2.5, 2.5, 0]), weight)
      pen(line(3.5, 8.5, 3.5, 10.5), weight)
    case .pencil:
      let body = rounded([(3.5, 3.5), (3.5, 8), (15.5, 20), (20, 15.5), (8, 3.5)], 1, radii: [0.4, 1, 2, 2, 1])
      filled ? body.fill() : pen(body, weight)
      pen(line(13, 17.5, 17.5, 13), weight)
    case .dragHandle:
      for y in [7.0, 12.0, 17.0] { for x in [7.0, 12.0, 17.0] { circle(x, y, 1.95).fill() } }
    case .move:
      pen(line(12, 3, 12, 21), weight)
      pen(line(3, 12, 21, 12), weight)
      pen(polyline([(9, 18), (12, 21), (15, 18)]), weight)
      pen(polyline([(9, 6), (12, 3), (15, 6)]), weight)
      pen(polyline([(6, 9), (3, 12), (6, 15)]), weight)
      pen(polyline([(18, 9), (21, 12), (18, 15)]), weight)
    default:
      preconditionFailure("shape never sends \(self) to drawTool")
    }
  }

  /// Status marks and pointers.
  private func drawSignal(_ filled: Bool, _ weight: CGFloat) {
    switch self {
    case .check:
      ring(filled, weight) { pen(polyline([(7.75, 12.25), (10.75, 9.25), (16.25, 14.75)]), weight) }
    case .warning:
      let triangle = rounded([(12, 21), (22, 3.5), (2, 3.5)], 2.2)
      mark(filled, weight, triangle) {
        pen(line(12, 14.5, 12, 10.25), weight)
        circle(12, 7, 1.15).fill()
      }
    case .info:
      ring(filled, weight) {
        pen(line(12, 6.75, 12, 12.25), weight)
        circle(12, 16, 1.15).fill()
      }
    case .close:
      ring(filled, weight) { pen(line(9, 9, 15, 15), weight); pen(line(9, 15, 15, 9), weight) }
    case .lockShield:
      let shield = NSBezierPath()
      shield.move(to: NSPoint(x: 12, y: 21.5))
      shield.line(to: NSPoint(x: 19.5, y: 18.5))
      shield.line(to: NSPoint(x: 19.5, y: 12))
      shield.curve(to: NSPoint(x: 12, y: 2.5), controlPoint1: NSPoint(x: 19.5, y: 7), controlPoint2: NSPoint(x: 16, y: 4))
      shield.curve(to: NSPoint(x: 4.5, y: 12), controlPoint1: NSPoint(x: 8, y: 4), controlPoint2: NSPoint(x: 4.5, y: 7))
      shield.line(to: NSPoint(x: 4.5, y: 18.5))
      shield.close()
      mark(filled, weight, shield) {
        rounded([(9, 7.5), (9, 12), (15, 12), (15, 7.5)], 1).fill()
        pen(arc(NSPoint(x: 12, y: 12.5), 2, from: 0, to: 180), weight)
      }
    case .arrowUp:
      pen(line(12, 3.5, 12, 20.5), weight)
      pen(polyline([(6, 14.5), (12, 20.5), (18, 14.5)]), weight)
    case .cursorRays:
      let pointer = rounded([(9, 16.5), (9, 3), (12.2, 6.4), (14.6, 1.8), (16.8, 2.9), (14.5, 7.5), (19, 7.6)], 0.8)
      filled ? pointer.fill() : pen(pointer, weight)
      pen(line(6.25, 16.5, 3.5, 16.5), weight)
      pen(line(7.1, 19.1, 5.2, 21), weight)
      pen(line(9, 19.5, 9, 22), weight)
    case .screenRecord:
      pen(rounded([(2.5, 6.5), (2.5, 19.5), (21.5, 19.5), (21.5, 6.5)], 2.5), weight)
      pen(line(8.5, 3, 15.5, 3), weight)
      circle(12, 13, filled ? 3.6 : 3).fill()
    default:
      preconditionFailure("shape never sends \(self) to drawSignal")
    }
  }

  /// Editing tools.
  private func drawEdit(_ filled: Bool, _ weight: CGFloat) {
    switch self {
    case .undo:
      pen(turn(mirrored: false), weight)
      pen(polyline([(8.5, 18.5), (5, 15), (8.5, 11.5)]), weight)
    case .redo:
      pen(turn(mirrored: true), weight)
      pen(polyline([(15.5, 18.5), (19, 15), (15.5, 11.5)]), weight)
    case .arrowUpRight:
      pen(line(5.5, 5.5, 18, 18), weight)
      pen(polyline([(9.5, 18), (18, 18), (18, 9.5)]), weight)
    case .box:
      let box = rounded([(3, 5.5), (3, 18.5), (21, 18.5), (21, 5.5)], 2.5)
      filled ? box.fill() : pen(box, weight)
    case .menuBarSections:
      let bar = rounded([(2.5, 8), (2.5, 16), (21.5, 16), (21.5, 8)], 2.5)
      filled ? bar.fill() : pen(bar, weight)
      pen(line(14.5, 8, 14.5, 16), weight)
    case .windowHalves:
      let frame = rounded([(3, 4.5), (3, 19.5), (21, 19.5), (21, 4.5)], 2.5)
      filled ? frame.fill() : pen(frame, weight)
      pen(line(12, 4.5, 12, 19.5), weight)
    case .highlighter:
      NSGraphicsContext.saveGraphicsState()
      let tilt = NSAffineTransform()
      tilt.translateX(by: 12, yBy: 13)
      tilt.rotate(byDegrees: -40)
      tilt.translateX(by: -12, yBy: -13)
      tilt.concat()
      let body = rounded([(9, 10.5), (9, 21.5), (15, 21.5), (15, 10.5)], 1.5)
      filled ? body.fill() : pen(body, weight)
      pen(rounded([(9, 10.5), (10.5, 6.5), (13.5, 6.5), (15, 10.5)], 0.8, open: true), weight)
      NSGraphicsContext.restoreGraphicsState()
      pen(line(3.5, 3, 20.5, 3), weight)
    case .marker:
      ring(filled, weight) { pen(polyline([(10.25, 15), (12.5, 16.75), (12.5, 7.25)]), weight) }
    case .text:
      let frame = rounded([(3, 3), (3, 21), (21, 21), (21, 3)], 3)
      mark(filled, weight, frame) {
        pen(line(8, 16, 16, 16), weight)
        pen(line(12, 16, 12, 7.5), weight)
      }
    case .redact:
      let frame = rounded([(3, 5.5), (3, 18.5), (21, 18.5), (21, 5.5)], 2.5)
      NSGraphicsContext.saveGraphicsState()
      frame.addClip()
      for row in 0..<5 { for column in 0..<7 where (row + column) % 2 == 0 {
        NSBezierPath(rect: NSRect(x: 3 + CGFloat(column) * 3, y: 5 + CGFloat(row) * 3, width: 3, height: 3)).fill()
      } }
      NSGraphicsContext.restoreGraphicsState()
      pen(frame, weight)
    default:
      preconditionFailure("shape never sends \(self) to drawEdit")
    }
  }

  /// Sound, power and light.
  private func drawMedia(_ filled: Bool, _ weight: CGFloat) {
    switch self {
    case .play:
      ring(filled, weight) { rounded([(10, 8), (10, 16), (16.5, 12)], 1).fill() }
    case .speaker:
      let cone = rounded([(5, 9), (8.5, 9), (14, 4.5), (14, 19.5), (8.5, 15), (5, 15)], 1)
      filled ? cone.fill() : pen(cone, weight)
    case .speakerWave:
      let cone = rounded([(2, 9), (5.5, 9), (10.5, 4.8), (10.5, 19.2), (5.5, 15), (2, 15)], 1)
      filled ? cone.fill() : pen(cone, weight)
      for radius in [3.6, 7, 10.4] as [CGFloat] { pen(arc(NSPoint(x: 11, y: 12), radius, from: -40, to: 40), weight) }
    case .posture:
      pen(line(5, 20.5, 19, 20.5), weight)
      pen(line(12, 3.5, 12, 16), weight)
      pen(polyline([(7.5, 11.5), (12, 16), (16.5, 11.5)]), weight)
    case .plug:
      let body = rounded([(5.5, 16.5), (18.5, 16.5), (18.5, 12), (15, 8), (9, 8), (5.5, 12)], 1.5)
      filled ? body.fill() : pen(body, weight)
      for x in [9.0, 15.0] as [CGFloat] { pen(line(x, 16.5, x, 21), weight) }
      pen(line(12, 8, 12, 3), weight)
    case .sun:
      let disc = circle(12, 12, 4.4)
      filled ? disc.fill() : pen(disc, weight)
      for index in 0..<8 {
        let angle = CGFloat(index) * 45
        let (x1, y1) = polar(NSPoint(x: 12, y: 12), 7.6, angle), (x2, y2) = polar(NSPoint(x: 12, y: 12), 10, angle)
        pen(line(x1, y1, x2, y2), weight)
      }
    case .sunDimmed:
      let disc = circle(12, 12, 4.4)
      pen(disc, weight)
      NSGraphicsContext.saveGraphicsState()
      NSBezierPath(rect: NSRect(x: 0, y: 0, width: 24, height: 12)).addClip()
      disc.fill()
      NSGraphicsContext.restoreGraphicsState()
      for index in 0..<8 {
        let (x, y) = polar(NSPoint(x: 12, y: 12), 8.6, CGFloat(index) * 45)
        circle(x, y, 1.25).fill()
      }
    case .location:
      let pin = NSBezierPath()
      pin.move(to: NSPoint(x: 12, y: 2.5))
      pin.curve(to: NSPoint(x: 4.5, y: 14), controlPoint1: NSPoint(x: 8, y: 7), controlPoint2: NSPoint(x: 4.5, y: 10))
      pin.appendArc(withCenter: NSPoint(x: 12, y: 14), radius: 7.5, startAngle: 180, endAngle: 0, clockwise: true)
      pin.curve(to: NSPoint(x: 12, y: 2.5), controlPoint1: NSPoint(x: 19.5, y: 10), controlPoint2: NSPoint(x: 16, y: 7))
      pin.close()
      mark(filled, weight, pin) { pen(circle(12, 14, 2.6), weight) }
    case .sunHorizon:
      let dome = arc(NSPoint(x: 12, y: 8), 5, from: 0, to: 180)
      filled ? { dome.close(); dome.fill() }() : pen(dome, weight)
      for angle in [30, 90, 150] as [CGFloat] {
        let (x1, y1) = polar(NSPoint(x: 12, y: 8), 8, angle), (x2, y2) = polar(NSPoint(x: 12, y: 8), 10.5, angle)
        pen(line(x1, y1, x2, y2), weight)
      }
      pen(line(2.5, 8, 21.5, 8), weight)
      pen(line(7, 4, 17, 4), weight)
    case .stop:
      ring(filled, weight) { rounded([(9, 9), (9, 15), (15, 15), (15, 9)], 1).fill() }
    default:
      preconditionFailure("shape never sends \(self) to drawMedia")
    }
  }

  private func pen(_ path: NSBezierPath, _ weight: CGFloat) {
    path.lineWidth = weight
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    path.stroke()
  }

  /// A circle around `inner`; filled, the circle is solid and `inner` is cut out of it.
  private func ring(_ filled: Bool, _ weight: CGFloat, _ inner: () -> Void) {
    mark(filled, weight, circle(12, 12, 9.25), inner)
  }

  private func mark(_ filled: Bool, _ weight: CGFloat, _ outline: NSBezierPath, _ inner: () -> Void) {
    guard filled else {
      pen(outline, weight)
      inner()
      return
    }
    outline.fill()
    NSGraphicsContext.current?.compositingOperation = .clear
    inner()
    NSGraphicsContext.current?.compositingOperation = .sourceOver
  }

  private func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) -> NSBezierPath {
    polyline([(x1, y1), (x2, y2)])
  }

  private func polyline(_ points: [(CGFloat, CGFloat)]) -> NSBezierPath {
    let path = NSBezierPath()
    for (index, point) in points.enumerated() {
      let at = NSPoint(x: point.0, y: point.1)
      index == 0 ? path.move(to: at) : path.line(to: at)
    }
    return path
  }

  private func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(ovalIn: NSRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
  }

  private func arc(_ center: NSPoint, _ radius: CGFloat, from: CGFloat, to: CGFloat, clockwise: Bool = false) -> NSBezierPath {
    let path = NSBezierPath()
    path.appendArc(withCenter: center, radius: radius, startAngle: from, endAngle: to, clockwise: clockwise)
    return path
  }

  private func polar(_ center: NSPoint, _ radius: CGFloat, _ degrees: CGFloat) -> (CGFloat, CGFloat) {
    let radians = degrees * .pi / 180
    return (center.x + radius * cos(radians), center.y + radius * sin(radians))
  }

  /// A polygon through `points` with each corner rounded by its radius; `open` leaves the ends apart.
  private func rounded(_ points: [(CGFloat, CGFloat)], _ radius: CGFloat, open: Bool = false, radii: [CGFloat]? = nil) -> NSBezierPath {
    let corners = points.map { NSPoint(x: $0.0, y: $0.1) }
    let path = NSBezierPath()
    let count = corners.count
    if open {
      path.move(to: corners[0])
      for index in 1..<(count - 1) {
        path.appendArc(from: corners[index], to: corners[index + 1], radius: radii?[index] ?? radius)
      }
      path.line(to: corners[count - 1])
      return path
    }
    let start = NSPoint(x: (corners[count - 1].x + corners[0].x) / 2, y: (corners[count - 1].y + corners[0].y) / 2)
    path.move(to: start)
    for index in 0..<count {
      path.appendArc(from: corners[index], to: corners[(index + 1) % count], radius: radii?[index] ?? radius)
    }
    path.close()
    return path
  }

  private func corners(_ frame: NSRect, leg: CGFloat, _ weight: CGFloat) {
    let (left, right, bottom, top) = (frame.minX, frame.maxX, frame.minY, frame.maxY)
    pen(rounded([(left, top - leg), (left, top), (left + leg, top)], 2.5, open: true), weight)
    pen(rounded([(right - leg, top), (right, top), (right, top - leg)], 2.5, open: true), weight)
    pen(rounded([(right, bottom + leg), (right, bottom), (right - leg, bottom)], 2.5, open: true), weight)
    pen(rounded([(left + leg, bottom), (left, bottom), (left, bottom + leg)], 2.5, open: true), weight)
  }

  private func turn(mirrored: Bool) -> NSBezierPath {
    let x: (CGFloat) -> CGFloat = { mirrored ? 24 - $0 : $0 }
    let path = NSBezierPath()
    path.move(to: NSPoint(x: x(5), y: 15))
    path.line(to: NSPoint(x: x(14), y: 15))
    path.appendArc(withCenter: NSPoint(x: x(14), y: 10.5), radius: 4.5, startAngle: mirrored ? 90 : 90,
                   endAngle: -90, clockwise: !mirrored)
    path.line(to: NSPoint(x: x(9), y: 6))
    return path
  }

  /// The ring of a circle at `outer` minus the circle at `inner`, the side away from `inner`'s center.
  private func crescent(_ outer: NSPoint, _ r1: CGFloat, _ inner: NSPoint, _ r2: CGFloat) -> NSBezierPath {
    let dx = inner.x - outer.x, dy = inner.y - outer.y
    let distance = (dx * dx + dy * dy).squareRoot()
    let along = (r1 * r1 - r2 * r2 + distance * distance) / (2 * distance)
    let across = (r1 * r1 - along * along).squareRoot()
    let mid = NSPoint(x: outer.x + along * dx / distance, y: outer.y + along * dy / distance)
    let p1 = NSPoint(x: mid.x - across * dy / distance, y: mid.y + across * dx / distance)
    let p2 = NSPoint(x: mid.x + across * dy / distance, y: mid.y - across * dx / distance)
    let degrees: (NSPoint, NSPoint) -> CGFloat = { atan2($1.y - $0.y, $1.x - $0.x) * 180 / .pi }
    let path = NSBezierPath()
    path.appendArc(withCenter: outer, radius: r1, startAngle: degrees(outer, p1), endAngle: degrees(outer, p2))
    path.appendArc(withCenter: inner, radius: r2, startAngle: degrees(inner, p2), endAngle: degrees(inner, p1), clockwise: true)
    path.close()
    return path
  }

  private func star(_ center: NSPoint, _ radius: CGFloat) {
    let path = NSBezierPath()
    for index in 0..<8 {
      let reach = index % 2 == 0 ? radius : radius * 0.32
      let (x, y) = polar(center, reach, CGFloat(index) * 45 + 90)
      index == 0 ? path.move(to: NSPoint(x: x, y: y)) : path.line(to: NSPoint(x: x, y: y))
    }
    path.close()
    path.lineJoinStyle = .round
    path.lineWidth = 0.6
    path.fill()
    path.stroke()
  }
}
