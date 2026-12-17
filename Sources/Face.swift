import AppKit

enum Mood: String { case neutral, happy, annoyed, surprised, sleepy, sad, smug }

/// Draws the face texture. Gaze is -1...1 on each axis; blink is 0 (open) to 1 (shut).
func drawFace(mood: Mood, blink: CGFloat, gaze: CGPoint, talking: CGFloat) -> CGImage {
    let W = 640, H = 520
    let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    func col(_ h: Int, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
    }
    let ink = col(0x2b1a2e)
    c.setLineCap(.round); c.setLineJoin(.round)
    let eyeY: CGFloat = 268, dx: CGFloat = 134, mid = CGFloat(W) / 2

    // Cheeks
    let blush = CGGradient(colorsSpace: nil, colors: [col(0xf0705f, mood == .happy ? 0.75 : 0.5), col(0xf0705f, 0)] as CFArray, locations: [0, 1])!
    for s in [-1.0, 1.0] as [CGFloat] {
        c.saveGState(); c.translateBy(x: mid + s * 205, y: 178); c.scaleBy(x: 1.35, y: 1)
        c.drawRadialGradient(blush, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 48, options: []); c.restoreGState()
    }

    for s in [-1.0, 1.0] as [CGFloat] {
        let x = mid + s * dx
        c.setStrokeColor(ink); c.setFillColor(ink)
        if mood == .happy || mood == .sleepy || blink > 0.75 {
            let up: CGFloat = mood == .happy ? 1 : -1
            c.setLineWidth(15)
            c.move(to: CGPoint(x: x - 48, y: eyeY - 8 * up))
            c.addQuadCurve(to: CGPoint(x: x + 48, y: eyeY - 8 * up), control: CGPoint(x: x, y: eyeY + 52 * up))
            c.strokePath()
            continue
        }
        let rx: CGFloat = mood == .surprised ? 52 : 50, ry: CGFloat = mood == .surprised ? 72 : 68
        // Upper lid: how much of the eye it covers, and its slant
        var lid: CGFloat = 0.17, slant: CGFloat = 0
        switch mood {
        case .surprised: lid = -0.2
        case .annoyed: lid = 0.34; slant = -0.34
        case .sad: lid = 0.18; slant = 0.34
        case .smug: lid = 0.36
        default: break
        }
        lid += (1 - lid) * blink
        let top = eyeY + ry - 2 * ry * lid
        let inner = top + slant * 42, outer = top - slant * 42
        let left = s < 0 ? outer : inner, right = s < 0 ? inner : outer
        c.saveGState()
        c.move(to: CGPoint(x: x - 90, y: left)); c.addLine(to: CGPoint(x: x + 90, y: right))
        c.addLine(to: CGPoint(x: x + 90, y: 80)); c.addLine(to: CGPoint(x: x - 90, y: 80)); c.closePath(); c.clip()
        let ox = x + gaze.x * 15, oy = eyeY + gaze.y * 11
        let r = CGRect(x: ox - rx, y: oy - ry, width: rx * 2, height: ry * 2)
        c.addEllipse(in: r); c.clip()
        let g = CGGradient(colorsSpace: nil, colors: [col(0x8a4a5e), col(0x3a2030), col(0x2b1a2e)] as CFArray, locations: [0, 0.45, 1])!
        c.drawLinearGradient(g, start: CGPoint(x: x, y: r.minY), end: CGPoint(x: x, y: r.maxY), options: [])
        c.setFillColor(col(0xffffff, 0.95))
        c.fillEllipse(in: CGRect(x: ox - 26, y: min(top - 30, oy + 18), width: 23, height: 25))
        c.setFillColor(col(0xffffff, 0.5))
        c.fillEllipse(in: CGRect(x: ox + 10, y: oy - 36, width: 13, height: 13))
        c.restoreGState()
        if mood != .surprised {
            c.setLineWidth(14)
            let k = sqrt(max(0.15, 1 - pow((top - eyeY) / ry, 2))) * rx + 9
            c.move(to: CGPoint(x: x - k, y: top - (top - left) * k / 90)); c.addLine(to: CGPoint(x: x + k, y: top - (top - right) * k / 90)); c.strokePath()
            // Soft lash wing at the outer corner
            let wx = x + s * k, wy = top - (top - outer) * k / 90
            c.setLineWidth(11); c.move(to: CGPoint(x: wx - s * 4, y: wy)); c.addQuadCurve(to: CGPoint(x: wx + s * 20, y: wy - 13), control: CGPoint(x: wx + s * 13, y: wy + 1)); c.strokePath()
        }
    }

    // Mouth
    c.setStrokeColor(col(0x7a2f35)); c.setFillColor(col(0x8e3038)); c.setLineWidth(9)
    let my: CGFloat = 172
    if talking > 0.1 || mood == .surprised {
        let h = mood == .surprised && talking <= 0.1 ? 34 : 12 + 26 * talking
        c.fillEllipse(in: CGRect(x: mid - 17, y: my - h / 2, width: 34, height: h))
    } else {
        var a = CGPoint(x: mid - 13, y: my), b = CGPoint(x: mid + 13, y: my), k = CGPoint(x: mid, y: my - 4)
        switch mood {
        case .happy: a.x -= 14; b.x += 14; k.y = my - 40
        case .annoyed: k.y = my + 20
        case .sad: k.y = my + 24
        case .smug: b.y += 13; b.x += 10; k = CGPoint(x: mid + 8, y: my - 12)
        default: break
        }
        c.move(to: a); c.addQuadCurve(to: b, control: k); c.strokePath()
    }
    return c.makeImage()!
}
