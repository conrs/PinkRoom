import SceneKit
import UIKit
import simd

/// A gem the server hid on a real surface, in frame F.
struct Find: Decodable {
    let ref: String
    let x, y, z: Double
    let nx, ny, nz: Double?
    let kind: String?
    let domain: String?
    let logo: String?
    let foundBy: String?
    let isFound: Bool

    private enum CodingKeys: String, CodingKey {
        case ref, x, y, z, nx, ny, nz, kind, domain, logo, foundBy, foundAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let s = try? c.decode(String.self, forKey: .ref) {
            ref = s
        } else {
            ref = String(try c.decode(Int.self, forKey: .ref))
        }
        x = try c.decode(Double.self, forKey: .x)
        y = try c.decode(Double.self, forKey: .y)
        z = try c.decode(Double.self, forKey: .z)
        nx = try? c.decodeIfPresent(Double.self, forKey: .nx)
        ny = try? c.decodeIfPresent(Double.self, forKey: .ny)
        nz = try? c.decodeIfPresent(Double.self, forKey: .nz)
        kind = try? c.decodeIfPresent(String.self, forKey: .kind)
        domain = try? c.decodeIfPresent(String.self, forKey: .domain)
        logo = try? c.decodeIfPresent(String.self, forKey: .logo)
        foundBy = try? c.decodeIfPresent(String.self, forKey: .foundBy)
        let foundAt = c.contains(.foundAt) && !((try? c.decodeNil(forKey: .foundAt)) ?? true)
        isFound = foundAt || foundBy != nil
    }

    var p: SIMD3<Float> { SIMD3(Float(x), Float(y), Float(z)) }

    var n: SIMD3<Float> {
        let v = SIMD3(Float(nx ?? 0), Float(ny ?? 1), Float(nz ?? 0))
        return simd_length(v) > 1e-4 ? simd_normalize(v) : SIMD3(0, 1, 0)
    }
}

struct FindsPage: Decodable {
    let finds: [Find]
    let total: Int?
    let found: Int?
}

enum ClaimResult {
    case found
    case taken(by: String?)
    case tooFar
    case failed
}

enum FindRule {
    /// Shown from 1.5 m, fully in by 1.0 m.
    static let showFrom: Float = 1.5
    static let fullAt: Float = 1.0
    /// A tap's raycast must land this close to a find.
    static let tapReach: Float = 0.15

    static func opacity(distance d: Float) -> Float {
        min(1, max(0, (showFrom - d) / (showFrom - fullAt)))
    }
}

/// Draws the unfound finds as spinning pink gems (or their logos) under the room node.
final class FindsLayer {
    let node = SCNNode()

    private final class Item {
        let find: Find
        let node = SCNNode()
        let gem: SCNNode
        init(find: Find, gem: SCNNode) {
            self.find = find
            self.gem = gem
        }
    }

    private var items: [String: Item] = [:]

    /// The server's list: add new unfound finds, drop found or vanished ones.
    func update(_ finds: [Find]) {
        var live = Set<String>()
        for find in finds where !find.isFound {
            live.insert(find.ref)
            if items[find.ref] == nil { items[find.ref] = make(find) }
        }
        for ref in items.keys where !live.contains(ref) { remove(ref) }
    }

    func markFound(_ ref: String) { remove(ref) }

    /// Fade each find by the camera's distance (camera in F).
    func fade(camera: SIMD3<Float>) {
        for item in items.values {
            let o = FindRule.opacity(distance: simd_distance(camera, item.find.p))
            item.node.isHidden = o <= 0
            item.node.opacity = CGFloat(o)
        }
    }

    /// The visible find nearest `p` (in F), if one is within reach.
    func find(near p: SIMD3<Float>, within reach: Float) -> String? {
        items.values
            .filter { !$0.node.isHidden && simd_distance($0.find.p, p) <= reach }
            .min { simd_distance($0.find.p, p) < simd_distance($1.find.p, p) }?
            .find.ref
    }

    /// A burst of pink sparks where the find was.
    func sparkle(_ ref: String) {
        guard let item = items[ref] else { return }
        let burst = SCNNode()
        burst.simdPosition = item.find.p + item.find.n * 0.05
        let ps = SCNParticleSystem()
        ps.particleImage = Self.sparkImage
        ps.birthRate = 600
        ps.emissionDuration = 0.12
        ps.loops = false
        ps.particleLifeSpan = 0.9
        ps.particleLifeSpanVariation = 0.4
        ps.particleVelocity = 0.7
        ps.particleVelocityVariation = 0.4
        ps.spreadingAngle = 180
        ps.particleSize = 0.014
        ps.particleSizeVariation = 0.008
        ps.particleColor = UIColor(red: 1, green: 0.73, blue: 1, alpha: 1)
        ps.particleColorVariation = SCNVector4(0, 0, 0.4, 0)
        ps.blendMode = .additive
        ps.isLightingEnabled = false
        ps.dampingFactor = 2
        burst.addParticleSystem(ps)
        node.addChildNode(burst)
        burst.runAction(.sequence([.wait(duration: 2.5), .removeFromParentNode()]))
    }

    private func remove(_ ref: String) {
        items.removeValue(forKey: ref)?.node.removeFromParentNode()
    }

    private func make(_ find: Find) -> Item {
        let gem = SCNNode(geometry: Self.gemGeometry)
        gem.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 3)))
        let item = Item(find: find, gem: gem)

        // Local +Y is the surface normal; the gem floats just off the surface.
        item.node.simdPosition = find.p
        item.node.simdOrientation = simd_quatf(from: SIMD3(0, 1, 0), to: find.n)
        item.node.isHidden = true
        item.node.opacity = 0

        let bob = SCNNode()
        bob.simdPosition = SIMD3(0, 0.05, 0)
        bob.runAction(.repeatForever(.sequence([
            .moveBy(x: 0, y: 0.012, z: 0, duration: 1.1),
            .moveBy(x: 0, y: -0.012, z: 0, duration: 1.1),
        ])))
        bob.addChildNode(Self.halo())
        bob.addChildNode(gem)
        item.node.addChildNode(bob)
        node.addChildNode(item.node)

        if find.kind == "logo", let logo = find.logo, let url = URL(string: logo) {
            Task { @MainActor [weak self] in
                guard let image = await LogoLoader.shared.image(at: url),
                      let self, self.items[find.ref] === item else { return }
                let plane = SCNPlane(width: 0.1, height: 0.1 * image.size.height / max(1, image.size.width))
                let m = SCNMaterial()
                m.lightingModel = .constant
                m.diffuse.contents = image
                m.isDoubleSided = true
                plane.materials = [m]
                let logoNode = SCNNode(geometry: plane)
                logoNode.constraints = [SCNBillboardConstraint()]
                item.gem.removeFromParentNode()
                bob.addChildNode(logoNode)
            }
        }
        return item
    }

    // MARK: Looks

    /// An octahedron about 8 cm tall. Faces shaded by hand: the scene has no lights.
    private static let gemGeometry: SCNGeometry = {
        let h: Float = 0.04, w: Float = 0.028
        let top = SIMD3<Float>(0, h, 0), bottom = SIMD3<Float>(0, -h, 0)
        let ring: [SIMD3<Float>] = [SIMD3(w, 0, 0), SIMD3(0, 0, w), SIMD3(-w, 0, 0), SIMD3(0, 0, -w)]
        let base = Pink.draki.linear
        var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [], colors: [SIMD4<Float>] = []
        var indices: [UInt16] = []
        for i in 0..<4 {
            let a = ring[i], b = ring[(i + 1) % 4]
            for (tri, shade) in [([top, b, a], Float(1)), ([bottom, a, b], Float(0.62))] {
                let n = simd_normalize(simd_cross(tri[1] - tri[0], tri[2] - tri[0]))
                // Alternate faces brighter, so the spin catches the "light".
                let lift: Float = i % 2 == 0 ? 0.35 : 0
                let c = simd_mix(base * shade, SIMD4(1, 1, 1, 1), SIMD4(repeating: lift))
                for v in tri {
                    indices.append(UInt16(positions.count))
                    positions.append(v); normals.append(n); colors.append(SIMD4(c.x, c.y, c.z, 1))
                }
            }
        }
        let colorData = colors.withUnsafeBufferPointer { Data(buffer: $0) }
        let geometry = SCNGeometry(
            sources: [
                SCNGeometrySource(vertices: positions.map { SCNVector3($0) }),
                SCNGeometrySource(normals: normals.map { SCNVector3($0) }),
                SCNGeometrySource(data: colorData, semantic: .color, vectorCount: colors.count,
                                  usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: 4,
                                  dataOffset: 0, dataStride: MemoryLayout<SIMD4<Float>>.stride),
            ],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)]
        )
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor.white
        m.isDoubleSided = true
        geometry.materials = [m]
        return geometry
    }()

    /// A soft pink glow that always faces the camera.
    private static func halo() -> SCNNode {
        let plane = SCNPlane(width: 0.22, height: 0.22)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = glowImage
        m.blendMode = .add
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        plane.materials = [m]
        let node = SCNNode(geometry: plane)
        node.constraints = [SCNBillboardConstraint()]
        node.renderingOrder = 10
        return node
    }

    private static let glowImage = radial(size: 128, color: UIColor(red: 1, green: 0.73, blue: 1, alpha: 1), alpha: 0.75)
    private static let sparkImage = radial(size: 32, color: .white, alpha: 1)

    private static func radial(size: CGFloat, color: UIColor, alpha: CGFloat) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { ctx in
            let colors = [color.withAlphaComponent(alpha).cgColor, color.withAlphaComponent(0).cgColor] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) else { return }
            let c = CGPoint(x: size / 2, y: size / 2)
            ctx.cgContext.drawRadialGradient(gradient, startCenter: c, startRadius: 0, endCenter: c, endRadius: size / 2, options: [])
        }
    }
}
