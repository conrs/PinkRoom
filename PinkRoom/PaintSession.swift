import ARKit
import SceneKit
import SwiftUI
import UIKit

/// Runs the AR session, the spray can, and the sync with the big screen.
/// Everything here runs on the main thread (ARSession's delegate queue defaults to main).
final class PaintSession: NSObject, ObservableObject, ARSessionDelegate {
    enum Tool { case spray, scrub }

    @Published private(set) var locked = false
    @Published private(set) var solo = false
    @Published private(set) var dotCount = 0
    @Published private(set) var offline = false
    @Published private(set) var toast: String?
    @Published private(set) var trackingHint: String?
    @Published var color: Pink = .draki
    /// Spray adds paint; Scrub rubs it away.
    @Published var tool: Tool = .spray {
        didSet { if tool != oldValue { updateSpray() } }
    }
    /// "Get closer" and friends, while scrubbing.
    @Published private(set) var scrubHint: String?
    /// Pink Finds: how many of the hidden gems are found, of how many.
    @Published private(set) var findsFound = 0
    @Published private(set) var findsTotal = 0
    /// A logo is picked: the spray button stamps it once per press instead of spraying.
    @Published var stencil: Stencil?
    @Published var name: String {
        didSet { UserDefaults.standard.set(name, forKey: "who") }
    }

    /// The spray button is held.
    var buttonDown = false {
        didSet {
            if buttonDown, !oldValue, tool == .spray, stencil != nil { stampStencil() }
            updateSpray()
        }
    }
    /// A finger is painting directly on the camera view. A touch that lands on a find claims it instead.
    var touchPoint: CGPoint? {
        didSet {
            if let point = touchPoint, oldValue == nil {
                claimRef = findRef(at: point)
            } else if touchPoint == nil, let ref = claimRef {
                claimRef = nil
                claim(ref)
            }
            updateSpray()
        }
    }
    private var claimRef: String?

    let device: String
    private let api = PaintAPI()
    private let renderer = DotRenderer()
    private let finds = FindsLayer()
    private var pollingFinds = false
    private var claiming = false
    private var findsPausedUntil = Date.distantPast
    private weak var view: ARSCNView?
    private var room: RoomFrame?

    private var pending: [WireDot] = []
    private var sending = false
    private var polling = false
    private var scanning = false
    private var caughtUp = false
    private var cursor = 0
    private var sendBackoffUntil = Date.distantPast
    private var scanPausedUntil = Date.distantPast
    private var dirtyPlanes: [UUID: ARPlaneAnchor] = [:]
    private var dirtyMeshes: [UUID: ARMeshAnchor] = [:]

    private var pendingScrubs: [WireScrub] = []
    private var sendingScrubs = false
    private var pollingScrubs = false
    private var scrubCursor = 0
    private var scrubBackoffUntil = Date.distantPast
    private var scrubPollPausedUntil = Date.distantPast
    private var scrubTimer: Timer?
    private var lastScrubCamera: SIMD3<Float>?

    private var timers: [Timer] = []
    private var sprayTimer: Timer?
    private var toastTask: Task<Void, Never>?
    private let haptic = UIImpactFeedbackGenerator(style: .soft)
    private let scrubHaptic = UIImpactFeedbackGenerator(style: .light)

    override init() {
        let defaults = UserDefaults.standard
        if let saved = defaults.string(forKey: "device") {
            device = saved
        } else {
            device = UUID().uuidString.lowercased()
            defaults.set(device, forKey: "device")
        }
        name = defaults.string(forKey: "who") ?? ""
        super.init()
    }

    /// Let go of everything: the spray can, the sponge, a finger on the screen.
    /// Called when the app stops being active, since cancelled touches never report their end.
    func stopInput() {
        claimRef = nil
        if touchPoint != nil { touchPoint = nil }
        if buttonDown { buttonDown = false }
        sprayTimer?.invalidate()
        sprayTimer = nil
        scrubTimer?.invalidate()
        scrubTimer = nil
        if scrubHint != nil { scrubHint = nil }
    }

    @objc private func appWillResignActive() { stopInput() }

    // MARK: Setup

    func attach(_ view: ARSCNView) {
        self.view = view
        view.automaticallyUpdatesLighting = false
        view.rendersContinuously = true
        renderer.roomNode.isHidden = true
        view.scene.rootNode.addChildNode(renderer.roomNode)
        renderer.roomNode.addChildNode(finds.node)
        view.session.delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(appWillResignActive),
                                               name: UIApplication.willResignActiveNotification, object: nil)
        run()
        startTimers()
    }

    private func run() {
        guard let view, ARWorldTrackingConfiguration.isSupported else { return }
        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal, .vertical]
        if let image = AnchorImage.cgImage() {
            let reference = ARReferenceImage(image, orientation: .up, physicalWidth: CGFloat(AnchorImage.widthMeters))
            reference.name = "anchor"
            config.detectionImages = [reference]
            config.maximumNumberOfTrackedImages = 1
            // The QR shows on a laptop or the projector, so its real size is unknown:
            // ARKit starts from widthMeters and refines the scale (and the anchor's position) as it looks.
            config.automaticImageScaleEstimationEnabled = true
        }
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            config.sceneReconstruction = .mesh
        }
        view.session.run(config)
    }

    private func startTimers() {
        guard timers.isEmpty else { return }
        timers = [
            every(0.5) { [weak self] in self?.sendTick() },
            every(1.0) { [weak self] in self?.pollTick() },
            every(1.0) { [weak self] in self?.scanTick() },
            every(0.3) { [weak self] in self?.scrubSendTick() },
            every(1.0) { [weak self] in self?.scrubPollTick() },
            every(3.0) { [weak self] in self?.findsTick() },
            every(0.1) { [weak self] in self?.findsFadeTick() },
        ]
        pollTick()
        scrubPollTick()
        findsTick()
    }

    /// Timers in .common mode keep firing while a finger is down.
    private func every(_ interval: TimeInterval, _ block: @escaping () -> Void) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: true) { _ in block() }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    /// No QR in sight: paint in this phone's own space. Still POSTs, so the big screen fills.
    func paintSolo() {
        guard room == nil else { return }
        solo = true
        apply(.identity, announce: "Painting solo. Find the QR to join everyone.")
    }

    // MARK: Anchor

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) { handle(anchors, added: true) }
    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) { handle(anchors, added: false) }

    private func handle(_ anchors: [ARAnchor], added: Bool) {
        for anchor in anchors {
            switch anchor {
            case let image as ARImageAnchor:
                if added || image.isTracked { anchorSeen(image.transform) }
            case let plane as ARPlaneAnchor:
                dirtyPlanes[plane.identifier] = plane
            case let mesh as ARMeshAnchor:
                dirtyMeshes[mesh.identifier] = mesh
            default:
                break
            }
        }
    }

    private func anchorSeen(_ transform: simd_float4x4) {
        let frame = RoomFrame(anchorTransform: transform)
        if solo {
            solo = false
            apply(frame, announce: "Found the QR. You're in the shared room.")
        } else if let room {
            if !room.isClose(to: frame) { apply(frame, announce: nil) }
        } else {
            apply(frame, announce: "Locked on. Spray away.")
        }
    }

    private func apply(_ frame: RoomFrame, announce: String?) {
        room = frame
        renderer.roomNode.simdTransform = frame.matrix
        renderer.roomNode.isHidden = false
        if let announce {
            locked = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            show(announce)
            updateSpray()
        }
    }

    func session(_ session: ARSession, cameraDidChangeTrackingState camera: ARCamera) {
        switch camera.trackingState {
        case .normal: trackingHint = nil
        case .notAvailable: trackingHint = "Camera starting"
        case .limited(.excessiveMotion): trackingHint = "Slow down a little"
        case .limited(.insufficientFeatures): trackingHint = "Point at something with more detail"
        case .limited(.relocalizing): trackingHint = "Finding your place again"
        case .limited: trackingHint = "Move your phone around slowly"
        }
    }

    func sessionWasInterrupted(_ session: ARSession) { stopInput() }

    func sessionInterruptionEnded(_ session: ARSession) {
        show("Back. Point at the QR if your paint drifted.")
    }

    // MARK: Spray

    private func updateSpray() {
        let scrubbing = room != nil && tool == .scrub && buttonDown
        if scrubbing, scrubTimer == nil {
            scrubHaptic.prepare()
            lastScrubCamera = nil
            scrubTimer = every(0.1) { [weak self] in self?.scrubTick() }
            scrubTick()
        } else if !scrubbing {
            scrubTimer?.invalidate()
            scrubTimer = nil
            if scrubHint != nil { scrubHint = nil }
        }

        let on = room != nil && tool == .spray && ((buttonDown && stencil == nil) || (touchPoint != nil && claimRef == nil))
        if on, sprayTimer == nil {
            haptic.prepare()
            sprayTimer = every(1.0 / 20) { [weak self] in self?.sprayTick() }
            sprayTick()
        } else if !on {
            sprayTimer?.invalidate()
            sprayTimer = nil
        }
    }

    private func sprayTick() {
        guard let view, let room, let camera = view.session.currentFrame?.camera else { return }
        if case .notAvailable = camera.trackingState { return }
        let base = touchPoint ?? CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        let cameraPosition = SIMD3(camera.transform.columns.3.x, camera.transform.columns.3.y, camera.transform.columns.3.z)
        var hits = 0
        for _ in 0..<3 {
            let angle = CGFloat.random(in: 0..<(2 * .pi))
            let spread = 20 * sqrt(CGFloat.random(in: 0...1))
            let point = CGPoint(x: base.x + cos(angle) * spread, y: base.y + sin(angle) * spread)
            guard let result = raycast(view, point) else { continue }
            let t = result.worldTransform
            let p = SIMD3(t.columns.3.x, t.columns.3.y, t.columns.3.z)
            guard simd_distance(p, cameraPosition) < 8 else { continue }
            var n = simd_normalize(SIMD3(t.columns.1.x, t.columns.1.y, t.columns.1.z))
            if simd_dot(n, cameraPosition - p) < 0 { n = -n }
            let dot = PaintDot(
                p: room.toRoom(point: p),
                n: simd_normalize(room.toRoom(direction: n)),
                r: Float.random(in: 0.015...0.03),
                color: color
            )
            renderer.addLocal(dot)
            pending.append(dot.wire)
            hits += 1
        }
        if hits > 0 {
            renderer.flush()
            dotCount += hits
            haptic.impactOccurred(intensity: 0.4)
        }
    }

    /// Sprays the picked logo, about 40 cm across, on the surface at the screen centre.
    private func stampStencil() {
        guard let view, let room, let stencil, let camera = view.session.currentFrame?.camera else { return }
        let centre = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        guard let hit = raycast(view, centre) else {
            show("Point at a wall or table first")
            return
        }
        let t = hit.worldTransform
        let p = SIMD3(t.columns.3.x, t.columns.3.y, t.columns.3.z)
        let cameraPosition = SIMD3(camera.transform.columns.3.x, camera.transform.columns.3.y, camera.transform.columns.3.z)
        var n = simd_normalize(SIMD3(t.columns.1.x, t.columns.1.y, t.columns.1.z))
        if simd_dot(n, cameraPosition - p) < 0 { n = -n }

        // The logo's top: world up on a wall; away from the phone on a floor or table.
        var up: SIMD3<Float>
        if abs(n.y) < 0.7 {
            let worldUp = SIMD3<Float>(0, 1, 0)
            up = worldUp - n * simd_dot(worldUp, n)
        } else {
            let away = p - cameraPosition
            up = away - n * simd_dot(away, n)
            if simd_length(up) < 1e-3 {
                let forward = -SIMD3(camera.transform.columns.2.x, camera.transform.columns.2.y, camera.transform.columns.2.z)
                up = forward - n * simd_dot(forward, n)
            }
        }
        guard simd_length(up) > 1e-4 else { return }
        up = simd_normalize(up)
        let right = simd_normalize(simd_cross(up, n))

        let cell = 0.40 / Float(max(stencil.cols, stencil.rows))
        let nRoom = simd_normalize(room.toRoom(direction: n))
        let halfW = Float(stencil.cols - 1) / 2, halfH = Float(stencil.rows - 1) / 2
        var count = 0
        for r in 0..<stencil.rows {
            for c in 0..<stencil.cols where stencil.cells[r * stencil.cols + c] {
                let world = p + right * ((Float(c) - halfW) * cell) + up * ((halfH - Float(r)) * cell)
                let dot = PaintDot(p: room.toRoom(point: world), n: nRoom, r: 0.006, color: color)
                renderer.addLocal(dot)
                pending.append(dot.wire)
                count += 1
            }
        }
        renderer.flush()
        dotCount += count
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    // MARK: Scrub

    /// Every 100 ms while Scrub is held: the hit must be close, and the phone must be moving.
    private func scrubTick() {
        guard let view, let room, let camera = view.session.currentFrame?.camera else { return }
        if case .notAvailable = camera.trackingState { return }
        let cameraPosition = SIMD3(camera.transform.columns.3.x, camera.transform.columns.3.y, camera.transform.columns.3.z)
        let moved = lastScrubCamera.map { simd_distance($0, cameraPosition) } ?? 0
        lastScrubCamera = cameraPosition

        let centre = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        guard let hit = raycast(view, centre) else {
            setScrubHint("Point at the paint")
            return
        }
        let t = hit.worldTransform
        let p = SIMD3(t.columns.3.x, t.columns.3.y, t.columns.3.z)
        guard simd_distance(p, cameraPosition) <= ScrubRule.maxReach else {
            setScrubHint("Get closer")
            return
        }
        setScrubHint(nil)
        guard moved >= ScrubRule.minMove else { return }

        let f = room.toRoom(point: p)
        pendingScrubs.append(WireScrub(x: rounded(f.x), y: rounded(f.y), z: rounded(f.z),
                                       r: ScrubRule.radius, amount: ScrubRule.amount))
        scrubHaptic.impactOccurred(intensity: 0.5)
    }

    private func setScrubHint(_ hint: String?) {
        if scrubHint != hint { scrubHint = hint }
    }

    private func scrubSendTick() {
        guard !sendingScrubs, !pendingScrubs.isEmpty, Date() >= scrubBackoffUntil else { return }
        let batch = Array(pendingScrubs.prefix(60))
        pendingScrubs.removeFirst(batch.count)
        sendingScrubs = true
        Task { @MainActor in
            defer { self.sendingScrubs = false }
            do {
                try await self.api.postScrubs(device: self.device, scrubs: batch)
                self.offline = false
            } catch APIError.status(400) {
                // Bad scrubs: drop them rather than retry forever.
            } catch {
                self.pendingScrubs.insert(contentsOf: batch, at: 0)
                self.scrubBackoffUntil = Date().addingTimeInterval(2)
                if case APIError.status(429) = error {} else { self.offline = true }
            }
        }
    }

    /// Everyone's scrubs, our own included: they wear dots only once the server has them, like the big screen.
    private func scrubPollTick() {
        guard !pollingScrubs, Date() >= scrubPollPausedUntil else { return }
        pollingScrubs = true
        Task { @MainActor in
            defer { self.pollingScrubs = false }
            do {
                var applied = false
                var more = true
                while more {
                    let page = try await self.api.getScrubs(since: self.scrubCursor)
                    for scrub in page.scrubs {
                        self.renderer.apply(scrub)
                        applied = true
                    }
                    if let next = page.next { self.scrubCursor = next }
                    more = page.scrubs.count >= 5000 && page.next != nil
                }
                if applied { self.renderer.flush() }
            } catch APIError.status(404) {
                self.scrubPollPausedUntil = Date().addingTimeInterval(30) // not deployed yet
            } catch {
                // Paint polling already reports offline.
            }
        }
    }

    // MARK: Pink Finds

    private func findsTick() {
        guard !pollingFinds, Date() >= findsPausedUntil else { return }
        pollingFinds = true
        Task { @MainActor in
            defer { self.pollingFinds = false }
            do {
                let page = try await self.api.getFinds()
                self.finds.update(page.finds)
                let total = page.total ?? page.finds.count
                let found = page.found ?? page.finds.filter(\.isFound).count
                if total != self.findsTotal { self.findsTotal = total }
                if found != self.findsFound { self.findsFound = found }
            } catch APIError.status(404) {
                self.findsPausedUntil = Date().addingTimeInterval(30) // not deployed yet
            } catch {
                // Paint polling already reports offline.
            }
        }
    }

    /// Finds live in F, so they only make sense once locked onto the QR (not solo).
    private func findsFadeTick() {
        guard let room, !solo, let camera = view?.session.currentFrame?.camera else {
            finds.node.isHidden = true
            return
        }
        finds.node.isHidden = false
        let c = camera.transform.columns.3
        finds.fade(camera: room.toRoom(point: SIMD3(c.x, c.y, c.z)))
    }

    /// The find whose spot a tap's raycast lands within 15 cm of.
    private func findRef(at point: CGPoint) -> String? {
        guard let view, let room, !solo, let hit = raycast(view, point) else { return nil }
        let t = hit.worldTransform
        return finds.find(near: room.toRoom(point: SIMD3(t.columns.3.x, t.columns.3.y, t.columns.3.z)), within: FindRule.tapReach)
    }

    private func claim(_ ref: String) {
        guard !claiming, let room, let camera = view?.session.currentFrame?.camera else { return }
        let c = camera.transform.columns.3
        let at = room.toRoom(point: SIMD3(c.x, c.y, c.z))
        let who = name.trimmingCharacters(in: .whitespacesAndNewlines)
        claiming = true
        Task { @MainActor in
            defer { self.claiming = false }
            switch await self.api.claimFind(ref: ref, device: self.device, who: who.isEmpty ? nil : String(who.prefix(40)), at: at) {
            case .found:
                self.finds.sparkle(ref)
                self.finds.markFound(ref)
                UIImpactFeedbackGenerator(style: .heavy).impactOccurred(intensity: 1)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                self.show("You found it!")
                self.findsFound = min(self.findsTotal, self.findsFound + 1)
                self.findsTick()
            case .taken(let by):
                self.finds.markFound(ref)
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                self.show("Already found by \(by ?? "someone")")
                self.findsTick()
            case .tooFar:
                self.show("Get closer")
            case .failed:
                self.show("Couldn't reach the server. Try again.")
            }
        }
    }

    private func raycast(_ view: ARSCNView, _ point: CGPoint) -> ARRaycastResult? {
        for target in [ARRaycastQuery.Target.existingPlaneGeometry, .estimatedPlane] {
            if let query = view.raycastQuery(from: point, allowing: target, alignment: .any),
               let hit = view.session.raycast(query).first {
                return hit
            }
        }
        return nil
    }

    // MARK: Sync

    private func sendTick() {
        // Wait for the first catch-up, so our own old dots aren't skipped as echoes.
        guard caughtUp, !sending, !pending.isEmpty, Date() >= sendBackoffUntil else { return }
        let batch = Array(pending.prefix(300))
        pending.removeFirst(batch.count)
        sending = true
        let who = name.trimmingCharacters(in: .whitespacesAndNewlines)
        Task { @MainActor in
            defer { self.sending = false }
            do {
                try await self.api.postPaint(who: who.isEmpty ? nil : String(who.prefix(40)), device: self.device, dots: batch)
                self.offline = false
            } catch APIError.status(400) {
                // Bad dots: drop them rather than retry forever.
            } catch {
                self.pending.insert(contentsOf: batch, at: 0)
                self.sendBackoffUntil = Date().addingTimeInterval(2)
                if case APIError.status(429) = error {} else { self.offline = true }
            }
        }
    }

    private func pollTick() {
        guard !polling else { return }
        polling = true
        Task { @MainActor in
            defer { self.polling = false }
            do {
                var added = 0
                var more = true
                while more {
                    let page = try await self.api.getPaint(since: self.cursor)
                    for remote in page.dots {
                        if self.caughtUp, remote.dev == self.device {
                            // Our own dot: already drawn. Give it its id so scrubs judge it right.
                            _ = self.renderer.confirmEcho(remote)
                            continue
                        }
                        self.renderer.add(PaintDot(remote: remote), id: remote.id)
                        added += 1
                    }
                    if let next = page.next { self.cursor = next }
                    more = page.dots.count >= PaintAPI.pageSize && page.next != nil
                }
                if added > 0 {
                    self.renderer.flush()
                    self.dotCount += added
                }
                self.caughtUp = true
                self.offline = false
            } catch {
                self.offline = true
            }
        }
    }

    /// Tell the big screen what the room looks like: feature points, mesh vertices and plane outlines, in F.
    private func scanTick() {
        guard let room, !solo, !scanning, Date() >= scanPausedUntil,
              let frame = view?.session.currentFrame else { return }

        var points: [SIMD3<Float>] = sample(frame.rawFeaturePoints?.points ?? [], max: 300)
        if !dirtyMeshes.isEmpty {
            let meshes = Array(dirtyMeshes.values.prefix(10))
            for mesh in meshes { dirtyMeshes[mesh.identifier] = nil }
            let each = max(1, 200 / meshes.count)
            for mesh in meshes { points += vertices(of: mesh, max: each) }
        }
        let planes = Array(dirtyPlanes.values.prefix(20))
        for plane in planes { dirtyPlanes[plane.identifier] = nil }

        // Real colours from the camera image. Points out of view go without a colour, so the shape still grows.
        let (wirePoints, wirePlanes) = CameraColors.with(frame) { colors -> ([[Double]], [ScanPlane]) in
            let wirePoints = points.prefix(500).map { p -> [Double] in
                let r = room.toRoom(point: p)
                var wire = [rounded(r.x), rounded(r.y), rounded(r.z)]
                if let rgb = colors?.rgb(at: p) { wire.append(Double(rgb)) }
                return wire
            }
            let wirePlanes: [ScanPlane] = planes.compactMap { plane in
                let outline = sample(plane.geometry.boundaryVertices, max: 64)
                guard outline.count >= 3 else { return nil }
                let world = { (v: SIMD3<Float>) -> SIMD3<Float> in
                    let w = plane.transform * SIMD4(v, 1)
                    return SIMD3(w.x, w.y, w.z)
                }
                let samples = sample(plane.geometry.vertices, max: 15).map(world) + [world(plane.center)]
                return ScanPlane(
                    id: plane.identifier.uuidString,
                    kind: plane.alignment == .horizontal ? "horizontal" : "vertical",
                    poly: outline.map { v in
                        let r = room.toRoom(point: world(v))
                        return [rounded(r.x), rounded(r.y), rounded(r.z)]
                    },
                    color: colors?.average(samples)
                )
            }
            return (wirePoints, wirePlanes)
        }

        guard !wirePoints.isEmpty || !wirePlanes.isEmpty else { return }
        scanning = true
        Task { @MainActor in
            defer { self.scanning = false }
            do {
                try await self.api.postScan(device: self.device, points: wirePoints, planes: wirePlanes)
            } catch {
                // Planes go back in the queue unless a newer outline already replaced them.
                for plane in planes where self.dirtyPlanes[plane.identifier] == nil {
                    self.dirtyPlanes[plane.identifier] = plane
                }
                if case APIError.status(404) = error {
                    self.scanPausedUntil = Date().addingTimeInterval(30) // not deployed yet
                } else {
                    self.scanPausedUntil = Date().addingTimeInterval(2)
                }
            }
        }
    }

    private func vertices(of mesh: ARMeshAnchor, max: Int) -> [SIMD3<Float>] {
        let source = mesh.geometry.vertices
        guard source.count > 0, source.format == .float3 else { return [] }
        let step = Swift.max(1, source.count / max)
        let raw = source.buffer.contents()
        var out: [SIMD3<Float>] = []
        for i in stride(from: 0, to: source.count, by: step) {
            let v = raw.advanced(by: source.offset + source.stride * i).assumingMemoryBound(to: Float.self)
            let world = mesh.transform * SIMD4(v[0], v[1], v[2], 1)
            out.append(SIMD3(world.x, world.y, world.z))
            if out.count >= max { break }
        }
        return out
    }

    private func sample<T>(_ items: [T], max: Int) -> [T] {
        guard items.count > max else { return items }
        let step = Double(items.count) / Double(max)
        return (0..<max).map { items[Int(Double($0) * step)] }
    }

    // MARK: Toast

    private func show(_ message: String) {
        toastTask?.cancel()
        withAnimation(.spring(duration: 0.35)) { toast = message }
        toastTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) { self.toast = nil }
        }
    }
}
