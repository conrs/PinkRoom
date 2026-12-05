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
final class DotRenderer {
    let roomNode = SCNNode()

    private final class Chunk {
        var dots: [PaintDot] = []
        let node = SCNNode()
        var dirty = false
    }

    private var chunks: [Chunk] = []
    private let chunkSize = 400
    private let maxDrawn = 20_000
    private let segments = 10
    private let material: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor.white
        m.isDoubleSided = true
        return m
    }()

    func add(_ dot: PaintDot) {
        if chunks.last.map({ $0.dots.count >= chunkSize }) ?? true {
            let chunk = Chunk()
            roomNode.addChildNode(chunk.node)
            chunks.append(chunk)
            while chunks.count * chunkSize > maxDrawn {
                chunks.removeFirst().node.removeFromParentNode()
            }
        }
        chunks[chunks.count - 1].dots.append(dot)
        chunks[chunks.count - 1].dirty = true
    }

    /// Rebuild the meshes that changed. Call after a batch of adds.
    func flush() {
        for chunk in chunks where chunk.dirty {
            chunk.node.geometry = geometry(for: chunk.dots)
            chunk.dirty = false
        }
    }

    private func geometry(for dots: [PaintDot]) -> SCNGeometry {
        let perDot = segments + 1
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var colors: [SIMD4<Float>] = []
        var indices: [UInt32] = []
        positions.reserveCapacity(dots.count * perDot)
        normals.reserveCapacity(dots.count * perDot)
        colors.reserveCapacity(dots.count * perDot)
        indices.reserveCapacity(dots.count * segments * 3)

        for (i, dot) in dots.enumerated() {
            let n = dot.n
            let helper: SIMD3<Float> = abs(n.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)
            let t = simd_normalize(simd_cross(n, helper))
            let b = simd_cross(n, t)
            // Lift off the surface, a little more for each newer dot, so overlaps don't flicker.
            let centre = dot.p + n * (0.002 + Float(i % 16) * 0.0002)
            let rim = dot.color.linear
            let core = simd_mix(rim, SIMD4<Float>(1, 1, 1, 1), SIMD4(repeating: 0.3))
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
