import Foundation
import simd

/// A scrub as the phone sends it: room frame F, metres.
struct WireScrub: Encodable, Equatable {
    var x, y, z: Double
    var r: Double
    var amount: Double
}

/// A scrub as the server returns it. `upto` is the newest paint id when it arrived.
struct Scrub: Decodable {
    let id: Int
    let x, y, z: Double
    let r: Double?
    let amount: Double?
    let upto: Int?

    var p: SIMD3<Float> { SIMD3(Float(x), Float(y), Float(z)) }
    var radius: Float { Float(r ?? 0.12) }
}

struct ScrubPage: Decodable {
    let scrubs: [Scrub]
    let next: Int?
}

enum ScrubRule {
    static let radius = 0.12
    static let amount = 0.12
    /// Too far away to count as rubbing.
    static let maxReach: Float = 0.45
    /// The phone has to move this much between samples.
    static let minMove: Float = 0.015
    /// Spatial hash cell size, metres.
    static let cell: Float = 0.25

    /// The wear one scrub adds to one dot. The same rule as the big screen:
    /// only paint at or before `upto`, linear falloff to zero at `r`.
    /// A dot with no id yet is this phone's own, not yet echoed, so it's older than any new scrub.
    static func wear(dot p: SIMD3<Float>, id: Int?, scrub s: Scrub) -> Float {
        if let id, id > (s.upto ?? 0) { return 0 }
        let r = s.radius
        guard r > 0 else { return 0 }
        return Float(s.amount ?? amount) * max(0, 1 - simd_distance(p, s.p) / r)
    }

    static func cellOf(_ p: SIMD3<Float>) -> SIMD3<Int32> {
        SIMD3(Int32((p.x / cell).rounded(.down)), Int32((p.y / cell).rounded(.down)), Int32((p.z / cell).rounded(.down)))
    }

    /// Every cell within `reach` metres of `p`'s cell.
    static func cells(around p: SIMD3<Float>, reach: Float) -> [SIMD3<Int32>] {
        let c = cellOf(p)
        let k = Int32(max(1, (reach / cell).rounded(.up)))
        var out: [SIMD3<Int32>] = []
        for dx in -k...k { for dy in -k...k { for dz in -k...k { out.append(c &+ SIMD3(dx, dy, dz)) } } }
        return out
    }
}
