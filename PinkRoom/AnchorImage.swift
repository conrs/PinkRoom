import CoreGraphics
import Foundation

/// The room's anchor QR, drawn from the exact module data in docs/img/anchor-qr.svg
/// (identical to https://network.con.rs/network/qr/draki-pink-hackathon.svg).
/// ARKit compares this picture against the printed one, so it must match the print.
enum AnchorImage {
    /// Starting guess for the width of the QR's dark square, in metres.
    /// The QR is shown on a laptop or projector, so the real size isn't known up front:
    /// automaticImageScaleEstimationEnabled lets ARKit estimate it after a second or two.
    static let widthMeters: Double = 0.18

    /// QR modules per side. The SVG is 37 wide with a 2-module quiet zone.
    static let modules = 33
    static let quietZone = 2.0

    struct Run: Equatable {
        var x: Double
        var y: Double
        var width: Double
    }

    /// Dark runs, in SVG units (one unit is one module).
    static func runs(from d: String = pathData) -> [Run] {
        var runs: [Run] = []
        var x = 0.0, y = 0.0
        let scanner = Scanner(string: d)
        scanner.charactersToBeSkipped = .whitespaces
        while !scanner.isAtEnd {
            guard let command = scanner.scanCharacter() else { break }
            switch command {
            case "M":
                guard let nx = scanner.scanDouble(), let ny = scanner.scanDouble() else { return [] }
                x = nx; y = ny
            case "m":
                guard let dx = scanner.scanDouble(), let dy = scanner.scanDouble() else { return [] }
                x += dx; y += dy
            case "h":
                guard let w = scanner.scanDouble() else { return [] }
                runs.append(Run(x: x, y: y - 0.5, width: w))
                x += w
            default:
                return []
            }
        }
        return runs
    }

    /// The QR (dark modules only, no quiet zone), white background, top row first.
    static func cgImage(pixelsPerModule: Int = 16) -> CGImage? {
        let size = modules * pixelsPerModule
        guard let ctx = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        ctx.setFillColor(gray: 0, alpha: 1)
        // SVG y grows down; Core Graphics y grows up.
        ctx.translateBy(x: 0, y: CGFloat(size))
        ctx.scaleBy(x: CGFloat(pixelsPerModule), y: -CGFloat(pixelsPerModule))
        ctx.translateBy(x: -quietZone, y: -quietZone)
        for run in runs() {
            ctx.fill(CGRect(x: run.x, y: run.y, width: run.width, height: 1))
        }
        return ctx.makeImage()
    }

    static let pathData = "M2 2.5h7m2 0h2m3 0h1m1 0h1m2 0h5m2 0h7M2 3.5h1m5 0h1m3 0h1m1 0h1m2 0h2m1 0h1m2 0h1m4 0h1m5 0h1M2 4.5h1m1 0h3m1 0h1m1 0h1m1 0h1m3 0h3m2 0h1m1 0h3m2 0h1m1 0h3m1 0h1M2 5.5h1m1 0h3m1 0h1m1 0h1m1 0h2m6 0h1m2 0h1m1 0h2m1 0h1m1 0h3m1 0h1M2 6.5h1m1 0h3m1 0h1m1 0h2m4 0h3m3 0h3m3 0h1m1 0h3m1 0h1M2 7.5h1m5 0h1m1 0h3m6 0h3m3 0h2m1 0h1m5 0h1M2 8.5h7m1 0h1m1 0h1m1 0h1m1 0h1m1 0h1m1 0h1m1 0h1m1 0h1m1 0h1m1 0h7M10 9.5h4m4 0h1m2 0h3m1 0h1M2 10.5h1m1 0h5m2 0h3m1 0h2m2 0h4m1 0h3m1 0h5M5 11.5h2m5 0h1m2 0h1m3 0h4m2 0h1m2 0h2m1 0h2m1 0h1M4 12.5h1m1 0h6m1 0h1m1 0h5m4 0h1m5 0h1m1 0h1M3 13.5h2m2 0h1m1 0h5m1 0h1m1 0h1m1 0h4m2 0h1m1 0h1m2 0h5M2 14.5h1m2 0h2m1 0h1m1 0h3m1 0h1m1 0h1m1 0h1m2 0h4m1 0h2m1 0h3m2 0h1M6 15.5h1m3 0h1m2 0h1m3 0h1m1 0h2m5 0h3m2 0h1m1 0h2M3 16.5h3m2 0h1m7 0h4m2 0h1m3 0h3m1 0h4M2 17.5h2m1 0h1m1 0h1m2 0h2m1 0h1m2 0h2m5 0h3m1 0h6M5 18.5h5m3 0h3m1 0h1m1 0h1m5 0h1m1 0h1m1 0h2m3 0h1M4 19.5h4m7 0h1m2 0h1m1 0h2m1 0h1m1 0h1m2 0h2m1 0h2m1 0h1M3 20.5h7m1 0h8m1 0h1m2 0h1m2 0h2m1 0h2m1 0h2M3 21.5h2m2 0h1m4 0h2m7 0h4m4 0h4m1 0h1M3 22.5h1m1 0h2m1 0h1m3 0h2m1 0h2m3 0h2m1 0h1m2 0h2m1 0h3m1 0h2M2 23.5h2m1 0h1m1 0h1m1 0h1m2 0h1m1 0h2m1 0h2m3 0h1m1 0h2m2 0h1m5 0h1M2 24.5h1m1 0h1m1 0h1m1 0h1m4 0h1m1 0h1m5 0h1m2 0h1m2 0h2m1 0h1m1 0h2M2 25.5h1m1 0h3m5 0h1m1 0h1m3 0h1m1 0h4m1 0h1m2 0h2m1 0h4M2 26.5h1m4 0h2m1 0h1m1 0h2m1 0h2m2 0h1m1 0h1m2 0h7m3 0h1M10 27.5h1m1 0h2m1 0h2m1 0h2m1 0h2m2 0h2m3 0h1m1 0h1m1 0h1M2 28.5h7m7 0h4m2 0h1m1 0h3m1 0h1m1 0h1m1 0h2M2 29.5h1m5 0h1m1 0h1m1 0h1m2 0h1m1 0h1m1 0h4m2 0h2m3 0h4M2 30.5h1m1 0h3m1 0h1m1 0h3m1 0h1m1 0h3m2 0h4m1 0h6m2 0h1M2 31.5h1m1 0h3m1 0h1m1 0h1m1 0h1m1 0h1m1 0h2m2 0h1m2 0h1m1 0h3m2 0h1m1 0h1m1 0h1M2 32.5h1m1 0h3m1 0h1m1 0h1m2 0h1m1 0h6m1 0h1m2 0h2m1 0h2m1 0h2M2 33.5h1m5 0h1m2 0h2m4 0h1m2 0h1m2 0h2m3 0h1m1 0h3M2 34.5h7m1 0h1m4 0h3m1 0h1m4 0h3m2 0h1m3 0h1"
}
