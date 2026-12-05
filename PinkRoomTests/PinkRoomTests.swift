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

    // MARK: Scrub wear (the same rule as the big screen)

    private func scrub(at p: SIMD3<Float>, upto: Int, r: Double = 0.12, amount: Double = 0.12) -> Scrub {
        Scrub(id: 1, x: Double(p.x), y: Double(p.y), z: Double(p.z), r: r, amount: amount, upto: upto)
    }

    func testScrubWearFallsOffLinearly() {
        let s = scrub(at: .zero, upto: 10)
        XCTAssertEqual(ScrubRule.wear(dot: .zero, id: 5, scrub: s), 0.12, accuracy: 1e-6)
        XCTAssertEqual(ScrubRule.wear(dot: SIMD3(0.06, 0, 0), id: 5, scrub: s), 0.06, accuracy: 1e-6)
        XCTAssertEqual(ScrubRule.wear(dot: SIMD3(0.12, 0, 0), id: 5, scrub: s), 0, accuracy: 1e-6)
        XCTAssertEqual(ScrubRule.wear(dot: SIMD3(0.5, 0, 0), id: 5, scrub: s), 0)
    }

    func testScrubSparesNewerPaint() {
        let s = scrub(at: .zero, upto: 10)
        XCTAssertEqual(ScrubRule.wear(dot: .zero, id: 10, scrub: s), 0.12, accuracy: 1e-6)
        XCTAssertEqual(ScrubRule.wear(dot: .zero, id: 11, scrub: s), 0)
        // Our own dot, not echoed yet: older than any scrub we hear about.
        XCTAssertEqual(ScrubRule.wear(dot: .zero, id: nil, scrub: s), 0.12, accuracy: 1e-6)
    }

    func testNineScrubsRemoveADot() {
        let s = scrub(at: .zero, upto: 10)
        let wear = (0..<9).reduce(Float(0)) { acc, _ in acc + ScrubRule.wear(dot: .zero, id: 1, scrub: s) }
        XCTAssertGreaterThanOrEqual(wear, 1)
    }

    func testScrubCellsCoverTheRadius() {
        let p = SIMD3<Float>(0.24, 0, 0)
        let cells = Set(ScrubRule.cells(around: p, reach: 0.12))
        XCTAssertTrue(cells.contains(ScrubRule.cellOf(SIMD3(0.35, 0, 0))))
        XCTAssertTrue(cells.contains(ScrubRule.cellOf(SIMD3(0.13, 0, 0))))
    }

    // MARK: Pink Finds

    func testFindFadesInFromOneAndAHalfMetres() {
        XCTAssertEqual(FindRule.opacity(distance: 2.0), 0)
        XCTAssertEqual(FindRule.opacity(distance: 1.5), 0)
        XCTAssertEqual(FindRule.opacity(distance: 1.25), 0.5, accuracy: 1e-6)
        XCTAssertEqual(FindRule.opacity(distance: 1.0), 1)
        XCTAssertEqual(FindRule.opacity(distance: 0.3), 1)
    }

    func testFindsDecode() throws {
        let json = """
        {"finds":[
          {"ref":"g1","x":1,"y":0.8,"z":-2,"nx":0,"ny":1,"nz":0,"kind":"gem","foundBy":null,"foundAt":null},
          {"ref":7,"x":0,"y":1,"z":0,"kind":"logo","domain":"draki.ai","logo":"https://x/l.svg","foundBy":"Ana","foundAt":"2026-12-04T20:00:00Z"}
        ],"total":8,"found":1}
        """
        let page = try JSONDecoder().decode(FindsPage.self, from: Data(json.utf8))
        XCTAssertEqual(page.total, 8)
        XCTAssertEqual(page.finds.map(\.ref), ["g1", "7"])
        XCTAssertFalse(page.finds[0].isFound)
        XCTAssertTrue(page.finds[1].isFound)
        XCTAssertEqual(page.finds[1].foundBy, "Ana")
        // No normal sent: falls back to up.
        assertClose(page.finds[1].n, SIMD3(0, 1, 0))
    }

    // MARK: Room colours

    func testBT601FullRange() {
        let grey = CameraColors.rgb(y: 128, cb: 128, cr: 128)
        XCTAssertEqual(CameraColors.pack(grey.0, grey.1, grey.2), 0x808080)
        let white = CameraColors.rgb(y: 255, cb: 128, cr: 128)
        XCTAssertEqual(CameraColors.pack(white.0, white.1, white.2), 0xFFFFFF)
        // Strong red: Cr high. Clamps instead of overflowing.
        let red = CameraColors.rgb(y: 100, cb: 85, cr: 255)
        XCTAssertEqual(CameraColors.pack(red.0, red.1, red.2) >> 16, 0xFF)
        XCTAssertEqual(CameraColors.pack(-20, 300, 0), 0x00FF00)
    }
}
