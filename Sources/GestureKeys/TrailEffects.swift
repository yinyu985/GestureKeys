import CoreGraphics
import GestureCore

private struct TrailSamplePoint {
    let point: CGPoint
    let angle: Double
    let distance: Double

    func offset(along: Double = 0, across: Double = 0) -> CGPoint {
        let dx = cos(angle), dy = sin(angle)
        return CGPoint(x: point.x + dx * along - dy * across, y: point.y + dy * along + dx * across)
    }
}

private struct TrailTrack {
    let points: [CGPoint]
    let distances: [Double]
    let detail: Double
    var length: Double { distances.last ?? 0 }

    init(_ input: [CGPoint]) {
        guard let first = input.first else { points = []; distances = []; detail = 1; return }
        var points = [first]
        var distances = [0.0]
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in input.dropFirst() {
            let previous = points[points.count - 1]
            let step = hypot(point.x - previous.x, point.y - previous.y)
            guard step > 0.01 else { continue }
            points.append(point)
            distances.append(distances[distances.count - 1] + step)
            minX = min(minX, point.x); maxX = max(maxX, point.x)
            minY = min(minY, point.y); maxY = max(maxY, point.y)
        }
        self.points = points
        self.distances = distances
        // Compact gestures need a narrow trail even when the width is at its maximum.
        detail = min(1, max(0.18, max(maxX - minX, maxY - minY) / 65))
    }

    // Filter by distance, so sparse fast swipes and dense slow drags round the same way.
    // Positive weights keep turns inside the original ink bounds. Pin both endpoints.
    func smoothedPoints() -> [CGPoint] {
        guard points.count > 2 else { return points }
        let samples = samples(spacing: max(0.6, 2 * detail), limit: 4096)
        let radius = 6
        let weightSum = Double((radius + 1) * (radius + 1))
        var result = [points[0]]
        result.reserveCapacity(samples.count)
        for i in 1..<(samples.count - 1) {
            var x = 0.0, y = 0.0
            for offset in -radius...radius {
                let p = samples[min(samples.count - 1, max(0, i + offset))].point
                let weight = Double(radius + 1 - abs(offset))
                x += weight * p.x
                y += weight * p.y
            }
            result.append(CGPoint(x: x / weightSum, y: y / weightSum))
        }
        result.append(points[points.count - 1])
        return result
    }

    func samples(spacing: Double, limit: Int, maxDistance: Double = .infinity) -> [TrailSamplePoint] {
        guard points.count > 1 else { return [] }
        // Keep the sampling lattice anchored at the start as the gesture grows.
        let length = min(self.length, maxDistance)
        let step = spacing * max(1, ceil(length / (spacing * Double(limit - 1))))
        var segment = 1
        let offsets = Array(stride(from: 0.0, to: length, by: step)) + [length]
        return offsets.map { distance in
            while segment < distances.count - 1 && distances[segment] < distance { segment += 1 }
            let start = points[segment - 1], end = points[segment]
            let fraction = (distance - distances[segment - 1]) / (distances[segment] - distances[segment - 1])
            let dx = end.x - start.x, dy = end.y - start.y
            return TrailSamplePoint(point: CGPoint(x: start.x + dx * fraction, y: start.y + dy * fraction),
                                    angle: atan2(dy, dx), distance: distance)
        }
    }
}

private extension Array where Element == TrailSamplePoint {
    // Averaging over a short arc shortens the normal at hairpins, keeping the edges together.
    func normal(at index: Int, reach: Int) -> CGVector {
        let a = self[Swift.max(0, index - reach)], b = self[Swift.min(count - 1, index + reach)]
        let span = b.distance - a.distance
        return CGVector(dx: (a.point.y - b.point.y) / span, dy: (b.point.x - a.point.x) / span)
    }
}

private struct TrailRandom {
    var seed: UInt64

    mutating func unit() -> Double {
        seed &+= 0x9e3779b97f4a7c15
        var bits = (seed ^ (seed >> 30)) &* 0xbf58476d1ce4e5b9
        bits = (bits ^ (bits >> 27)) &* 0x94d049bb133111eb
        return Double((bits ^ (bits >> 31)) >> 11) / 9_007_199_254_740_992
    }

    mutating func spread() -> Double { unit() + unit() + unit() - 1.5 }
}

private extension TrailTint {
    func color(lift: Double = 0, alpha: Double = 1) -> CGColor {
        CGColor(red: red + (1 - red) * lift, green: green + (1 - green) * lift, blue: blue + (1 - blue) * lift, alpha: alpha)
    }
}

enum TrailRenderer {
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let petal: CGPath = {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -1.4, y: 5.45))
        path.addCurve(to: CGPoint(x: -7.9, y: -2.5), control1: CGPoint(x: -4.7, y: 4.3), control2: CGPoint(x: -7.2, y: 1))
        path.addCurve(to: CGPoint(x: -3.1, y: -9.25), control1: CGPoint(x: -8.6, y: -6.2), control2: CGPoint(x: -6.5, y: -8.9))
        path.addCurve(to: CGPoint(x: 0.54, y: -7.56), control1: CGPoint(x: -1.8, y: -9.39), control2: CGPoint(x: -0.25, y: -8.94))
        path.addCurve(to: CGPoint(x: 3.96, y: -8.19), control1: CGPoint(x: 1.35, y: -8.63), control2: CGPoint(x: 2.6, y: -8.78))
        path.addCurve(to: CGPoint(x: 7.07, y: -0.74), control1: CGPoint(x: 7.14, y: -6.73), control2: CGPoint(x: 8.37, y: -3.98))
        path.addCurve(to: CGPoint(x: 0.54, y: 5.3), control1: CGPoint(x: 5.77, y: 2.53), control2: CGPoint(x: 2.54, y: 4.92))
        path.addQuadCurve(to: CGPoint(x: -1.4, y: 5.45), control: CGPoint(x: -0.56, y: 5.75))
        path.closeSubpath()
        return path
    }()

    private static func scale(for style: TrailStyle) -> Double { pow(style.width / 3, 0.60) }

    static func bounds(_ points: [CGPoint], style: TrailStyle) -> CGRect {
        guard let first = points.first else { return .null }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in points.dropFirst() {
            minX = min(minX, point.x); maxX = max(maxX, point.x)
            minY = min(minY, point.y); maxY = max(maxY, point.y)
        }
        // Even at minimum width, drifting petals can travel well beyond the centerline.
        let inset = style.effect == .line ? style.width / 2 + 2 : max(32, 50 * scale(for: style))
        return CGRect(x: minX - inset, y: minY - inset, width: maxX - minX + 2 * inset, height: maxY - minY + 2 * inset)
    }

    static func linePath(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        let curve = TrailTrack(points).smoothedPoints()
        guard let first = curve.first, let last = curve.last else { return path }
        path.move(to: first)
        for (a, b) in zip(curve, curve.dropFirst()) {
            path.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
        }
        path.addLine(to: last)
        return path
    }

    static func draw(_ points: [CGPoint], style: TrailStyle, phase: Double, opacity: Double = 1, in context: CGContext) {
        guard points.count > 1, opacity > 0 else { return }
        let tint = style.tint
        context.saveGState()
        defer { context.restoreGState() }
        context.setLineCap(.round)
        context.setLineJoin(.round)
        if style.effect == .line {
            let path = linePath(points)
            context.setLineWidth(style.width)
            context.setStrokeColor(CGColor(gray: 0, alpha: 0.33))
            context.addPath(path)
            context.strokePath()
            context.setStrokeColor(tint.color())
            context.addPath(path)
            context.strokePath()
            return
        }

        let track = TrailTrack(points)
        let scale = scale(for: style)
        let particleSize = scale * (0.30 + 0.70 * track.detail)
        let scatter = (0.76 + 0.24 * scale) * track.detail
        if opacity < 1 {
            context.setAlpha(opacity)
            context.beginTransparencyLayer(in: bounds(points, style: style), auxiliaryInfo: nil)
        }
        defer { if opacity < 1 { context.endTransparencyLayer() } }
        switch style.effect {
        case .line: break
        case .petals: drawPetals(track, tint: tint, scale: particleSize, scatter: scatter, phase: phase, in: context)
        case .squares: drawSquares(track, tint: tint, scale: particleSize, scatter: scatter, phase: phase, in: context)
        case .dots: drawDots(track, tint: tint, scale: particleSize, scatter: scatter, phase: phase, in: context)
        case .meteor: drawMeteor(track, tint: tint, scale: scale * (0.52 + 0.48 * track.detail), in: context)
        case .ribbon: drawRibbon(track, tint: tint, scale: particleSize, phase: phase, in: context)
        case .sparkles: drawSparkles(track, tint: tint, scale: particleSize, scatter: scatter, phase: phase, in: context)
        case .fireflies: drawFireflies(track, tint: tint, scale: particleSize, scatter: scatter, phase: phase, in: context)
        case .bubbles: drawBubbles(track, tint: tint, scale: particleSize, scatter: scatter, phase: phase, in: context)
        case .lightning: drawLightning(track, tint: tint, scale: particleSize, phase: phase, in: context)
        }
    }

    private static func age(_ sample: TrailSamplePoint, on track: TrailTrack) -> Double {
        min(1, (track.length - sample.distance) / 240)
    }

    private static func drawPetals(_ track: TrailTrack, tint: TrailTint, scale: Double, scatter: Double, phase: Double, in context: CGContext) {
        let gradients = [0.12, 0.34, 0.57].compactMap { lift in
            CGGradient(colorsSpace: colorSpace,
                       colors: [tint.color(lift: min(0.93, lift + 0.27)), tint.color(lift: lift), tint.color()] as CFArray,
                       locations: [0, 0.56, 1])
        }
        guard !gradients.isEmpty else { return }
        var random = TrailRandom(seed: 77)
        for sample in track.samples(spacing: 4.8, limit: 280) {
            let age = age(sample, on: track)
            let seed = random.unit()
            let spread = (random.spread() * (9 + 8 * age) + sin(phase * 4 + seed * 12) * 2 * age) * scatter
            let position = sample.offset(along: random.spread() * 4 * scatter, across: spread)
            let size = scale * (0.43 + random.unit() * 0.53) * (1 - 0.24 * age)
            let spin = seed * 2 * .pi + (phase * 2.4 + age) * (seed - 0.5)
            context.saveGState()
            context.translateBy(x: position.x, y: position.y)
            context.rotate(by: spin)
            context.scaleBy(x: size * (0.76 + random.unit() * 0.26), y: size)
            context.setAlpha((1 - 0.46 * age) * (0.65 + random.unit() * 0.35))
            context.addPath(petal)
            context.clip()
            context.drawLinearGradient(gradients[Int(seed * Double(gradients.count))],
                                       start: CGPoint(x: -5, y: -8), end: CGPoint(x: 4, y: 5),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            context.restoreGState()
        }
    }

    private static func drawSquares(_ track: TrailTrack, tint: TrailTint, scale: Double, scatter: Double, phase: Double, in context: CGContext) {
        var random = TrailRandom(seed: 389)
        let colors = [tint.color(), tint.color(lift: 0.22), tint.color(lift: 0.48)]
        let sizes = [1.6, 2.1, 2.6, 3.1, 3.8, 4.7, 5.6]
        let grid = max(0.75, 1.65 * scale)
        for sample in track.samples(spacing: 2.1, limit: 480) {
            let age = age(sample, on: track)
            let seed = random.unit()
            let drift = (random.spread() * (5.4 + 4 * age) + sin(phase * 3 + seed * 18) * age) * scatter
            let position = sample.offset(along: random.spread() * 2.1 * scatter, across: drift)
            let size = sizes[Int(random.unit() * Double(sizes.count))] * scale
            let square = CGRect(x: (position.x / grid).rounded() * grid - size / 2,
                                y: (position.y / grid).rounded() * grid - size / 2, width: size, height: size)
            let color = colors[Int(seed * Double(colors.count))]
            context.setAlpha((1 - 0.52 * age) * (0.52 + random.unit() * 0.48))
            if random.unit() < 0.18 && size >= 2.4 {
                context.setStrokeColor(color)
                context.setLineWidth(max(0.65, scale * 0.75))
                context.stroke(square)
            } else {
                context.setFillColor(color)
                context.fill(square)
            }
        }
    }

    private static func drawDots(_ track: TrailTrack, tint: TrailTint, scale: Double, scatter: Double, phase: Double, in context: CGContext) {
        var random = TrailRandom(seed: 4164)
        let colors = [tint.color(), tint.color(lift: 0.24), tint.color(lift: 0.62)]
        for sample in track.samples(spacing: 2.9, limit: 220) {
            let age = age(sample, on: track)
            for _ in 0..<9 {
                let seed = random.unit()
                let across = random.spread() * (5.6 + 2.6 * age) + sin(phase * 3 + seed * 18) * age
                let position = sample.offset(along: random.spread() * 2.8 * scatter, across: across * scatter)
                let radius = (0.36 + random.unit() * 0.6) * scale
                context.setFillColor(colors[Int(seed * Double(colors.count))])
                context.setAlpha((1 - 0.65 * age) * (0.42 + random.unit() * 0.52))
                context.fillEllipse(in: CGRect(x: position.x - radius, y: position.y - radius, width: 2 * radius, height: 2 * radius))
            }
        }
    }

    private static func drawRibbon(_ track: TrailTrack, tint: TrailTint, scale: Double, phase: Double, in context: CGContext) {
        let samples = TrailTrack(track.smoothedPoints()).samples(spacing: 2, limit: 1000)
        guard let origin = samples.first?.point, let last = samples.last else { return }
        // Vary the folds between strokes, but keep them stable as the tip moves.
        var random = TrailRandom(seed: Double(origin.x).bitPattern &* 31 &+ Double(origin.y).bitPattern)
        var start = -phase * 15
        var front = true
        var index = 0
        var joint = origin
        while index < samples.count {
            let length = 25 + random.unit() * 58
            let width = 3.2 + random.unit() * 6.2
            let skew = random.unit() * 1.5 - 0.75
            let end = start + length
            var upper = [joint], lower = [joint]
            while index < samples.count {
                let sample = samples[index]
                let normal = samples.normal(at: index, reach: 5)
                let ramp = min(1, sample.distance / 19, (last.distance - sample.distance) / 19)
                let taper = scale * ramp * (2 - ramp)
                let bend = 3.8 * sin(sample.distance / 27 + phase * 1.4) + 2.3 * sin(sample.distance / 13 - phase)
                let center = CGPoint(x: sample.point.x + normal.dx * bend * taper,
                                     y: sample.point.y + normal.dy * bend * taper)
                if sample.distance >= end {
                    // Both faces meet at the same interpolated twist, even between samples.
                    if index > 0 {
                        let previous = samples[index - 1].distance
                        let t = (end - previous) / (sample.distance - previous)
                        joint = CGPoint(x: joint.x + (center.x - joint.x) * t, y: joint.y + (center.y - joint.y) * t)
                        upper.append(joint)
                        lower.append(joint)
                    }
                    break
                }
                let t = (sample.distance - start) / length
                let amplitude = width * taper * sin(.pi * t) * (1 + skew * (2 * t - 1))
                upper.append(CGPoint(x: center.x + normal.dx * amplitude, y: center.y + normal.dy * amplitude))
                lower.append(CGPoint(x: center.x - normal.dx * amplitude, y: center.y - normal.dy * amplitude))
                joint = center
                index += 1
            }
            drawFold(upper, lower, front: front, skew: skew, tint: tint, scale: scale, in: context)
            start = end
            front.toggle()
        }
    }

    private static func drawFold(_ upper: [CGPoint], _ lower: [CGPoint], front: Bool, skew: Double,
                                 tint: TrailTint, scale: Double, in context: CGContext) {
        guard upper.count > 1, let first = upper.first, let tip = upper.last else { return }
        // A short closed gesture can fit entirely inside one fold.
        let gradientEnd = first == tip ? upper[upper.count / 2] : tip
        context.saveGState()
        context.addLines(between: upper + lower.reversed())
        context.clip()
        let shade = tint.color(alpha: front ? 0.85 : 0.50)
        let light = tint.color(lift: front ? 0.62 : 0.23, alpha: front ? 0.94 : 0.78)
        if first != gradientEnd, let gradient = CGGradient(colorsSpace: colorSpace,
                                                           colors: [shade, light, shade] as CFArray,
                                                           locations: [0, 0.48 + 0.32 * skew, 1]) {
            context.drawLinearGradient(gradient, start: first, end: gradientEnd,
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        context.restoreGState()
        context.setStrokeColor(tint.color(lift: 0.76, alpha: 0.92))
        context.setLineWidth(1.1 * scale)
        context.addLines(between: front ? upper : lower)
        context.strokePath()
        context.setStrokeColor(tint.color())
        context.setLineWidth(1.6 * scale)
        context.addLines(between: front ? lower : upper)
        context.strokePath()
    }

    private static let sparkle: CGPath = {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: -1))
        for tip in [CGPoint(x: 0.78, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: -0.78, y: 0), CGPoint(x: 0, y: -1)] {
            path.addQuadCurve(to: tip, control: .zero)
        }
        path.closeSubpath()
        return path
    }()

    private static func drawSparkles(_ track: TrailTrack, tint: TrailTint, scale: Double, scatter: Double, phase: Double, in context: CGContext) {
        let samples = track.samples(spacing: 8.2, limit: 340)
        var random = TrailRandom(seed: 827)
        let base = tint.color(), light = tint.color(lift: 0.83)
        for sample in samples {
            let age = age(sample, on: track)
            let pulse = 0.82 + 0.18 * sin(phase * 6 + random.unit() * 2 * .pi)
            let isTip = sample.distance == track.length
            let position = sample.offset(across: isTip ? 0 : random.spread() * 10 * scatter)
            // Let the trailing stars emerge behind the tip so they never stack up at the cursor.
            let reveal = isTip ? 1 : min(1, max(0, (track.length - sample.distance - 6 * scale) / 9))
            let radius = scale * (isTip ? 10 : (3.6 + 6.2 * random.unit()) * pulse * (1 - 0.3 * age))
            context.setAlpha(reveal * (1 - 0.48 * age))
            context.saveGState()
            context.translateBy(x: position.x, y: position.y)
            context.rotate(by: isTip ? 0 : random.spread() * 0.36)
            context.scaleBy(x: radius, y: radius)
            context.setFillColor(base)
            context.addPath(sparkle)
            context.fillPath()
            context.scaleBy(x: 0.5, y: 0.5)
            context.setFillColor(light)
            context.addPath(sparkle)
            context.fillPath()
            context.restoreGState()

            if isTip { break }
            context.setFillColor(base)
            for _ in 0..<2 {
                let dot = sample.offset(along: random.spread() * 8 * scatter, across: random.spread() * 10 * scatter)
                let r = scale * (0.55 + random.unit() * 0.95)
                context.fillEllipse(in: CGRect(x: dot.x - r, y: dot.y - r, width: 2 * r, height: 2 * r))
            }
        }
    }

    private static func drawFireflies(_ track: TrailTrack, tint: TrailTint, scale: Double, scatter: Double, phase: Double, in context: CGContext) {
        let edge = CGColor(red: tint.red * 0.76, green: tint.green * 0.82, blue: tint.blue * 0.62, alpha: 0.95)
        guard let glow = CGGradient(colorsSpace: colorSpace, colors: [
            tint.color(lift: 1), tint.color(lift: 0.88), tint.color(), edge,
            tint.color(alpha: 0.34), tint.color(alpha: 0.08), tint.color(alpha: 0)
        ] as CFArray, locations: [0, 0.09, 0.16, 0.21, 0.33, 0.62, 1]) else { return }
        var random = TrailRandom(seed: 371)
        for sample in track.samples(spacing: 6.5, limit: 200) {
            let age = age(sample, on: track)
            let tip = sample.distance == track.length
            let clock = phase * (2.5 + random.unit() * 2) + random.unit() * 2 * .pi
            let pulse = 0.73 + 0.27 * sin(clock)
            let drift = random.spread() * (5 + 9 * age) + 4 * age * cos(clock)
            let center = tip ? sample.point : sample.offset(along: random.spread() * 4 * scatter, across: drift * scatter)
            let radius = scale * (tip ? 16 : (5 + random.unit() * 9) * (0.6 + 0.4 * pulse))
            context.setAlpha(tip ? 1 : pulse * (1 - 0.24 * age))
            context.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
        }
    }

    private static func drawBubbles(_ track: TrailTrack, tint: TrailTint, scale: Double, scatter: Double, phase: Double, in context: CGContext) {
        guard let film = CGGradient(colorsSpace: colorSpace, colors: [
            tint.color(lift: 0.65, alpha: 0.34), tint.color(alpha: 0.06),
            tint.color(alpha: 0.18), tint.color(lift: 0.30, alpha: 0.75)
        ] as CFArray, locations: [0, 0.46, 0.80, 1]) else { return }
        var random = TrailRandom(seed: 949)
        let rim = tint.color(alpha: 0.83), shine = tint.color(lift: 0.94)
        for sample in track.samples(spacing: 10, limit: 160) {
            let age = age(sample, on: track)
            let tip = sample.distance == track.length
            let drift = random.spread() * (6 + 7 * age) + 3 * age * sin(phase * 2 + random.unit() * 2 * .pi)
            var center = tip ? sample.point : sample.offset(along: random.spread() * 3 * scatter, across: drift * scatter)
            center.y -= 7 * age * scatter
            let radius = scale * (tip ? 6 : 2 + 6.7 * pow(random.unit(), 1.6))
            let reveal = tip ? 1 : min(1, (track.length - sample.distance) / 10)
            context.setAlpha(reveal * (1 - 0.36 * age))
            context.drawRadialGradient(film, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
            context.setStrokeColor(rim)
            context.setLineWidth(min(radius * 0.24, scale * 0.9))
            context.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            context.setStrokeColor(shine)
            context.setLineWidth(radius * 0.21)
            context.addArc(center: center, radius: radius * 0.69, startAngle: 3.54, endAngle: 4.32, clockwise: false)
            context.strokePath()
        }
    }

    private static func drawLightning(_ track: TrailTrack, tint: TrailTint, scale: Double, phase: Double, in context: CGContext) {
        let bolt = CGMutablePath(), forks = CGMutablePath()
        var random = TrailRandom(seed: 1307)
        var nextFork = 21.0
        // Anchor the forks along the stroke. Animate the bends without flashing the whole bolt.
        for sample in track.samples(spacing: 4, limit: 520) {
            let d = sample.distance
            let taper = min(1, d / 10, (track.length - d) / 10)
            let bend = 3.7 * sin(d / 11 + phase * 2) + 1.8 * sin(d / 5 - phase * 3)
            let offset = (bend + random.spread() * 4.5) * taper * scale
            let p = sample.offset(along: random.spread() * 2.5 * taper, across: offset)
            if d == 0 { bolt.move(to: p) } else { bolt.addLine(to: p) }
            if d >= nextFork {
                nextFork = d + 20 + random.unit() * 42
                let side = random.unit() < 0.5 ? -1.0 : 1.0
                let size = (0.5 + random.unit() * 0.5) * taper * min(1, scale)
                forks.move(to: p)
                for (x, y) in [(6.0, 7.0), (4.0, 10.0), (13.0, 14.0), (19.0, 21.0)] {
                    forks.addLine(to: sample.offset(along: (x + random.spread() * 3) * size,
                                                     across: offset + side * (y + random.spread() * 3) * size))
                }
            }
        }
        func stroke(_ path: CGPath, width: Double, lift: Double, alpha: Double) {
            context.setStrokeColor(tint.color(lift: lift, alpha: alpha))
            context.setLineWidth(width * scale)
            context.addPath(path)
            context.strokePath()
        }
        context.setShadow(offset: .zero, blur: 5 * scale, color: tint.color())
        stroke(forks, width: 1.9, lift: 0, alpha: 0.76)
        stroke(bolt, width: 3.1, lift: 0.1, alpha: 0.95)
        context.setShadow(offset: .zero, blur: 0, color: nil)
        stroke(forks, width: 0.78, lift: 0.8, alpha: 0.88)
        stroke(bolt, width: 1.25, lift: 0.94, alpha: 1)
    }

    private static func drawMeteor(_ track: TrailTrack, tint: TrailTint, scale: Double, in context: CGContext) {
        // Measure from the head so the luminous wake stays short even on a long gesture.
        let wake = TrailTrack(track.smoothedPoints().reversed())
        let samples = wake.samples(spacing: 2, limit: 211, maxDistance: 420)
        guard let tip = samples.first, let length = samples.last?.distance else { return }
        // Draw continuous tapered shapes. Round the leading edge inside the glow.
        let edges = samples.enumerated().map { index, sample in
            let normal = samples.normal(at: index, reach: 2)
            let fade = pow(1 - sample.distance / length, 1.3) / (1 + sample.distance / 95)
            let radius = scale * fade * min(1, sqrt(sample.distance / (12 * scale)))
            return (point: sample.point, dx: normal.dx * radius, dy: normal.dy * radius)
        }
        func streak(radius: Double, lift: Double, alpha: Double) {
            let path = CGMutablePath()
            path.move(to: tip.point)
            for edge in edges {
                path.addLine(to: CGPoint(x: edge.point.x + radius * edge.dx, y: edge.point.y + radius * edge.dy))
            }
            for edge in edges.reversed() {
                path.addLine(to: CGPoint(x: edge.point.x - radius * edge.dx, y: edge.point.y - radius * edge.dy))
            }
            context.setFillColor(tint.color(lift: lift, alpha: alpha))
            context.addPath(path)
            context.fillPath()
        }
        for radius in stride(from: 16.0, through: 5, by: -1) {
            streak(radius: radius, lift: 0, alpha: 0.018 + 0.10 * pow(1 - radius / 16, 2))
        }
        streak(radius: 4, lift: 0, alpha: 0.28)
        streak(radius: 2.8, lift: 0.08, alpha: 0.76)
        streak(radius: 1.65, lift: 0.62, alpha: 0.95)
        streak(radius: 1, lift: 0.98, alpha: 1)

        context.translateBy(x: tip.point.x, y: tip.point.y)
        context.rotate(by: tip.angle)
        context.scaleBy(x: scale * 1.32, y: scale)
        let glow = CGGradient(colorsSpace: colorSpace, colors: [
            tint.color(lift: 1), tint.color(lift: 0.95), tint.color(lift: 0.38, alpha: 0.86),
            tint.color(alpha: 0.32), tint.color(alpha: 0.08), tint.color(alpha: 0)
        ] as CFArray, locations: [0, 0.13, 0.22, 0.4, 0.66, 1])
        if let glow {
            context.drawRadialGradient(glow, startCenter: .zero, startRadius: 0,
                                       endCenter: CGPoint(x: 8, y: 0), endRadius: 23, options: [])
        }
    }
}
