import ARKit
import CoreVideo
import simd

/// Reads real colours for world points from the camera image (docs/BRIEF.md, "Room colours").
/// capturedImage is YCbCr 4:2:0 bi-planar, full range; .landscapeRight is its native orientation.
struct CameraColors {
    private let camera: ARCamera
    private let viewToCamera: simd_float4x4
    private let width, height: Int
    private let y: UnsafePointer<UInt8>
    private let cbcr: UnsafePointer<UInt8>
    private let bpr0, bpr1: Int

    /// Locks the image for the length of `body`. nil inside if the image isn't the expected format.
    static func with<T>(_ frame: ARFrame, _ body: (CameraColors?) -> T) -> T {
        let image = frame.capturedImage
        guard CVPixelBufferGetPlaneCount(image) == 2,
              CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess else { return body(nil) }
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        guard let y = CVPixelBufferGetBaseAddressOfPlane(image, 0),
              let cbcr = CVPixelBufferGetBaseAddressOfPlane(image, 1) else { return body(nil) }
        let colors = CameraColors(
            camera: frame.camera,
            viewToCamera: simd_inverse(frame.camera.transform),
            width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image),
            y: UnsafePointer(y.assumingMemoryBound(to: UInt8.self)),
            cbcr: UnsafePointer(cbcr.assumingMemoryBound(to: UInt8.self)),
            bpr0: CVPixelBufferGetBytesPerRowOfPlane(image, 0),
            bpr1: CVPixelBufferGetBytesPerRowOfPlane(image, 1)
        )
        return body(colors)
    }

    /// 0xRRGGBB at a world point, or nil if it's behind the camera or outside the image.
    func rgb(at world: SIMD3<Float>) -> Int? {
        guard let (r, g, b) = sample(world) else { return nil }
        return Self.pack(r, g, b)
    }

    /// The average colour of the points that are in view, or nil if none are.
    func average(_ worlds: [SIMD3<Float>]) -> Int? {
        var sum = SIMD3<Double>.zero, count = 0
        for p in worlds {
            guard let (r, g, b) = sample(p) else { continue }
            sum += SIMD3(r, g, b)
            count += 1
        }
        guard count > 0 else { return nil }
        let avg = sum / Double(count)
        return Self.pack(avg.x, avg.y, avg.z)
    }

    private func sample(_ world: SIMD3<Float>) -> (Double, Double, Double)? {
        // projectPoint also maps points behind the camera into the image: keep only those in front (-Z).
        guard (viewToCamera * SIMD4(world, 1)).z < 0 else { return nil }
        let pt = camera.projectPoint(world, orientation: .landscapeRight,
                                     viewportSize: CGSize(width: width, height: height))
        guard pt.x.isFinite, pt.y.isFinite else { return nil }
        let x = Int(pt.x), yy = Int(pt.y)
        guard x >= 0, yy >= 0, x < width, yy < height else { return nil }
        let luma = Double(y[yy * bpr0 + x])
        let cb = Double(cbcr[(yy / 2) * bpr1 + (x / 2) * 2])
        let cr = Double(cbcr[(yy / 2) * bpr1 + (x / 2) * 2 + 1])
        return Self.rgb(y: luma, cb: cb, cr: cr)
    }

    /// BT.601 full range.
    static func rgb(y: Double, cb: Double, cr: Double) -> (Double, Double, Double) {
        (y + 1.402 * (cr - 128),
         y - 0.344136 * (cb - 128) - 0.714136 * (cr - 128),
         y + 1.772 * (cb - 128))
    }

    static func pack(_ r: Double, _ g: Double, _ b: Double) -> Int {
        func c(_ v: Double) -> Int { Int(min(255, max(0, v.rounded()))) }
        return c(r) << 16 | c(g) << 8 | c(b)
    }
}
