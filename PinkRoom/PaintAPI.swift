import Foundation

/// A dot as the server takes it: room frame F, metres.
struct WireDot: Codable, Equatable {
    var x, y, z: Double
    var nx, ny, nz: Double
    var r: Double
    var c: String
}

/// A dot as the server returns it.
struct RemoteDot: Decodable {
    let id: Int?
    let dev: String?
    let who: String?
    let x, y, z: Double
    let nx, ny, nz: Double?
    let r: Double?
    let c: String?
}

struct PaintPage: Decodable {
    let dots: [RemoteDot]
    let next: Int?
}

struct ScanPlane: Encodable {
    let id: String
    let kind: String
    let poly: [[Double]]
    /// 0xRRGGBB from the camera, left out if the plane wasn't in view.
    let color: Int?
}

enum APIError: Error {
    case status(Int)
}

/// https://network.con.rs, no login, no keys.
struct PaintAPI {
    static let room = URL(string: "https://network.con.rs/v1/rooms/draki-pink-hackathon")!
    static let pageSize = 2000

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 8
        return URLSession(configuration: config)
    }()

    private struct PaintPost: Encodable {
        let who: String?
        let device: String
        let dots: [WireDot]
    }

    private struct ScanPost: Encodable {
        let device: String
        let points: [[Double]]?
        let planes: [ScanPlane]?
    }

    func postPaint(who: String?, device: String, dots: [WireDot]) async throws {
        try await post("paint", PaintPost(who: who, device: device, dots: dots))
    }

    func getPaint(since: Int) async throws -> PaintPage {
        var comps = URLComponents(url: Self.room.appendingPathComponent("paint"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "since", value: String(since))]
        let (data, response) = try await session.data(from: comps.url!)
        try check(response)
        return try JSONDecoder().decode(PaintPage.self, from: data)
    }

    private struct ScrubPost: Encodable {
        let device: String
        let scrubs: [WireScrub]
    }

    func postScrubs(device: String, scrubs: [WireScrub]) async throws {
        try await post("scrub", ScrubPost(device: device, scrubs: scrubs))
    }

    func getScrubs(since: Int) async throws -> ScrubPage {
        var comps = URLComponents(url: Self.room.appendingPathComponent("scrubs"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "since", value: String(since))]
        let (data, response) = try await session.data(from: comps.url!)
        try check(response)
        return try JSONDecoder().decode(ScrubPage.self, from: data)
    }

    func getFinds() async throws -> FindsPage {
        let (data, response) = try await session.data(from: Self.room.appendingPathComponent("finds"))
        try check(response)
        return try JSONDecoder().decode(FindsPage.self, from: data)
    }

    private struct ClaimPost: Encodable {
        let device: String
        let who: String?
        let x, y, z: Double
    }

    private struct ClaimTaken: Decodable {
        let foundBy: String?
    }

    /// Claim a find. `at` is the camera position in F: the server checks you're really there.
    func claimFind(ref: String, device: String, who: String?, at p: SIMD3<Float>) async -> ClaimResult {
        var request = URLRequest(url: Self.room.appendingPathComponent("finds").appendingPathComponent(ref).appendingPathComponent("claim"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(ClaimPost(device: device, who: who, x: rounded(p.x), y: rounded(p.y), z: rounded(p.z)))
        guard let (data, response) = try? await session.data(for: request) else { return .failed }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200..<300: return .found
        case 409: return .taken(by: (try? JSONDecoder().decode(ClaimTaken.self, from: data))?.foundBy)
        case 403: return .tooFar
        default: return .failed
        }
    }

    func postScan(device: String, points: [[Double]], planes: [ScanPlane]) async throws {
        try await post("scan", ScanPost(
            device: device,
            points: points.isEmpty ? nil : points,
            planes: planes.isEmpty ? nil : planes
        ))
    }

    private func post<T: Encodable>(_ path: String, _ body: T) async throws {
        var request = URLRequest(url: Self.room.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (_, response) = try await session.data(for: request)
        try check(response)
    }

    private func check(_ response: URLResponse) throws {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw APIError.status(code) }
    }
}

/// Round to keep payloads small: millimetres are plenty.
@inline(__always) func rounded(_ v: Float, _ places: Double = 1000) -> Double {
    (Double(v) * places).rounded() / places
}
