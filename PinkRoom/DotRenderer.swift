import SceneKit
import simd

/// One dot of paint, in the room frame F.
struct PaintDot {
    var p: SIMD3<Float>
    var n: SIMD3<Float>
    var r: Float
    var color: Pink

    var wire: WireDot {
        WireDot(x: rounded(p.x), y: rounded(p.y), z: rounded(p.z),
                nx: rounded(n.x), ny: rounded(n.y), nz: rounded(n.z),
                r: rounded(r, 10000), c: color.rawValue)
    }
}

extension PaintDot {
    init(remote d: RemoteDot) {
        var n = SIMD3(Float(d.nx ?? 0), Float(d.ny ?? 1), Float(d.nz ?? 0))
        n = simd_length(n) > 1e-4 ? simd_normalize(n) : SIMD3(0, 1, 0)
        self.init(p: SIMD3(Float(d.x), Float(d.y), Float(d.z)), n: n,
                  r: min(max(Float(d.r ?? 0.02), 0.005), 0.1), color: Pink(server: d.c))
    }
}

/// Draws paint as flat discs, merged into chunked meshes so 20k dots stay cheap.
/// Everything hangs off `roomNode`, whose transform is F: move F and all paint follows.
/// Scrubs wear dots down: drawn at opacity 1 - wear, gone at wear >= 1.
final class DotRenderer {
    let roomNode = SCNNode()

    private struct Entry {
        var dot: PaintDot
        var id: Int?
        var wear: Float = 0
    }

    private final class Chunk {
        var dots: [Entry] = []
        let node = SCNNode()
        var dirty = false
        var dead = false
    }

    private struct Ref {
        let chunk: Chunk
        let index: Int
    }

    /// A dot's position to the millimetre, to match our own dots with their echo from the server.
    private struct EchoKey: Hashable {
        let x, y, z: Int
        init(_ x: Double, _ y: Double, _ z: Double) {
            self.x = Int((x * 1000).rounded()); self.y = Int((y * 1000).rounded()); self.z = Int((z * 1000).rounded())
        }
    }

    private var chunks: [Chunk] = []
    private var dotCells: [SIMD3<Int32>: [Ref]] = [:]
    private var scrubCells: [SIMD3<Int32>: [Scrub]] = [:]
    private var maxScrubRadius: Float = 0
    private var unconfirmed: [EchoKey: Ref] = [:]
    private let chunkSize = 400
    private let maxDrawn = 20_000
    private let segments = 10
    private let material: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor.white
        m.isDoubleSided = true
        // Vertex alpha fades scrubbed dots. Colours are premultiplied below.
        m.blendMode = .alpha
        m.transparencyMode = .aOne
        m.writesToDepthBuffer = false
        return m
    }()

    /// A dot from the server. Scrubs we already know wear it as it arrives.
    func add(_ dot: PaintDot, id: Int?) {
        var entry = Entry(dot: dot, id: id)
        for cell in ScrubRule.cells(around: dot.p, reach: maxScrubRadius) {
            for scrub in scrubCells[cell] ?? [] {
                entry.wear += ScrubRule.wear(dot: dot.p, id: id, scrub: scrub)
            }
        }
        _ = append(entry)
    }

    /// A dot sprayed on this phone. Fresh, so earlier scrubs don't touch it; it gets its id from its echo.
    func addLocal(_ dot: PaintDot) {
        let ref = append(Entry(dot: dot, id: nil))
        let w = dot.wire
        unconfirmed[EchoKey(w.x, w.y, w.z)] = ref
    }

    /// Our own dot came back from the server: give the local copy its id. False if it isn't one we drew.
    func confirmEcho(_ remote: RemoteDot) -> Bool {
        guard let ref = unconfirmed.removeValue(forKey: EchoKey(remote.x, remote.y, remote.z)) else { return false }
        if !ref.chunk.dead { ref.chunk.dots[ref.index].id = remote.id }
        return true
    }

    /// Wear every dot this scrub reaches, and remember it for dots that arrive later.
    func apply(_ scrub: Scrub) {
        let r = scrub.radius
        guard r > 0 else { return }
        scrubCells[ScrubRule.cellOf(scrub.p), default: []].append(scrub)
        maxScrubRadius = max(maxScrubRadius, r)
        for cell in ScrubRule.cells(around: scrub.p, reach: r) {
            for ref in dotCells[cell] ?? [] where !ref.chunk.dead {
                let entry = ref.chunk.dots[ref.index]
                guard entry.wear < 1 else { continue }
                let w = ScrubRule.wear(dot: entry.dot.p, id: entry.id, scrub: scrub)
                if w > 0 {
                    ref.chunk.dots[ref.index].wear += w
                    ref.chunk.dirty = true
                }
            }
        }
    }

    private func append(_ entry: Entry) -> Ref {
        if chunks.last.map({ $0.dots.count >= chunkSize }) ?? true {
            let chunk = Chunk()
            roomNode.addChildNode(chunk.node)
            chunks.append(chunk)
            while chunks.count * chunkSize > maxDrawn {
                retire(chunks.removeFirst())
            }
        }
        let chunk = chunks[chunks.count - 1]
        chunk.dots.append(entry)
        chunk.dirty = true
        let ref = Ref(chunk: chunk, index: chunk.dots.count - 1)
        dotCells[ScrubRule.cellOf(entry.dot.p), default: []].append(ref)
        return ref
    }

    private func retire(_ chunk: Chunk) {
        chunk.dead = true
        chunk.node.removeFromParentNode()
        for cell in Set(chunk.dots.map { ScrubRule.cellOf($0.dot.p) }) {
            dotCells[cell]?.removeAll { $0.chunk === chunk }
            if dotCells[cell]?.isEmpty == true { dotCells[cell] = nil }
        }
    }

    /// Rebuild the meshes that changed. Call after a batch of adds or scrubs.
    func flush() {
        for chunk in chunks where chunk.dirty {
            let visible = chunk.dots.filter { $0.wear < 1 }
            chunk.node.geometry = visible.isEmpty ? nil : geometry(for: visible)
            chunk.dirty = false
        }
    }

    private func geometry(for entries: [Entry]) -> SCNGeometry {
        let perDot = segments + 1
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var colors: [SIMD4<Float>] = []
        var indices: [UInt32] = []
        positions.reserveCapacity(entries.count * perDot)
        normals.reserveCapacity(entries.count * perDot)
        colors.reserveCapacity(entries.count * perDot)
        indices.reserveCapacity(entries.count * segments * 3)

        for (i, entry) in entries.enumerated() {
            let dot = entry.dot
            let n = dot.n
            let helper: SIMD3<Float> = abs(n.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)
            let t = simd_normalize(simd_cross(n, helper))
            let b = simd_cross(n, t)
            // Lift off the surface, a little more for each newer dot, so overlaps don't flicker.
            let centre = dot.p + n * (0.002 + Float(i % 16) * 0.0002)
            let alpha = max(0, 1 - entry.wear)
            let fullRim = dot.color.linear
            let fullCore = simd_mix(fullRim, SIMD4<Float>(1, 1, 1, 1), SIMD4(repeating: 0.3))
            let rim = SIMD4(SIMD3(fullRim.x, fullRim.y, fullRim.z) * alpha, alpha)
            let core = SIMD4(SIMD3(fullCore.x, fullCore.y, fullCore.z) * alpha, alpha)
            let base = UInt32(positions.count)

            positions.append(centre); normals.append(n); colors.append(core)
            for s in 0..<segments {
                // A little wobble on the rim so it reads as spray, not stickers.
                let angle = Float(s) / Float(segments) * 2 * .pi
                let wobble = 1 + 0.12 * sin(angle * 3 + Float(i))
                positions.append(centre + (t * cos(angle) + b * sin(angle)) * dot.r * wobble)
                normals.append(n)
                colors.append(rim)
            }
            for s in 0..<UInt32(segments) {
                indices += [base, base + 1 + s, base + 1 + (s + 1) % UInt32(segments)]
            }
        }

        let vertexSource = SCNGeometrySource(vertices: positions.map { SCNVector3($0) })
        let normalSource = SCNGeometrySource(normals: normals.map { SCNVector3($0) })
        let colorData = colors.withUnsafeBufferPointer { Data(buffer: $0) }
        let colorSource = SCNGeometrySource(
            data: colorData, semantic: .color, vectorCount: colors.count,
            usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: 4,
            dataOffset: 0, dataStride: MemoryLayout<SIMD4<Float>>.stride
        )
        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        let geometry = SCNGeometry(sources: [vertexSource, normalSource, colorSource], elements: [element])
        geometry.materials = [material]
        return geometry
    }
}
