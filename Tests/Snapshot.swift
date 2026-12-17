import SceneKit

/// Renders still poses to PNG so the look can be checked without a screen.
func renderSnapshots(to dir: String) {
    let t = Date(), ch = Character()
    print(String(format: "sculpted in %.2fs", Date().timeIntervalSince(t)))
    let r = SCNRenderer(device: nil, options: nil)
    r.scene = ch.scene; r.pointOfView = ch.camera; r.autoenablesDefaultLighting = false
    let poses: [(String, Mood, Pose)] = [
        ("1", .neutral, Pose()),
        ("2", .happy, Pose(headRoll: 0.12, armR: 2.5)),
        ("3", .annoyed, Pose(headYaw: 0.3, headPitch: 0.1)),
        ("4", .surprised, Pose(armL: 2.1, armR: 2.1, squash: 1.05)),
        ("5", .sleepy, Pose(headPitch: 0.2, headRoll: 0.2)),
        ("6", .smug, Pose(headYaw: -0.45, headRoll: -0.1)),
        ("7", .neutral, Pose(headYaw: 0.1, bodyYaw: 1.1, step: 1.2, stride: 1)),
        ("8", .sad, Pose(headPitch: 0.15)),
    ]
    let w = 480, h = 520, sheet = NSImage(size: NSSize(width: w * 4, height: h * 2))
    sheet.lockFocus()
    NSColor(srgbRed: 0.36, green: 0.33, blue: 0.58, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: w * 4, height: h * 2).fill()
    for (i, p) in poses.enumerated() {
        ch.setFace(p.1, gaze: CGPoint(x: CGFloat(p.2.headYaw), y: 0)); ch.apply(p.2, dt: 0)
        let img = r.snapshot(atTime: 0, with: CGSize(width: w, height: h), antialiasingMode: .multisampling4X)
        img.draw(in: NSRect(x: (i % 4) * w, y: (1 - i / 4) * h, width: w, height: h))
    }
    sheet.unlockFocus()
    let rep = NSBitmapImageRep(data: sheet.tiffRepresentation!)!
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: dir + "/poses.png"))
}
