import XCTest
import simd
@testable import PinkRoom

final class PinkRoomTests: XCTestCase {
    private func assertClose(_ a: SIMD3<Float>, _ b: SIMD3<Float>, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThan(simd_distance(a, b), 1e-4, "\(a) != \(b)", file: file, line: line)
    }

    /// A QR on a wall, facing world +X, its centre at (1, 1.5, -2).
    func testFrameFromWallQR() {
        // Image local +Y (normal) -> world +X; local +Z -> world +Y; local +X -> world +Z.
        let t = simd_float4x4(columns: (
            SIMD4(0, 0, 1, 0), SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(1, 1.5, -2, 1)
        ))
        let f = RoomFrame(anchorTransform: t)
        assertClose(f.toRoom(point: SIMD3(1, 1.5, -2)), SIMD3(0, 0, 0))
        // One metre in front of the QR is +Z in F; one metre up is +Y.
        assertClose(f.toRoom(point: SIMD3(2, 1.5, -2)), SIMD3(0, 0, 1))
        assertClose(f.toRoom(point: SIMD3(1, 2.5, -2)), SIMD3(0, 1, 0))
        assertClose(f.toRoom(direction: SIMD3(0, 1, 0)), SIMD3(0, 1, 0))
    }

    /// A QR lying flat on a table: falls back to local +Z for the facing direction.
    func testFrameFromFlatQR() {
        let t = simd_float4x4(columns: (
            SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 0.8, 0, 1)
        ))
        let f = RoomFrame(anchorTransform: t)
        assertClose(f.toRoom(point: SIMD3(0, 0.8, 1)), SIMD3(0, 0, 1))
        assertClose(f.toRoom(point: SIMD3(0, 1.8, 0)), SIMD3(0, 1, 0))
    }

    func testRoundTrip() {
        let t = simd_float4x4(simd_quatf(angle: 0.7, axis: simd_normalize(SIMD3(0.3, 1, 0.2))))
        var m = t
        m.columns.3 = SIMD4(0.4, 1.1, -3, 1)
        let f = RoomFrame(anchorTransform: m)
        let p = SIMD3<Float>(0.25, -0.5, 2)
        assertClose(f.toWorld(point: f.toRoom(point: p)), p)
    }

    func testAnchorQRMatchesSVG() throws {
        let runs = AnchorImage.runs()
        XCTAssertFalse(runs.isEmpty)
        // First row: dark modules 0-6 (finder), 9-10, ...
        XCTAssertEqual(runs.first, AnchorImage.Run(x: 2, y: 2, width: 7))
        XCTAssertTrue(runs.allSatisfy { $0.x >= 2 && $0.x + $0.width <= 35 && $0.y >= 2 && $0.y < 35 })

        let ppm = 4
        let image = try XCTUnwrap(AnchorImage.cgImage(pixelsPerModule: ppm))
        XCTAssertEqual(image.width, 33 * ppm)
        let data = try XCTUnwrap(image.dataProvider?.data as Data?)
        func dark(_ col: Int, _ row: Int) -> Bool {
            data[(row * ppm + ppm / 2) * image.bytesPerRow + col * ppm + ppm / 2] < 128
        }
        XCTAssertTrue(dark(0, 0))   // finder corner, top left
        XCTAssertFalse(dark(7, 0))  // separator
        XCTAssertFalse(dark(1, 1))  // finder's white ring
        XCTAssertTrue(dark(2, 2))   // finder's centre
        XCTAssertTrue(dark(32, 0))  // finder, top right
        XCTAssertTrue(dark(0, 32))  // finder, bottom left
    }

    func testWireDotRounds() {
        let dot = PaintDot(p: SIMD3(0.123456, 1, -2), n: SIMD3(0, 1, 0), r: 0.0234567, color: .hot)
        XCTAssertEqual(dot.wire, WireDot(x: 0.123, y: 1, z: -2, nx: 0, ny: 1, nz: 0, r: 0.0235, c: "hot"))
    }
}
