import SceneKit
import simd

typealias V3 = SIMD3<Float>

// Signed-distance building blocks
func sdEllipsoid(_ p: V3, _ c: V3, _ r: V3) -> Float {
    let q = p - c
    let k0 = simd_length(q / r), k1 = simd_length(q / (r * r))
    return k1 < 1e-6 ? -min(r.x, min(r.y, r.z)) : k0 * (k0 - 1) / k1
}

struct Cone {
    var a: V3, b: V3, ra: Float, rb: Float
    @inline(__always) func d(_ p: V3) -> Float {
        let ab = b - a, t = simd_clamp(simd_dot(p - a, ab) / max(simd_dot(ab, ab), 1e-6), 0, 1)
        return simd_length(p - a - ab * t) - (ra + (rb - ra) * t)
    }
}

@inline(__always) func smin(_ a: Float, _ b: Float, _ k: Float) -> Float {
    let h = max(k - abs(a - b), 0) / k
    return min(a, b) - h * h * k * 0.25
}
@inline(__always) func smax(_ a: Float, _ b: Float, _ k: Float) -> Float { -smin(-a, -b, k) }
func mix(_ a: V3, _ b: V3, _ t: Float) -> V3 { a + (b - a) * simd_clamp(t, 0, 1) }
func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = simd_clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
}
/// sRGB hex to the linear colour SceneKit expects for vertex colours
func hex(_ h: Int) -> V3 {
    func c(_ v: Int) -> Float { powf(Float(v & 255) / 255, 2.2) }
    return V3(c(h >> 16), c(h >> 8), c(h))
}

/// Meshes a distance field with surface nets, baking colour and soft occlusion into the vertices.
func sculpt(min lo: V3, max hi: V3, cell: Float, sdf: @escaping (V3) -> Float, color: @escaping (V3) -> V3) -> SCNGeometry {
    let nx = Int((hi.x - lo.x) / cell) + 2, ny = Int((hi.y - lo.y) / cell) + 2, nz = Int((hi.z - lo.z) / cell) + 2
    func at(_ x: Int, _ y: Int, _ z: Int) -> Int { x + nx * (y + ny * z) }
    func pos(_ x: Int, _ y: Int, _ z: Int) -> V3 { lo + V3(Float(x), Float(y), Float(z)) * cell }
    var field = [Float](repeating: 0, count: nx * ny * nz)
    field.withUnsafeMutableBufferPointer { buf in
        let b = UncheckedBuf(p: buf.baseAddress!)
        DispatchQueue.concurrentPerform(iterations: nz) { z in
            for y in 0..<ny { for x in 0..<nx { b.p[at(x, y, z)] = sdf(pos(x, y, z)) } }
        }
    }
    var index = [Int32](repeating: -1, count: field.count)
    var verts: [V3] = []
    let corners = (0..<8).map { ($0 & 1, ($0 >> 1) & 1, ($0 >> 2) & 1) }
    var edges: [(Int, Int)] = []
    for i in 0..<8 { for bit in [1, 2, 4] where i & bit == 0 { edges.append((i, i | bit)) } }
    var v = [Float](repeating: 0, count: 8)
    for z in 0..<nz - 1 { for y in 0..<ny - 1 { for x in 0..<nx - 1 {
        var neg = 0
        for i in 0..<8 { let c = corners[i]; v[i] = field[at(x + c.0, y + c.1, z + c.2)]; if v[i] < 0 { neg += 1 } }
        if neg == 0 || neg == 8 { continue }
        var sum = V3.zero, n: Float = 0
        for (a, b) in edges where (v[a] < 0) != (v[b] < 0) {
            let t = v[a] / (v[a] - v[b]), ca = corners[a], cb = corners[b]
            let pa = V3(Float(ca.0), Float(ca.1), Float(ca.2)), pb = V3(Float(cb.0), Float(cb.1), Float(cb.2))
            sum += pa + (pb - pa) * t; n += 1
        }
        index[at(x, y, z)] = Int32(verts.count)
        verts.append(pos(x, y, z) + sum / n * cell)
    } } }
    let e = cell * 0.7
    var normals: [V3] = [], colors: [V3] = []
    func normal(_ p: V3) -> V3 {
        let g = V3(sdf(p + V3(e, 0, 0)) - sdf(p - V3(e, 0, 0)),
                   sdf(p + V3(0, e, 0)) - sdf(p - V3(0, e, 0)),
                   sdf(p + V3(0, 0, e)) - sdf(p - V3(0, 0, e)))
        return simd_length(g) > 1e-8 ? simd_normalize(g) : V3(0, 1, 0)
    }
    for i in verts.indices {
        // Settle each vertex onto the true surface so shading has no grid terracing
        for _ in 0..<2 { verts[i] -= normal(verts[i]) * simd_clamp(sdf(verts[i]), -cell * 0.4, cell * 0.4) }
        let p = verts[i], n = normal(p)
        var occ: Float = 0, w: Float = 1
        for i in 1...4 { let h = 0.022 * Float(i); occ += max(h - sdf(p + n * h), 0) * w; w *= 0.75 }
        normals.append(n)
        colors.append(color(p) * simd_clamp(1 - occ * 5, 0.35, 1))
    }
    var tris: [Int32] = []
    func quad(_ a: Int32, _ b: Int32, _ c: Int32, _ d: Int32) {
        if a < 0 || b < 0 || c < 0 || d < 0 { return }
        let pa = verts[Int(a)], pb = verts[Int(b)], pc = verts[Int(c)], pd = verts[Int(d)]
        let out = simd_dot(simd_cross(pc - pa, pd - pb), normals[Int(a)] + normals[Int(c)]) > 0
        tris += out ? [a, b, c, a, c, d] : [a, c, b, a, d, c]
    }
    for z in 1..<nz - 1 { for y in 1..<ny - 1 { for x in 1..<nx - 1 {
        let s = field[at(x, y, z)] < 0
        if s != (field[at(x + 1, y, z)] < 0) { quad(index[at(x, y, z)], index[at(x, y - 1, z)], index[at(x, y - 1, z - 1)], index[at(x, y, z - 1)]) }
        if s != (field[at(x, y + 1, z)] < 0) { quad(index[at(x, y, z)], index[at(x - 1, y, z)], index[at(x - 1, y, z - 1)], index[at(x, y, z - 1)]) }
        if s != (field[at(x, y, z + 1)] < 0) { quad(index[at(x, y, z)], index[at(x - 1, y, z)], index[at(x - 1, y - 1, z)], index[at(x, y - 1, z)]) }
    } } }
    let flat = colors.flatMap { [$0.x, $0.y, $0.z] }
    let colorData = flat.withUnsafeBytes { Data($0) }
    let geo = SCNGeometry(sources: [
        SCNGeometrySource(vertices: verts.map { SCNVector3($0) }),
        SCNGeometrySource(normals: normals.map { SCNVector3($0) }),
        SCNGeometrySource(data: colorData, semantic: .color, vectorCount: colors.count, usesFloatComponents: true,
                          componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
    ], elements: [SCNGeometryElement(indices: tris, primitiveType: .triangles)])
    let m = SCNMaterial()
    m.lightingModel = .physicallyBased
    m.diffuse.contents = NSColor.white
    m.roughness.contents = 0.72
    m.metalness.contents = 0.0
    geo.materials = [m]
    return geo
}

struct UncheckedBuf: @unchecked Sendable { let p: UnsafeMutablePointer<Float> }
