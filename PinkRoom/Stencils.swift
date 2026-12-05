import SwiftUI
import UIKit
import WebKit
import os

private let log = Logger(subsystem: "PinkRoom", category: "stencils")

/// A sponsor's logo as a grid of paint cells (Context.dev brand logos via the room's /stencils).
struct Stencil: Identifiable, Equatable {
    let id: String // the brand's domain
    let title: String
    let cols: Int
    let rows: Int
    /// Row-major, row 0 at the top. true = paint here.
    let cells: [Bool]
    /// White-on-clear picture of the cells, for template tinting in the picker.
    let mask: UIImage

    static func == (a: Stencil, b: Stencil) -> Bool { a.id == b.id }
}

@MainActor
final class StencilStore: ObservableObject {
    @Published private(set) var stencils: [Stencil] = []
    private var started = false

    private struct Entry: Decodable {
        let domain: String
        let title: String?
        let logo: String
    }

    private struct List: Decodable {
        let stencils: [Entry]
    }

    func load() async {
        guard !started else { return }
        started = true
        var entries: [Entry] = []
        for attempt in 0..<5 {
            if let (data, _) = try? await URLSession.shared.data(from: PaintAPI.room.appendingPathComponent("stencils")),
               let list = try? JSONDecoder().decode(List.self, from: data) {
                entries = list.stencils
                break
            }
            try? await Task.sleep(for: .seconds(2 + attempt * 2))
        }
        log.notice("stencil list: \(entries.count) entries")
        for entry in entries {
            guard let url = URL(string: entry.logo), let image = await LogoLoader.shared.image(at: url) else {
                log.notice("\(entry.domain): no image")
                continue
            }
            guard let stencil = StencilMask.make(id: entry.domain, title: entry.title ?? entry.domain, image: image) else {
                log.notice("\(entry.domain): no mask from \(Int(image.size.width))x\(Int(image.size.height)) cg=\(image.cgImage != nil)")
                continue
            }
            log.notice("\(entry.domain): \(stencil.cols)x\(stencil.rows), \(stencil.cells.filter { $0 }.count) cells")
            stencils.append(stencil)
        }
    }

}

/// Fetches logo images, PNG or SVG, one SVG at a time through a single hidden WKWebView. Cached by URL.
@MainActor
final class LogoLoader {
    static let shared = LogoLoader()
    private var cache: [URL: UIImage] = [:]
    private var svg: SVGRasterizer?
    private var rendering = false

    func image(at url: URL) async -> UIImage? {
        if let cached = cache[url] { return cached }
        guard let (data, response) = try? await URLSession.shared.data(from: url) else { return nil }
        let type = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? ""
        var image: UIImage?
        if type.contains("svg") || url.pathExtension.lowercased() == "svg" {
            // UIImage can't decode SVG: let WebKit draw it. The rasterizer handles one at a time.
            while rendering { try? await Task.sleep(for: .milliseconds(50)) }
            rendering = true
            defer { rendering = false }
            if svg == nil { svg = SVGRasterizer() }
            image = await svg?.render(data)
        } else {
            image = UIImage(data: data)
        }
        if let image { cache[url] = image }
        return image
    }
}

/// Draws SVGs in a hidden WKWebView and snapshots them.
@MainActor
final class SVGRasterizer: NSObject, WKNavigationDelegate {
    private let side: CGFloat = 512
    private let web: WKWebView
    private var loaded: CheckedContinuation<Void, Never>?

    override init() {
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 512, height: 512))
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.isUserInteractionEnabled = false
        super.init()
        web.navigationDelegate = self
    }

    func render(_ svg: Data) async -> UIImage? {
        attach()
        let html = """
        <html><head><meta name="viewport" content="width=512,initial-scale=1"></head>
        <body style="margin:0;background:transparent">
        <img id="i" style="display:block;width:512px;height:512px;object-fit:contain" src="data:image/svg+xml;base64,\(svg.base64EncodedString())">
        </body></html>
        """
        await withCheckedContinuation { continuation in
            loaded = continuation
            web.loadHTMLString(html, baseURL: nil)
        }
        _ = try? await web.callAsyncJavaScript(
            "await document.getElementById('i').decode(); return 1", contentWorld: .page)
        try? await Task.sleep(for: .milliseconds(80))
        let config = WKSnapshotConfiguration()
        config.rect = CGRect(x: 0, y: 0, width: side, height: side)
        config.afterScreenUpdates = true
        return try? await web.takeSnapshot(configuration: config)
    }

    /// WebKit only renders when the view is in a window. It sits underneath the full-screen camera view.
    private func attach() {
        guard web.superview == nil else { return }
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        (windows.first(where: \.isKeyWindow) ?? windows.first)?.insertSubview(web, at: 0)
    }

    private func finish() {
        loaded?.resume()
        loaded = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish() }
}

enum StencilMask {
    static let grid = 48

    /// Logo pixels to a grid of cells, cropped to the logo's ink.
    /// With alpha: ink is alpha > 0.5. Fully opaque logos: ink differs from the corner colour.
    static func make(id: String, title: String, image: UIImage) -> Stencil? {
        guard let cg = image.cgImage, cg.width > 0, cg.height > 0 else { return nil }
        let side = 256
        let scale = min(CGFloat(side) / CGFloat(cg.width), CGFloat(side) / CGFloat(cg.height))
        let drawW = Int(CGFloat(cg.width) * scale), drawH = Int(CGFloat(cg.height) * scale)
        let x0 = (side - drawW) / 2, y0 = (side - drawH) / 2
        var px = [UInt8](repeating: 0, count: side * side * 4)
        let drew = px.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            ctx.interpolationQuality = .high
            // Memory row 0 is the top of the picture; CG's y runs up.
            ctx.draw(cg, in: CGRect(x: x0, y: side - y0 - drawH, width: drawW, height: drawH))
            return true
        }
        guard drew, drawW > 0, drawH > 0 else { return nil }

        func at(_ x: Int, _ y: Int) -> Int { (y * side + x) * 4 }
        let inRect = { (x: Int, y: Int) in x >= x0 && x < x0 + drawW && y >= y0 && y < y0 + drawH }

        var clear = 0
        for y in y0..<(y0 + drawH) { for x in x0..<(x0 + drawW) where px[at(x, y) + 3] < 128 { clear += 1 } }
        let opaque = clear < drawW * drawH / 100
        var bg = (0, 0, 0)
        func setBackground(_ x: Int, _ y: Int) {
            let i = at(x, y)
            bg = (Int(px[i]), Int(px[i + 1]), Int(px[i + 2]))
        }
        setBackground(x0, y0)

        // App-icon logos: alpha is a solid rounded tile. Then paint only what stands out from the tile.
        var tile = false
        if !opaque {
            var minX = side, minY = side, maxX = -1, maxY = -1, solid = 0
            for y in 0..<side { for x in 0..<side where px[at(x, y) + 3] > 127 {
                solid += 1
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            } }
            if maxX > minX, maxY > minY, solid * 100 > (maxX - minX + 1) * (maxY - minY + 1) * 80 {
                tile = true
                // A little in from the top-left, inside the tile's rounded corner.
                let inset = max(4, (maxX - minX) / 12)
                setBackground(min(maxX, minX + inset), min(maxY, minY + inset))
            }
        }

        func ink(_ x: Int, _ y: Int) -> Bool {
            let i = at(x, y)
            if !opaque && !tile { return px[i + 3] > 127 }
            guard inRect(x, y), px[i + 3] > 127 else { return false }
            let d = max(abs(Int(px[i]) - bg.0), abs(Int(px[i + 1]) - bg.1), abs(Int(px[i + 2]) - bg.2))
            return d > (tile ? 90 : 48)
        }

        var minX = side, minY = side, maxX = -1, maxY = -1
        for y in 0..<side { for x in 0..<side where ink(x, y) {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
        guard maxX >= minX, maxY >= minY else { return nil }
        let bw = maxX - minX + 1, bh = maxY - minY + 1
        let cell = Double(max(bw, bh)) / Double(grid)
        let cols = max(1, min(grid, Int((Double(bw) / cell).rounded(.up))))
        let rows = max(1, min(grid, Int((Double(bh) / cell).rounded(.up))))

        var cells = [Bool](repeating: false, count: cols * rows)
        for r in 0..<rows {
            for c in 0..<cols {
                let sx = minX + Int(Double(c) * cell), ex = min(side, max(sx + 1, minX + Int(Double(c + 1) * cell)))
                let sy = minY + Int(Double(r) * cell), ey = min(side, max(sy + 1, minY + Int(Double(r + 1) * cell)))
                var hits = 0, total = 0
                for y in sy..<ey { for x in sx..<ex { total += 1; if ink(x, y) { hits += 1 } } }
                cells[r * cols + c] = total > 0 && Double(hits) / Double(total) >= 0.4
            }
        }
        guard cells.filter({ $0 }).count >= 8 else { return nil }

        let dotPx: CGFloat = 4
        let mask = UIGraphicsImageRenderer(size: CGSize(width: CGFloat(cols) * dotPx, height: CGFloat(rows) * dotPx)).image { ctx in
            UIColor.white.setFill()
            for r in 0..<rows { for c in 0..<cols where cells[r * cols + c] {
                ctx.fill(CGRect(x: CGFloat(c) * dotPx, y: CGFloat(r) * dotPx, width: dotPx, height: dotPx))
            } }
        }.withRenderingMode(.alwaysTemplate)

        return Stencil(id: id, title: title, cols: cols, rows: rows, cells: cells, mask: mask)
    }
}
