import SceneKit

struct Pose {
    var headYaw: Float = 0, headPitch: Float = 0, headRoll: Float = 0
    var bodyYaw: Float = 0, lean: Float = 0
    var armL: Float = 0.42, armR: Float = 0.42   // 0 = hanging, ~2.6 = overhead
    var squash: Float = 1, lift: Float = 0
    var step: Float = 0, stride: Float = 0       // walk phase and amplitude
}

final class Character {
    let scene = SCNScene()
    let camera = SCNNode()
    let root = SCNNode()          // moved to hide or peek
    private let body = SCNNode(), head = SCNNode(), sprout = SCNNode()
    private let arms = [SCNNode(), SCNNode()], feet = [SCNNode(), SCNNode()]
    private let faceMaterial = SCNMaterial()
    private var faceKey = "", faces: [String: CGImage] = [:]
    private var sproutAngle: Float = 0, sproutVel: Float = 0, lastRoll: Float = 0

    static let viewHeight: Float = 2.75   // world units visible vertically

    init() {
        let hairTop = hex(0xffc4c6), hairTip = hex(0xe88aa0), skin = hex(0xffe3cf), leaf = hex(0x8fca4c)
        let sage = hex(0x6f9f86), butter = hex(0xffe9b8), coral = hex(0xf08a78), cream = hex(0xfff6ea), cocoa = hex(0x7a5147)

        // Head
        let headR = V3(0.53, 0.45, 0.47)
        head.addChildNode(SCNNode(geometry: sculpt(min: V3(-0.6, -0.55, -0.55), max: V3(0.6, 0.55, 0.55), cell: 0.022, sdf: { p in
            sdEllipsoid(p, .zero, headR)
        }, color: { _ in skin })))
        head.addChildNode(facePatch(radius: headR * 1.008))

        // Hair: a hollowed cap covered in soft tapering locks
        struct Lock { var cones: [Cone]; var c: V3; var r: Float }
        func lock(_ pts: [V3], _ w: Float) -> Lock {
            let n = 14
            func at(_ t: Float) -> V3 {
                let f = t * Float(pts.count - 1), i = min(Int(f), pts.count - 2), u = f - Float(i)
                let p0 = pts[max(0, i - 1)], p1 = pts[i], p2 = pts[i + 1], p3 = pts[min(pts.count - 1, i + 2)]
                let a = p2 - p0, b = p0 * 2 - p1 * 5 + p2 * 4 - p3, c = p1 * 3 - p0 - p2 * 3 + p3
                return p1 + (a * u + b * u * u + c * u * u * u) * 0.5
            }
            func rad(_ t: Float) -> Float { w * min(1, 0.55 + 2 * t) * powf(1 - t, 0.62) + 0.010 }
            let cones = (0..<n).map { i -> Cone in
                let t0 = Float(i) / Float(n), t1 = Float(i + 1) / Float(n)
                return Cone(a: at(t0), b: at(t1), ra: rad(t0), rb: rad(t1))
            }
            let c = cones.reduce(V3.zero) { $0 + $1.a } / Float(n)
            return Lock(cones: cones, c: c, r: cones.map { max(simd_length($0.a - c), simd_length($0.b - c)) + w }.max()!)
        }
        // Control points as (azimuth, elevation, distance from the skull)
        func onSkull(_ p: [(Float, Float, Float)]) -> [V3] {
            p.map { V3(sin($0.0) * cos($0.1) * 0.56, sin($0.1) * 0.50, cos($0.0) * cos($0.1) * 0.52) * $0.2 }
        }
        var locks: [Lock] = [
            lock(onSkull([(0.15, 1.25, 1), (-0.22, 0.75, 1.05), (-0.52, 0.22, 1.05), (-0.74, -0.08, 1.10)]), 0.125),
            lock(onSkull([(0.15, 1.25, 1), (-0.02, 0.75, 1.04), (-0.22, 0.34, 1.03), (-0.44, 0.13, 1.04)]), 0.105),
            lock(onSkull([(0.15, 1.25, 1), (0.16, 0.75, 1.04), (0.08, 0.40, 1.03), (-0.10, 0.20, 1.04)]), 0.095),
            lock(onSkull([(0.20, 1.25, 1), (0.42, 0.75, 1.04), (0.46, 0.38, 1.03), (0.30, 0.15, 1.04)]), 0.095),
            lock(onSkull([(0.20, 1.25, 1), (0.62, 0.75, 1.05), (0.76, 0.24, 1.05), (0.70, -0.06, 1.10)]), 0.120)
        ]
        for s in [-1, 1] as [Float] {
            // Cheek-hugging front locks, then flicked layers round the back
            locks.append(lock(onSkull([(s * 0.95, 0.95, 1), (s * 1.02, 0.25, 1.06), (s * 1.00, -0.32, 1.08), (s * 0.70, -0.70, 1.04)]), 0.135))
            locks.append(lock(onSkull([(s * 1.20, 0.90, 1), (s * 1.28, 0.10, 1.09), (s * 1.26, -0.42, 1.16), (s * 1.12, -0.66, 1.36)]), 0.130))
            locks.append(lock(onSkull([(s * 1.05, 0.80, 1), (s * 1.18, 0.25, 1.10), (s * 1.22, -0.06, 1.18), (s * 1.16, -0.14, 1.36)]), 0.095))
            for (i, az) in ([1.62, 2.02, 2.44, 2.86] as [Float]).enumerated() {
                locks.append(lock(onSkull([(s * az, 0.9, 1), (s * az, 0.1, 1.08), (s * (az + 0.05), -0.45, 1.14), (s * (az + 0.12), -0.72, 1.34)]), 0.135))
                if i < 3 { locks.append(lock(onSkull([(s * (az + 0.2), 0.8, 1), (s * (az + 0.2), 0.2, 1.11), (s * (az + 0.24), -0.10, 1.20), (s * (az + 0.32), -0.18, 1.38)]), 0.095)) }
            }
            // Round puffs with a curl, like little bear ears
            let o = V3(s * 0.435, 0.445, -0.06)
            func around(_ r: Float, _ a0: Float, _ a1: Float, _ z: Float, _ grow: Float) -> [V3] {
                (0...5).map { i in let t = Float(i) / 5, a = a0 + (a1 - a0) * t, q = r * (1 + grow * t); return o + V3(s * cos(a) * q, sin(a) * q, z * (1 - t * 0.5)) }
            }
            locks.append(lock(around(0.09, -1.2, 3.6, 0.10, 0.5), 0.085))
            locks.append(lock(around(0.12, 2.6, 0.4, 0.02, 0.75), 0.095))
            locks.append(lock(around(0.12, -2.0, 0.1, 0.02, 0.8), 0.095))
            locks.append(lock(around(0.11, 1.0, -1.0, -0.08, 0.7), 0.10))
        }
        let puffs = [V3(-0.435, 0.445, -0.06), V3(0.435, 0.445, -0.06)]
        let allLocks = locks
        let hair: (V3) -> Float = { p in
            var d = sdEllipsoid(p, V3(0, 0.035, -0.03), V3(0.575, 0.525, 0.535))
            d = smax(d, -sdEllipsoid(p, V3(0, -0.17, 0.50), V3(0.475, 0.42, 0.50)), 0.05)
            d = smax(d, -0.33 - p.y, 0.08)
            for c in puffs { d = smin(d, sdEllipsoid(p, c, V3(0.135, 0.135, 0.125)), 0.04) }
            for l in allLocks {
                if simd_length(p - l.c) - l.r > d + 0.03 { continue }
                var m: Float = 9
                for c in l.cones { m = min(m, c.d(p)) }
                d = smin(d, m, 0.022)
            }
            return d
        }
        head.addChildNode(SCNNode(geometry: sculpt(min: V3(-0.92, -0.72, -0.86), max: V3(0.92, 0.86, 0.80), cell: 0.0135, sdf: hair, color: { p in
            let edge = simd_length(V3(p.x / 0.56, p.y / 0.50, (p.z + 0.03) / 0.52))
            return mix(hairTop, hairTip, 0.75 * smooth(1.04, 1.42, edge) + 0.45 * smooth(0.0, -0.55, p.y))
        })))
        // Leaf-green ties at the base of each puff
        for s in [-1, 1] as [Float] {
            for k in 0..<3 {
                let b = SCNSphere(radius: k == 1 ? 0.050 : 0.040); b.segmentCount = 24
                b.firstMaterial!.lightingModel = .physicallyBased; b.firstMaterial!.roughness.contents = 0.45
                b.firstMaterial!.diffuse.contents = NSColor(srgbRed: 0.60, green: 0.82, blue: 0.42, alpha: 1)
                let n = SCNNode(geometry: b), u = Float(k - 1)
                n.position = SCNVector3(s * (0.325 - u * 0.066), 0.465 + u * 0.056, 0.195 - abs(u) * 0.012); head.addChildNode(n)
            }
        }

        // Sprout: gives her away when she hides
        let stem = [Cone(a: V3(0, -0.04, 0), b: V3(0.015, 0.08, 0), ra: 0.024, rb: 0.02), Cone(a: V3(0.015, 0.08, 0), b: V3(0, 0.17, 0), ra: 0.02, rb: 0.018)]
        func leafD(_ p: V3, _ s: Float) -> Float {
            let q = p - V3(s * 0.135, 0.235, 0), a = s * 0.5
            let r = V3(q.x * cos(a) + q.y * sin(a), -q.x * sin(a) + q.y * cos(a), q.z)
            let taper = 1 - 0.45 * smooth(0, 0.16, s * r.x)
            return sdEllipsoid(r, .zero, V3(0.155, 0.075 * taper, 0.035)) + 0.012 * exp(-abs(r.y) * 90)
        }
        sprout.addChildNode(SCNNode(geometry: sculpt(min: V3(-0.36, -0.08, -0.09), max: V3(0.36, 0.42, 0.09), cell: 0.011, sdf: { p in
            smin(smin(stem[0].d(p), stem[1].d(p), 0.02), min(leafD(p, 1), leafD(p, -1)), 0.03)
        }, color: { p in mix(leaf * 0.6, leaf, smooth(0.05, 0.25, p.y)) })))
        sprout.position = SCNVector3(0.02, 0.55, 0.02)
        sprout.scale = SCNVector3(0.82, 0.82, 0.82)
        head.addChildNode(sprout)

        // Bell dress, capelet, petal collar and toggle
        func flare(_ p: V3) -> Float { simd_length(V3(p.x, 0, p.z * 1.10)) }
        let dress: (V3) -> Float = { p in
            let az = atan2(p.x, p.z), t = simd_clamp((p.y - 0.07) / 0.72, 0, 1)
            let r = 0.52 - 0.30 * powf(t, 1.25) + 0.016 * sin(az * 8) * (1 - t) * (1 - t)
            return smax((flare(p) - r) * 0.86, abs(p.y - 0.43) - 0.36, 0.10)
        }
        let cape: (V3) -> Float = { p in
            let az = atan2(p.x, p.z), t = simd_clamp((p.y - 0.36) / 0.46, 0, 1)
            let r = 0.505 - 0.30 * powf(t, 1.5) + 0.014 * sin(az * 6 + 0.6) * (1 - t)
            let hem = 0.40 + 0.030 * cos(az * 6)
            return smax(smax((flare(p) - r) * 0.82, hem - p.y, 0.035), p.y - 0.80, 0.05)
        }
        let collar: (V3) -> Float = { p in
            let q = V3(abs(p.x), p.y, p.z) - V3(0.135, 0.735, 0.215), a: Float = 0.55
            let r = V3(q.x * cos(a) + q.y * sin(a), -q.x * sin(a) + q.y * cos(a), q.z)
            return smin(sdEllipsoid(r, .zero, V3(0.155, 0.085, 0.075)), sdEllipsoid(p, V3(0, 0.79, 0), V3(0.25, 0.06, 0.22)), 0.04)
        }
        let button: (V3) -> Float = { p in sdEllipsoid(p, V3(0, 0.655, 0.335), V3(0.052, 0.052, 0.035)) }
        body.addChildNode(SCNNode(geometry: sculpt(min: V3(-0.66, 0.0, -0.62), max: V3(0.66, 0.92, 0.62), cell: 0.0145, sdf: { p in
            min(min(dress(p), smin(cape(p), collar(p), 0.01)), button(p))
        }, color: { p in
            let c = cape(p), d = dress(p), k = collar(p)
            if button(p) < 0.004 { return coral }
            if k < c && k < d { return cream }
            if c < d { let h = 0.452 + 0.030 * cos(atan2(p.x, p.z) * 6); return mix(cream, sage, smooth(h - 0.008, h + 0.008, p.y)) }
            if abs(p.y - 0.165) < 0.011 && sin(atan2(p.x, p.z) * 32) > -0.15 { return coral }
            return butter
        })))

        // Little felt heart on the skirt
        let h = NSBezierPath(); h.flatness = 0.02
        h.move(to: NSPoint(x: 0, y: -1)); h.curve(to: NSPoint(x: 0, y: 0.5), controlPoint1: NSPoint(x: -1.9, y: 0.1), controlPoint2: NSPoint(x: -0.85, y: 1.45))
        h.curve(to: NSPoint(x: 0, y: -1), controlPoint1: NSPoint(x: 0.85, y: 1.45), controlPoint2: NSPoint(x: 1.9, y: 0.1)); h.close()
        let felt = SCNShape(path: h, extrusionDepth: 0.35)
        felt.firstMaterial!.lightingModel = .physicallyBased; felt.firstMaterial!.roughness.contents = 0.8
        felt.firstMaterial!.diffuse.contents = NSColor(srgbRed: 0.94, green: 0.50, blue: 0.45, alpha: 1)
        let heart = SCNNode(geometry: felt); heart.scale = SCNVector3(0.062, 0.062, 0.062)
        heart.position = SCNVector3(0.235, 0.285, 0.365); heart.eulerAngles = SCNVector3(-0.42, 0.56, 0.1)
        body.addChildNode(heart)

        // Pom-pom hands float free of the cape; tiny boots peek out below
        for i in 0...1 {
            let s: Float = i == 0 ? -1 : 1
            arms[i].addChildNode(SCNNode(geometry: sculpt(min: V3(-0.13, -0.13, -0.13), max: V3(0.13, 0.13, 0.13), cell: 0.0115, sdf: { p in
                simd_length(p) - 0.088 - 0.003 * sin(p.x * 70) * sin(p.y * 70) * sin(p.z * 70)
            }, color: { _ in cream })))
            body.addChildNode(arms[i])
            feet[i].addChildNode(SCNNode(geometry: sculpt(min: V3(-0.18, -0.03, -0.2), max: V3(0.18, 0.24, 0.28), cell: 0.015, sdf: { p in
                smax(smin(sdEllipsoid(p, V3(0, 0.065, 0.07), V3(0.115, 0.08, 0.15)), Cone(a: V3(0, 0.07, 0), b: V3(0, 0.18, 0), ra: 0.085, rb: 0.08).d(p), 0.05), -p.y, 0.03)
            }, color: { _ in cocoa })))
            feet[i].scale = SCNVector3(1, 1, s * s)
            root.addChildNode(feet[i])
        }

        head.position = SCNVector3(0, 1.22, 0.02)
        head.scale = SCNVector3(1.18, 1.18, 1.18)
        body.addChildNode(head)
        root.addChildNode(body)
        scene.rootNode.addChildNode(root)
        setUpLights()
        scene.background.contents = NSColor.clear
        setFace(.neutral)
        apply(Pose(), dt: 0)
    }

    private func facePatch(radius r: V3) -> SCNNode {
        let n = 28
        var v: [SCNVector3] = [], nm: [SCNVector3] = [], uv: [CGPoint] = [], idx: [Int32] = []
        for j in 0...n { for i in 0...n {
            let u = Float(i) / Float(n), w = Float(j) / Float(n)
            let az = (u - 0.5) * 2.10, el = -0.93 + w * 1.56
            let d = V3(sin(az) * cos(el), sin(el), cos(az) * cos(el))
            v.append(SCNVector3(d * r)); nm.append(SCNVector3(simd_normalize(d / r)))
            uv.append(CGPoint(x: CGFloat(u), y: CGFloat(1 - w)))
            if i < n && j < n { let a = Int32(j * (n + 1) + i), b = a + Int32(n + 1); idx += [a, a + 1, b + 1, a, b + 1, b] }
        } }
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: v), SCNGeometrySource(normals: nm), SCNGeometrySource(textureCoordinates: uv)],
                            elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
        faceMaterial.lightingModel = .constant
        faceMaterial.writesToDepthBuffer = false
        faceMaterial.diffuse.mipFilter = .linear
        g.materials = [faceMaterial]
        return SCNNode(geometry: g)
    }

    private func setUpLights() {
        // Soft studio environment: warm above, violet-cool below
        let env = CGContext(data: nil, width: 64, height: 32, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let g = CGGradient(colorsSpace: nil, colors: [CGColor(srgbRed: 0.68, green: 0.60, blue: 0.64, alpha: 1), CGColor(srgbRed: 0.86, green: 0.83, blue: 0.84, alpha: 1), CGColor(srgbRed: 1, green: 0.98, blue: 0.95, alpha: 1)] as CFArray, locations: [0, 0.5, 1])!
        env.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 32), options: [])
        scene.lightingEnvironment.contents = env.makeImage()!
        scene.lightingEnvironment.intensity = 0.95
        func light(_ intensity: CGFloat, _ color: NSColor, _ from: SCNVector3) {
            let n = SCNNode(); n.light = SCNLight(); n.light!.type = .directional; n.light!.intensity = intensity; n.light!.color = color
            n.position = from; n.look(at: SCNVector3(0, 0.8, 0)); scene.rootNode.addChildNode(n)
        }
        light(720, NSColor(srgbRed: 1, green: 0.95, blue: 0.88, alpha: 1), SCNVector3(-2, 3.4, 3.2))
        light(500, NSColor(srgbRed: 0.72, green: 0.82, blue: 1, alpha: 1), SCNVector3(3, 2, -2.5))
        camera.camera = SCNCamera()
        camera.camera!.fieldOfView = 16
        let dist = Self.viewHeight / 2 / tan(8 * Float.pi / 180)
        camera.position = SCNVector3(0, Self.viewHeight / 2 - 0.05, dist)
        scene.rootNode.addChildNode(camera)
    }

    func setFace(_ mood: Mood, blink: CGFloat = 0, gaze: CGPoint = .zero, talking: CGFloat = 0) {
        let q = { (v: CGFloat) in (v * 4).rounded() / 4 }
        let key = "\(mood)\(q(blink))\(q(gaze.x))\(q(gaze.y))\(q(talking))"
        if key == faceKey { return }
        faceKey = key
        if faces.count > 60 { faces.removeAll() }
        let img = faces[key] ?? drawFace(mood: mood, blink: q(blink), gaze: CGPoint(x: q(gaze.x), y: q(gaze.y)), talking: q(talking))
        faces[key] = img
        faceMaterial.diffuse.contents = img
    }

    func apply(_ p: Pose, dt: Float) {
        let sway = sin(p.step) * p.stride
        body.eulerAngles = SCNVector3(0, p.bodyYaw, p.lean + sway * 0.07)
        body.position = SCNVector3(0, p.lift + abs(cos(p.step)) * p.stride * 0.05, 0)
        body.scale = SCNVector3(1 + (1 - p.squash) * 0.5, p.squash, 1 + (1 - p.squash) * 0.5)
        head.eulerAngles = SCNVector3(p.headPitch, p.headYaw, p.headRoll - sway * 0.04)
        for (i, a) in [p.armL, p.armR].enumerated() {
            let s: Float = i == 0 ? -1 : 1, k = (a - 0.42) / 1.93          // 0 resting on her chest, 1 raised
            let swing = sway * s * 0.05
            arms[i].position = SCNVector3(s * (0.155 + 0.60 * sin(min(k, 1.25) * 1.5)), 0.535 + 0.52 * k * abs(k) + swing, 0.435 + 0.08 * k + swing)
        }
        for i in 0...1 {
            let ph = p.step + (i == 0 ? 0 : .pi), s: Float = i == 0 ? -1 : 1
            let c = cos(p.bodyYaw), sn = sin(p.bodyYaw), x = s * 0.17, z = sin(ph) * p.stride * 0.17
            feet[i].position = SCNVector3(x * c + z * sn, p.lift + max(0, cos(ph)) * p.stride * 0.10, -x * sn + z * c)
            feet[i].eulerAngles = SCNVector3(0, p.bodyYaw + s * 0.16, 0)
        }
        // Springy sprout follows the motion of her head
        if dt > 0 {
            let roll = p.headRoll + p.lean + p.headYaw * 0.5 + p.lift * 1.5
            let kick = simd_clamp((roll - lastRoll) / dt, -6, 6); lastRoll = roll
            sproutVel += (-90 * sproutAngle - 5 * sproutVel - kick * 14) * dt
            sproutAngle = simd_clamp(sproutAngle + sproutVel * dt, -0.7, 0.7)
            sprout.eulerAngles = SCNVector3(0, 0, sproutAngle)
        }
    }
}
