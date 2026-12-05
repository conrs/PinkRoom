import simd

/// The shared room frame F (docs/BRIEF.md), built the same way on every phone from the anchor QR.
/// Origin at the QR centre, Y is world up, Z is the QR's facing direction flattened to horizontal.
struct RoomFrame: Equatable {
    /// Room to world.
    let matrix: simd_float4x4
    /// World to room.
    let inverse: simd_float4x4

    init(matrix: simd_float4x4) {
        self.matrix = matrix
        self.inverse = matrix.inverse
    }

    /// From an ARImageAnchor's transform. The image normal is its local +Y (column 1).
    init(anchorTransform t: simd_float4x4) {
        let origin = SIMD3(t.columns.3.x, t.columns.3.y, t.columns.3.z)
        var z = SIMD3(t.columns.1.x, 0, t.columns.1.z)
        if simd_length(z) < 0.3 {
            // QR lies flat: use its local +Z instead.
            z = SIMD3(t.columns.2.x, 0, t.columns.2.z)
        }
        z = simd_length(z) > 1e-4 ? simd_normalize(z) : SIMD3(0, 0, 1)
        let y = SIMD3<Float>(0, 1, 0)
        let x = simd_normalize(simd_cross(y, z))
        self.init(matrix: simd_float4x4(columns: (
            SIMD4(x, 0), SIMD4(y, 0), SIMD4(z, 0), SIMD4(origin, 1)
        )))
    }

    static let identity = RoomFrame(matrix: matrix_identity_float4x4)

    func toRoom(point p: SIMD3<Float>) -> SIMD3<Float> {
        let r = inverse * SIMD4(p, 1)
        return SIMD3(r.x, r.y, r.z)
    }

    func toRoom(direction d: SIMD3<Float>) -> SIMD3<Float> {
        let r = inverse * SIMD4(d, 0)
        return SIMD3(r.x, r.y, r.z)
    }

    func toWorld(point p: SIMD3<Float>) -> SIMD3<Float> {
        let r = matrix * SIMD4(p, 1)
        return SIMD3(r.x, r.y, r.z)
    }

    /// Close enough that re-applying it would only add jitter.
    func isClose(to other: RoomFrame, metres: Float = 0.015, degrees: Float = 1.5) -> Bool {
        let a = matrix.columns.3, b = other.matrix.columns.3
        let moved = simd_length(SIMD3(a.x - b.x, a.y - b.y, a.z - b.z))
        let za = matrix.columns.2, zb = other.matrix.columns.2
        let cosAngle = za.x * zb.x + za.y * zb.y + za.z * zb.z
        return moved < metres && cosAngle > cos(degrees * .pi / 180)
    }
}
