import SwiftUI
import UIKit
#if targetEnvironment(macCatalyst)
import AppKit
private let woodlandFolder = "Perch4K"
#else
private let woodlandFolder = "PerchMobile"

private struct MacInteractiveButtonStyle: ButtonStyle {
    var hoverScale: CGFloat = 1
    var pressedScale: CGFloat = 0.97
    var lift: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) var reduce
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduce ? pressedScale : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(reduce ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct MacRecentEntrance: ViewModifier {
    let delay: Double
    @Environment(\.accessibilityReduceMotion) var reduce
    @State private var visible = false
    func body(content: Content) -> some View {
        content.opacity(visible || reduce ? 1 : 0)
            .offset(y: visible || reduce ? 0 : 9)
            .onAppear { withAnimation(reduce ? nil : .easeOut(duration: 0.29).delay(delay * 0.55)) { visible = true } }
    }
}
#endif
import Combine
import AVFoundation
import Accelerate
import CryptoKit

// Full-frame, silent 4K scenes are bundled only for Catalyst.
private struct HabitatEntry: Codable {
    let version: String
    let name: String
    let credit: String
    let species: [String]
    let hashes: [String:String]

    static func automatic(_ region: String, _ continent: String) -> String {
        if ["GT","PA","BZ","CR","HN","NI","SV"].contains(region) { return "central-america" }
        if ["US-AK","US-AZ","US-CA","US-CO","US-HI","US-ID","US-MT","US-NM","US-NV","US-OR","US-UT","US-WA","US-WY"].contains(region) { return "north-america-west" }
        if region == "KE" { return "east-africa" }
        if region == "NZ" { return "new-zealand" }
        if ["IN","LK","NP","BT","PK","BD"].contains(region) { return "south-asia" }
        return ["North America":"north-america-east", "South America":"south-america", "Europe":"europe", "Oceania":"australia", "Asia":"east-asia", "Africa":"southern-africa"][continent] ?? ""
    }
}

private actor HabitatStore {
    static let shared = HabitatStore()
    struct Index: Codable { let schema: Int; let habitats: [String:HabitatEntry] }
    private let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("BirdBrainHabitats")
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.allowsCellularAccess = false
        config.allowsExpensiveNetworkAccess = false
        config.allowsConstrainedNetworkAccess = false
        config.timeoutIntervalForRequest = 18
        config.timeoutIntervalForResource = 90
        return URLSession(configuration: config)
    }()

    private func get(_ file: String) async throws -> Data {
        try Task.checkCancellation()
        let client = try await CWorldAPIClient(baseURLString: "https://c-world.onrender.com", session: session)
        let url = try await client.signedURL(key: "perch/v1/habitats/" + file)
        guard url.scheme == "https" else { throw URLError(.badURL) }
        let (bytes,response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        try Task.checkCancellation()
        return bytes
    }

    func index() async -> [String:HabitatEntry] {
        let file = root.appendingPathComponent("index.json")
        func decode(_ data: Data) -> [String:HabitatEntry]? {
            guard let result = try? JSONDecoder().decode(Index.self, from: data), result.schema == 1 else { return nil }
            return result.habitats.filter { id, entry in
                id.range(of: "^[a-z-]+$", options: .regularExpression) != nil &&
                entry.version.range(of: "^[0-9a-f]{24}$", options: .regularExpression) != nil &&
                (1...24).contains(entry.species.count)
            }
        }
        if let bytes = try? await get("index.json"), let result = decode(bytes) {
            try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try? bytes.write(to: file, options: .atomic)
            return result
        }
        return (try? Data(contentsOf: file)).flatMap(decode) ?? [:]
    }

    func asset(_ id: String, _ entry: HabitatEntry, _ name: String) async throws -> URL {
        let directory = root.appendingPathComponent(id + "-" + entry.version)
        let file = directory.appendingPathComponent(name)
        let fm = FileManager.default
        guard let expected = entry.hashes[name] else { throw URLError(.badServerResponse) }
        if let data = try? Data(contentsOf: file, options: .mappedIfSafe), SHA256.hash(data: data).hexString == expected {
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: directory.path)
            return file
        }
        let bytes = try await get(id + "/" + entry.version + "/" + name)
        guard SHA256.hash(data: bytes).hexString == expected else { throw URLError(.cannotDecodeContentData) }
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        try bytes.write(to: file, options: .atomic)
        let folders = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey,.isDirectoryKey])
        let older = folders.filter { $0.lastPathComponent != directory.lastPathComponent && $0.hasDirectoryPath }
            .sorted { modified($0) > modified($1) }
        for old in older.dropFirst(2) { try? fm.removeItem(at: old) }
        return file
    }

    private func modified(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }
}

private struct HabitatFiles {
    let clearing: URL
    let visits: [URL]
}

private struct WoodlandVisitor: UIViewRepresentable {
    let files: HabitatFiles?
    func makeUIView(context: Context) -> VisitView {
        let view = VisitView()
        view.start(files)
        return view
    }

    func updateUIView(_ view: VisitView, context: Context) {
        if let files = files { view.available = files.visits }
    }
    static func dismantleUIView(_ view: VisitView, coordinator: ()) { view.stop() }

    final class VisitView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        private let player = AVQueuePlayer()
        private var observation: NSKeyValueObservation?

        private var readiness: NSKeyValueObservation?
        var available: [URL] = []

        func start(_ files: HabitatFiles?) {
            if let files = files {
                play(files.clearing, files.visits, startWithPoster: true)
                return
            }
            guard let clearing = Bundle.main.url(forResource: "clearing", withExtension: "mp4", subdirectory: woodlandFolder),
                  let manifest = Bundle.main.url(forResource: "visits", withExtension: "json", subdirectory: "perch"),
                  let data = try? Data(contentsOf: manifest),
                  let names = try? JSONDecoder().decode([String].self, from: data) else { return }
            let visits = names.compactMap { Bundle.main.url(forResource: $0, withExtension: "mp4", subdirectory: woodlandFolder) }
            play(clearing, visits)
        }

        private func play(_ clearing: URL, _ visits: [URL], startWithPoster: Bool = false) {
            guard !visits.isEmpty else { return }
            available = visits
            isOpaque = false
            backgroundColor = .clear
            player.isMuted = true
            player.allowsExternalPlayback = false
            player.preventsDisplaySleepDuringVideoPlayback = false
            (layer as? AVPlayerLayer)?.videoGravity = .resizeAspectFill
            (layer as? AVPlayerLayer)?.player = player

            // The habitat poster is exported from the first frame of clip zero.
            // Keep it visible until the decoder actually presents that frame.
            alpha = 0
            readiness = (layer as? AVPlayerLayer)?.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
                guard layer.isReadyForDisplay else { return }
                DispatchQueue.main.async {
                    guard let self = self, self.readiness != nil else { return }
                    self.readiness = nil
                    UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.35) { self.alpha = 1 }
                }
            }

            var remaining: [URL] = []
            var previous: URL?
            var pauses = startWithPoster ? 1 : 0
            observation = player.observe(\.currentItem, options: [.initial, .new]) { [weak self] _, _ in
                DispatchQueue.main.async {
                    guard let self = self, self.observation != nil else { return }
                    if self.player.status == .failed || self.player.currentItem?.status == .failed {
                        self.stop()
                        return
                    }
                    while self.player.items().count < 2 {
                        let url: URL
                        if pauses > 0 {
                            url = clearing
                            pauses -= 1
                        } else {
                            if remaining.isEmpty {
                                remaining = self.available.shuffled()
                                if remaining.count > 1, remaining.last == previous {
                                    remaining.swapAt(0, remaining.count - 1)
                                }
                            }
                            url = remaining.removeLast()
                            previous = url
                            pauses = Int.random(in: 1...2)
                        }
                        let item = AVPlayerItem(url: url)
                        guard self.player.canInsert(item, after: nil) else { return }
                        self.player.insert(item, after: nil)
                    }
                    self.player.play()
                }
            }
        }

        func stop() {
            readiness = nil
            observation = nil
            player.pause()
            (layer as? AVPlayerLayer)?.player = nil
            player.removeAllItems()
        }
    }
}

private enum PerchPalette {
    static let correct = Color(red: 0.78, green: 0.87, blue: 0.68)
    static let retry = Color(red: 1, green: 0.73, blue: 0.56)

    // The atlas texture and its legend share the same clay-to-gold scale.
    static func terrain(_ level: CGFloat) -> UIColor {
        UIColor(red: 0.49 + level * 0.47, green: 0.28 + level * 0.53,
                blue: 0.20 + level * 0.33, alpha: 1)
    }

    static let charcoal = Color(red: 33/255, green: 31/255, blue: 27/255)
    static let cream = Color(red: 241/255, green: 217/255, blue: 167/255)
    static let ivory = Color(red: 250/255, green: 246/255, blue: 237/255)
    static let clay = Color(red: 201/255, green: 133/255, blue: 97/255)
    static let gold = Color(red: 217/255, green: 174/255, blue: 104/255)
}

private extension View {
    func perchHeading(_ size: CGFloat) -> some View {
        font(.custom("BirdBrainDisplay-Black", size: size))
            .foregroundColor(PerchPalette.ivory)
    }

    // Avoid a separate backdrop blur for each item in scrolling collections.
    func perchCard() -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return background(PerchPalette.ivory.opacity(0.065), in: shape)
            .overlay(shape.strokeBorder(PerchPalette.ivory.opacity(0.10)).allowsHitTesting(false))
    }

    func perchGlass() -> some View {
        let panel = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return background(PerchPalette.charcoal.opacity(0.64), in: panel)
            .background(.ultraThinMaterial, in: panel)
            .overlay(panel.strokeBorder(PerchPalette.ivory.opacity(0.12)).allowsHitTesting(false))
    }
}

// Keep the old image on screen while the next signed poster loads.
private struct HabitatPoster: UIViewRepresentable {
    let image: UIImage
    let reduceMotion: Bool

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView(image: image)
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        guard view.image !== image else { return }
        UIView.transition(with: view, duration: reduceMotion ? 0 : 0.65,
                          options: [.transitionCrossDissolve, .beginFromCurrentState, .allowUserInteraction]) {
            view.image = image
        }
    }
}

private struct PerchWoodland: View {
    @Environment(\.scenePhase) private var phase
    let home: Bool
    let habitat: String
    let entry: HabitatEntry?
    @State private var custom: UIImage?
    @State private var displayed: String = ""
    private var requested: String { entry.map { habitat + $0.version } ?? "" }
    @State private var files: HabitatFiles?
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    private var animate: Bool { home && !reduceMotion && phase == .active && !lowPower }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var photo: UIImage?

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                PerchPalette.charcoal
                if let photo = custom ?? photo {
                    // Keep the feeding stump in frame as the window changes shape.
                    let width = max(size.width, size.height * 16 / 9)
                    let height = width * 9 / 16
                    HabitatPoster(image: photo, reduceMotion: reduceMotion)
                        .saturation(home ? 0.82 : 0.55)
                        .frame(width: width, height: height)
                        .position(x: width / 2 + (size.width - width) * 0.43,
                                  y: height / 2 + (size.height - height) * 0.75)
                    if animate && displayed == requested && (custom == nil || files != nil) {
                        WoodlandVisitor(files: files)
                            .id(files?.clearing)
                            .saturation(0.82)
                            .frame(width: width, height: height)
                            .position(x: width / 2 + (size.width - width) * 0.43,
                                      y: height / 2 + (size.height - height) * 0.75)
                    }
                }
                if home {
                    LinearGradient(stops: [
                        .init(color: .black.opacity(0.72), location: 0),
                        .init(color: .black.opacity(0.26), location: 0.24),
                        .init(color: .clear, location: 0.51),
                        .init(color: .clear, location: 0.74),
                        .init(color: .black.opacity(0.58), location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                    RadialGradient(colors: [PerchPalette.charcoal.opacity(0.65), .clear],
                                   center: .topLeading, startRadius: 0, endRadius: min(810, size.width * 0.85))
                } else {
                    LinearGradient(stops: [
                        .init(color: .black.opacity(0.66), location: 0),
                        .init(color: .black.opacity(0.12), location: 0.24),
                        .init(color: .black.opacity(0.28), location: 0.45),
                        .init(color: .black.opacity(0.56), location: 0.70),
                        .init(color: .black.opacity(0.38), location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                    PerchPalette.charcoal.opacity(0.76)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .task(id: [habitat, entry?.version ?? "", String(animate)]) {
            guard let entry = entry else {
                files = nil
                custom = nil
                displayed = ""
                return
            }
            do {
                let store = HabitatStore.shared
                let poster = try await store.asset(habitat, entry, "poster.jpg")
                try Task.checkCancellation()
                if displayed != requested {
                    guard let image = UIImage(contentsOfFile: poster.path) else { throw URLError(.cannotDecodeContentData) }
                    files = nil
                    custom = image
                    displayed = requested
                    if !reduceMotion { try await Task.sleep(nanoseconds: 650_000_000) }
                }
                guard animate else { return }
                #if targetEnvironment(macCatalyst)
                let tier = "mac"
                #else
                let tier = "mobile"
                #endif
                let clearing = try await store.asset(habitat, entry, tier + "-0.mp4")
                var visits: [URL] = []
                for i in (1...entry.species.count).shuffled() {
                    let url = try await store.asset(habitat, entry, tier + "-" + String(i) + ".mp4")
                    try Task.checkCancellation()
                    visits.append(url)
                    if visits.count == 1 || visits.count == entry.species.count {
                        files = HabitatFiles(clearing: clearing, visits: visits)
                    }
                }
            } catch {
                if !Task.isCancelled && displayed != requested {
                    files = nil
                    custom = nil
                    displayed = ""
                }
            }
        }
        .onAppear {
            if photo == nil, let url = Bundle.main.url(forResource: "woodland", withExtension: "webp", subdirectory: "perch") {
                photo = UIImage(contentsOfFile: url.path)
            }
        }
    }
}

// Keep signed URLs transient. Only verified bytes are persisted, keyed by digest.
private actor PerchMedia {
    static let shared = PerchMedia()
    private let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PerchMedia", isDirectory: true)
    private let session = URLSession(configuration: .ephemeral)
    private var pending: [String: Task<Data, Error>] = [:]
    private var sizes: [String: Int] = [:]
    private var used = 0
    private var indexed = false
    private var hashes: [String: String] = [:]

    func register(_ media: [String: String]) {
        // Older windows may still display a previous, content-addressed photo.
        hashes.merge(media) { _, latest in latest }
    }

    private func store(_ data: Data, at url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        if !indexed {
            for file in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey]) {
                let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                sizes[file.lastPathComponent] = size
                used += size
            }
            indexed = true
        }
        try data.write(to: url, options: .atomic)
        used += data.count - (sizes.updateValue(data.count, forKey: url.lastPathComponent) ?? 0)
        guard used > 250_000_000 else { return }
        let ordered = sizes.keys.map { name -> (String, Date) in
            let file = folder.appendingPathComponent(name)
            return (name, (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast)
        }.sorted { $0.1 < $1.1 }
        for (name, _) in ordered where used > 225_000_000 {
            try? fm.removeItem(at: folder.appendingPathComponent(name))
            used -= sizes.removeValue(forKey: name) ?? 0
        }
    }

    func load(_ file: String) async throws -> Data {
        try Task.checkCancellation()
        guard let hash = hashes[file] else { throw URLError(.fileDoesNotExist) }
        if let task = pending[hash] { return try await task.value }
        let local = folder.appendingPathComponent(hash)
        if let data = try? Data(contentsOf: local), SHA256.hash(data: data).hexString == hash {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: local.path)
            return data
        }
        let task = Task<Data, Error> {
            // The hosted signer needs no account token and also works in local Xcode builds.
            let client = try await CWorldAPIClient(baseURLString: "https://c-world.onrender.com", session: session)
            let url = try await client.signedURL(key: "perch/v1/" + file)
            guard url.scheme == "https" else { throw URLError(.badURL) }
            let (bytes, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  SHA256.hash(data: bytes).hexString == hash else { throw URLError(.cannotDecodeContentData) }
            try? store(bytes, at: local)
            return bytes
        }
        pending[hash] = task
        defer { pending[hash] = nil }
        return try await task.value
    }
}

private extension SHA256.Digest {
    nonisolated var hexString: String { map { String(format: "%02x", $0) }.joined() }
}


// Bound both the PCM working set and the bitmap for short catalog clips.
nonisolated private struct SongSpectrum: Sendable {
    let image: CGImage
    let topKHz: Double

    static func render(_ bytes: Data) throws -> SongSpectrum? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        try bytes.write(to: url)
        let file = try AVAudioFile(forReading: url)
        let rate = file.processingFormat.sampleRate
        guard rate > 0, file.length > 0, file.length <= 3000000,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else { return nil }
        try file.read(into: buffer)
        let length = Int(buffer.frameLength)
        guard length > 0, let samples = buffer.floatChannelData?[0],
              let fft = vDSP.FFT(log2n: 9, radix: .radix2, ofType: DSPSplitComplex.self) else { return nil }
        let width = min(768, max(1, Int(ceil(80 * Double(length) / rate))))
        let height = min(255, max(1, Int(8000 * 512 / rate)))
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: 512, isHalfWindow: false)
        var real = [Float](repeating: 0, count: 256)
        var imag = real
        for x in 0..<width {
            try Task.checkCancellation()
            let offset = Int((Double(x)+0.5) * Double(length) / Double(width)) - 256
            for j in 0..<256 {
                let i = offset + 2*j
                real[j] = i >= 0 && i < length ? samples[i] * window[2*j] : 0
                imag[j] = i+1 >= 0 && i+1 < length ? samples[i+1] * window[2*j+1] : 0
            }
            real.withUnsafeMutableBufferPointer { r in
                imag.withUnsafeMutableBufferPointer { i in
                    var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                    fft.forward(input: split, output: &split)
                }
            }
            for k in 1...height {
                let power = (real[k]*real[k] + imag[k]*imag[k]) / 65536
                let intensity = max(0, min(1, (10 * log10(max(1e-10, power)) + 82) / 64))
                let i = ((height-k)*width+x)*4
                pixels[i] = UInt8(28 + 221*intensity)
                pixels[i+1] = UInt8(27 + 193*intensity)
                pixels[i+2] = UInt8(25 + 121*intensity)
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width*4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return SongSpectrum(image: image, topKHz: Double(height)*rate/512000)
    }
}

@MainActor
private final class PerchAudio: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var current: String?
    @Published private(set) var playing = false
    @Published private(set) var error: String?
    @Published private(set) var loading: String?
    private var download: Task<Void, Never>?
    @Published private(set) var spectrum: SongSpectrum?
    private var analysis: Task<SongSpectrum?, Never>?
    private var player: AVAudioPlayer?
    @Published private(set) var finished = false
    @Published private(set) var phrase: ClosedRange<Double>?
    private var repeatTask: Task<Void, Never>?

    @Published var speed: Float = 1 {
        didSet { player?.rate = speed }
    }
    @Published private(set) var point: Double?

    func yieldPlayback() {
        if loading != nil { stop() }
        else if playing { player?.pause(); playing = false }
    }

    func markStart() {
        clearPhrase()
        point = position
    }

    func repeatRange(_ a: Double, _ b: Double) {
        guard let current, duration > 0 else { return }
        let start = max(0, min(a,b))
        let end = min(duration, max(a,b))
        guard end - start >= 0.15 else { return }
        point = nil
        phrase = start...end
        seek(to: start / duration)
        if !playing { toggle(current) }
        else { monitorPhrase() }
    }

    func togglePhrase() {
        if phrase != nil { clearPhrase(); return }
        let end = min(duration, max(2, position))
        repeatRange(end - 2, end)
    }

    func clearPhrase() {
        point = nil
        repeatTask?.cancel()
        repeatTask = nil
        phrase = nil
    }

    private func monitorPhrase() {
        repeatTask?.cancel()
        guard phrase != nil else { return }
        repeatTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let owner = self, owner.playing, let range = owner.phrase else { return }
                let remaining = range.upperBound - owner.position
                if remaining <= 0 { owner.seek(to: range.lowerBound / owner.duration) }
                try? await Task.sleep(nanoseconds: UInt64(max(0.02, min(0.12, remaining / Double(owner.speed))) * 1e9))
            }
        }
    }

    var position: TimeInterval { finished ? duration : (player?.currentTime ?? 0) }
    // Private sample history keeps frame updates out of the surrounding study view.
    private var history: [CGFloat] = Array(repeating: 0, count: 9)
    private var lastSample: TimeInterval = -1

    func levels(at time: TimeInterval) -> [CGFloat] {
        guard playing, let player, player.isPlaying else { return [] }
        if time < lastSample || time - lastSample > 0.25 {
            history = Array(repeating: 0, count: 9)
            lastSample = -1
        }
        if time - lastSample >= 1.0 / 48 {
            player.updateMeters()
            let db = player.averagePower(forChannel: 0)
            let level = CGFloat(max(0, min(1, (db + 58) / 52)))
            history.removeFirst()
            history.append(level * level)
            lastSample = time
        }
        return history
    }

    func seek(to fraction: Double) {
        guard let player, duration > 0 else { return }
        let target = min(1, max(0, fraction)) * duration
        if let phrase, !phrase.contains(target) || target >= duration { clearPhrase() }
        if target >= duration {
            player.pause()
            playing = false
            finished = true
        } else {
            finished = false
            player.currentTime = target
        }
        lastSample = -1
        history = Array(repeating: 0, count: 9)
    }
    var duration: TimeInterval { player?.duration ?? 0 }

    func stop() {
        clearPhrase()
        analysis?.cancel()
        analysis = nil
        spectrum = nil
        download?.cancel()
        download = nil
        finished = false
        lastSample = -1
        history = Array(repeating: 0, count: 9)
        loading = nil
        player?.stop()
        player = nil
        current = nil
        playing = false
        error = nil
    }

    func toggle(_ id: String, restart: Bool = false) {
        if current == id && playing && !restart {
            player?.pause()
            playing = false
            return
        }
        if current != id {
            stop()
            loading = id
            download = Task { [weak self] in
                let bytes = try? await PerchMedia.shared.load("clips/" + id + ".m4a")
                guard !Task.isCancelled, let self = self else { return }
                self.loading = nil
                self.player = bytes.flatMap { try? AVAudioPlayer(data: $0) }
                self.player?.enableRate = true
                self.player?.rate = self.speed
                self.player?.delegate = self
                self.player?.isMeteringEnabled = true
                self.start(id, restart: restart)
                guard let bytes, self.current == id else { return }
                let job = Task.detached(priority: .utility) { try? SongSpectrum.render(bytes) }
                self.analysis = job
                let result = await job.value
                guard !Task.isCancelled, self.current == id else { return }
                self.spectrum = result
                self.analysis = nil
            }
            return
        }
        start(id, restart: restart)
    }

    private func start(_ id: String, restart: Bool) {
        if restart { clearPhrase() }
        if restart || finished { seek(to: 0) }
        error = nil
        guard let player = player, player.play() else {
            stop()
            error = "Recording unavailable. Try another bird."
            return
        }
        current = id
        playing = true
        monitorPhrase()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let token = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self = self, let active = self.player, ObjectIdentifier(active) == token else { return }
            guard !active.isPlaying else { return }
            if flag, self.playing, let range = self.phrase, let current = self.current {
                self.seek(to: range.lowerBound / self.duration)
                self.start(current, restart: false)
                return
            }
            self.finished = flag
            self.playing = false
            if !flag { self.error = "Playback interrupted. Please replay the recording." }
        }
    }
}



// The playhead follows transport time, never a timer increment or a trailing animation.
private struct SongControls: View {
    @ObservedObject var player: PerchAudio
    let focus: PerchAtlas.Focus?
    let beforePlay: () -> Void
    let tick: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("Speed", selection: $player.speed) {
                    ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 2], id: \.self) { rate in
                        Text(String(format: "%g×", Double(rate))).tag(rate)
                    }
                }.pickerStyle(.menu).labelsHidden().accessibilityLabel("Playback speed")
                Button {
                    tick()
                    beforePlay()
                    player.togglePhrase()
                } label: {
                    Label(player.phrase == nil ? "Loop 2s" : "Stop loop", systemImage: "repeat")
                }
            }
            HStack {
                Button("Set A") { tick(); player.markStart() }
                Button("Set B") {
                    if let a = player.point { tick(); beforePlay(); player.repeatRange(a,player.position) }
                }.disabled(player.point == nil)
                if player.point != nil { Button("Clear") { player.clearPhrase() } }
            }
            if let range = player.phrase {
                Text(String(format: "Loop · %.2f–%.2f s", range.lowerBound, range.upperBound)).monospacedDigit()
            } else if let a = player.point {
                Text(String(format: "A · %.2f s · Move at least 0.15 s, then set B", a))
            } else { Text("Set A and B to repeat a phrase.") }
            if let focus {
                Button("Loop highlight") { tick(); beforePlay(); player.repeatRange(focus.start,focus.end) }
                Text(focus.hint).foregroundColor(PerchPalette.cream)
            }
        }.font(.footnote).buttonStyle(PerchButtonStyle(compact: true))
    }
}

private struct RecordingMeter: View {
    @ObservedObject var audio: PerchAudio
    let clip: String
    let large: Bool
    var level = 0
    @Environment(\.accessibilityReduceMotion) private var reduce

    private func clock(_ seconds: Double) -> String {
        String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }

    var body: some View {
        let active = audio.current == clip
        let running = active && audio.playing
        let duration = active ? audio.duration : 0
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !running)) { _ in
            let seconds = active ? min(duration, max(0, audio.position)) : 0
            let fraction = duration > 0 ? seconds / duration : 0
            let levels = running && !reduce ? audio.levels(at: seconds) : []
            VStack(spacing: 2) {
                if active, level == 0, let spectrum = audio.spectrum {
                    VStack(spacing: 3) {
                        HStack {
                            Text("Spectrogram")
                            Spacer()
                            Text(String(format: "0–%.1f kHz", spectrum.topKHz))
                        }.font(.caption)
                        GeometryReader { geometry in
                            let width = max(1, geometry.size.width)
                            ZStack(alignment: .leading) {
                                Image(decorative: spectrum.image, scale: 1).resizable()
                                if let phrase = audio.phrase, duration > 0 {
                                    Rectangle().fill(PerchPalette.cream.opacity(0.18))
                                        .frame(width: width * (phrase.upperBound - phrase.lowerBound) / duration)
                                        .offset(x: width * phrase.lowerBound / duration)
                                }
                                Rectangle().fill(.white).frame(width: 2).offset(x: (width - 2)*fraction)
                            }.clipShape(RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 0).onChanged { event in
                                audio.seek(to: event.location.x / width)
                            })
                        }.frame(height: large ? 105 : 78)
                        Text("Higher notes appear higher. Drag to seek.").font(.caption2)
                    }.accessibilityHidden(true)
                }
                if level < 2 {
                HStack(spacing: large ? 4 : 3) {
                    ForEach(0..<9, id: \.self) { i in
                        let height = levels.isEmpty ? CGFloat([2,5,3,7,9,6,3,5,2][i]) / 10 : levels[i]
                        Capsule().fill(PerchPalette.cream)
                            .frame(width: large ? 5 : 3, height: 4 + height * (large ? 50 : 26))
                    }
                }
                .frame(height: large ? 56 : 32)
                .opacity(running ? 1 : 0.65)
                .accessibilityHidden(true)
                }
                HStack(spacing: 9) {
                    Text(clock(seconds))
                    GeometryReader { geo in
                        let width = max(1, geo.size.width)
                        ZStack(alignment: .leading) {
                            Capsule().fill(PerchPalette.ivory.opacity(0.16)).frame(height: 4)
                            Capsule().fill(PerchPalette.gold).frame(width: width * fraction, height: 4)
                            if active {
                                Circle().fill(PerchPalette.cream).frame(width: 10, height: 10)
                                    .offset(x: max(0, width - 10) * fraction)
                            }
                        }
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { event in
                            if active { audio.seek(to: event.location.x / width) }
                        }, including: active ? .all : .none)
                    }.frame(height: 36)
                    Text(active ? clock(duration) : "–:––")
                }
                .font(.caption.monospacedDigit()).foregroundColor(PerchPalette.ivory)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Recording position")
                .accessibilityValue(clock(seconds) + " of " + clock(duration))
                .accessibilityAdjustableAction { direction in
                    guard active, duration > 0 else { return }
                    audio.seek(to: fraction + (direction == .increment ? 1 : -1) / duration)
                }
            }.transaction { $0.animation = nil }
        }
    }
}

// Draw marks in the fitted image's coordinates, excluding any letterboxing.
#if DEBUG && targetEnvironment(macCatalyst) && !CWORLD_LOCAL_DISTRIBUTION
import UniformTypeIdentifiers

private struct PhotoReviewRow: Codable, Identifiable {
    let file: String
    let reason: String
    let species: String
    var id: String { file }
}

private struct PhotoReviewExport: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let rows: [PhotoReviewRow]

    init(rows: [PhotoReviewRow]) { self.rows = rows }
    init(configuration: ReadConfiguration) throws {
        rows = try JSONDecoder().decode([PhotoReviewRow].self, from: configuration.file.regularFileContents ?? Data())
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return FileWrapper(regularFileWithContents: try encoder.encode(rows))
    }
}

private struct PhotoFlag: View {
    let file: String
    @AppStorage("birdbrain.photoReview.v1") private var data = Data()
    private let reasons = ["Bird not visible", "Too small or distant", "Blurry or pixelated", "Wrong species", "Other"]

    var body: some View {
        let flags = (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
        Menu {
            ForEach(reasons, id: \.self) { reason in
                Button {
                    var changed = flags
                    changed[file] = reason
                    if let encoded = try? JSONEncoder().encode(changed) { data = encoded }
                } label: {
                    if flags[file] == reason { Label(reason, systemImage: "checkmark") }
                    else { Text(reason) }
                }
            }
            if flags[file] != nil {
                Button("Remove flag") {
                    var changed = flags
                    changed[file] = nil
                    if let encoded = try? JSONEncoder().encode(changed) { data = encoded }
                }
            }
        } label: {
            Image(systemName: flags[file] == nil ? "flag" : "flag.fill")
                .foregroundColor(flags[file] == nil ? .white : PerchPalette.gold)
                .frame(width: 34, height: 34).background(.black.opacity(0.78), in: Circle())
        }
        .buttonStyle(.plain)
        .help(flags[file] ?? "Flag this photo")
        .accessibilityLabel("Flag this photo")
        .padding(12)
    }
}

private struct PhotoReviewQueue: View {
    let deck: PerchCatalog
    let inspect: (PerchCatalog.Bird, Int) -> Void
    @AppStorage("birdbrain.photoReview.v1") private var data = Data()
    @State private var exporting = false
    @State private var error: String?

    var body: some View {
        let flags = (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
        let rows = flags.keys.sorted().map { file in
            let bird = deck.birds.first { bird in bird.photos.contains { $0.file == file } }
            return PhotoReviewRow(file: file, reason: flags[file] ?? "", species: bird?.id ?? "")
        }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Developer · Flagged photos (\(rows.count))").perchHeading(22)
                Spacer()
                Button("Export JSON") { exporting = true }.disabled(rows.isEmpty)
            }
            Text("Stored in this app only. Flags do not change the published photos.").font(.footnote)
            if let error = error { Text(error) }
            ForEach(rows) { row in
                HStack {
                    if let bird = deck.birds.first(where: { $0.id == row.species }),
                       let index = bird.photos.firstIndex(where: { $0.file == row.file }) {
                        Button("\(bird.name) · \(row.reason)") { inspect(bird, index) }
                    } else { Text("Retired photo · " + row.file) }
                    Spacer()
                    Button("Remove") {
                        var changed = flags
                        changed[row.file] = nil
                        if let encoded = try? JSONEncoder().encode(changed) { data = encoded }
                    }
                }
            }
        }
        .padding(18).perchGlass()
        .fileExporter(isPresented: $exporting, document: PhotoReviewExport(rows: rows),
                      contentType: .json, defaultFilename: "birdbrain-flags") { result in
            if case let .failure(failure) = result { error = failure.localizedDescription }
            else { error = nil }
        }
    }
}
#endif

// Keep focus on the gallery while the photo itself changes identity.
private struct PhotoKeys: ViewModifier {
    let step: (Int) -> Void
    let count: Int
    let focused: FocusState<Bool>.Binding
    var zoomed = false
    func body(content: Content) -> some View {
        content
            .focusable(count > 1)
            .focused(focused)
            .focusEffectDisabled()
            .onKeyPress(keys: [.leftArrow, .rightArrow], phases: .down) { key in
                guard count > 1, key.modifiers.intersection([.command, .option, .control, .shift]).isEmpty else { return .ignored }
                step(key.key == .rightArrow ? 1 : -1)
                return .handled
            }
            .onAppear { if count > 1 { focused.wrappedValue = true } }
            #if !targetEnvironment(macCatalyst)
            .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
                let delta = drag.translation
                guard !zoomed, count > 1, abs(delta.width) > 48,
                      abs(delta.width) > abs(delta.height) * 1.6 else { return }
                step(delta.width < 0 ? 1 : -1)
            })
            #endif
    }
}

private struct CoachCheck: View {
    let bird: PerchCatalog.Bird
    let other: PerchCatalog.Bird
    let excluded: Set<String>
    let respond: (Bool) -> Void
    @State private var target: PerchCatalog.Bird?
    @State private var photo: PerchCatalog.Bird.Photo?
    @State private var pick: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let target, let photo {
                Text("Try a different photo · Unscored").font(.headline)
                StudyPhoto(photo: photo, mark: pick == nil ? nil : photo.primaryMark)
                    .frame(height: 210)
                ForEach([bird, other]) { choice in
                    Button {
                        guard pick == nil else { return }
                        pick = choice.id
                        respond(choice.id == target.id)
                    } label: {
                        HStack {
                            Text(choice.name)
                            Spacer()
                            if pick != nil && choice.id == target.id { Image(systemName: "checkmark.circle.fill") }
                            else if pick == choice.id { Image(systemName: "xmark.circle") }
                        }
                    }.disabled(pick != nil)
                }
                if let pick {
                    Text((pick == target.id ? "Correct · " : "Look again · ") + target.name).bold()
                    Text(photo.primaryMark?.note ?? target.cueHeading)
                }
                Text(photo.photographer).font(.caption)
            }
        }
        .onAppear {
            guard target == nil else { return }
            for candidate in [bird, other].shuffled() {
                if let fresh = candidate.photos.filter({ !excluded.contains($0.file) && $0.detailOnly != true }).randomElement() {
                    target = candidate
                    photo = fresh
                    return
                }
            }
        }
    }
}

private struct ChallengeImage: View {
    let photo: PerchCatalog.Bird.Photo
    let stage: ChallengeStage
    @State private var image: UIImage?
    @State private var failed = false
    @State private var retry = 0

    var body: some View {
        ZStack {
            if stage == .silhouette, let points = photo.silhouette {
                PerchPalette.cream
                Canvas { context, size in
                    var path = Path()
                    for i in stride(from: 0, to: points.count - 1, by: 2) {
                        let point = CGPoint(x: points[i], y: points[i+1])
                        if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    path.closeSubpath()
                    let box = path.boundingRect
                    let scale = min(size.width / max(1, box.width), size.height / max(1, box.height)) * 0.8
                    context.translateBy(x: size.width / 2, y: size.height / 2)
                    context.scaleBy(x: scale, y: scale)
                    context.translateBy(x: -box.midX, y: -box.midY)
                    context.fill(path, with: .color(Color(red: 0.12, green: 0.11, blue: 0.10)))
                }
            } else if let image, let mark = photo.primaryMark {
                GeometryReader { proxy in
                    let fraction: CGFloat = stage == .partial ? 0.65 : min(0.45, max(0.28, mark.diameter * 2))
                    let side = min(proxy.size.width, proxy.size.height)
                    let width = side / min(fraction, image.size.height / image.size.width)
                    let height = width * image.size.height / image.size.width
                    let x = min(width - side/2, max(side/2, width * mark.x))
                    let y = min(height - side/2, max(side/2, height * mark.y))
                    Image(uiImage: image).resizable().frame(width: width, height: height)
                        .offset(x: side/2-x, y: side/2-y)
                        .frame(width: side, height: side, alignment: .topLeading)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .position(x: proxy.size.width/2, y: proxy.size.height/2)
                }
            } else if failed {
                Button("Retry photo") { retry += 1 }
            } else { ProgressView() }
        }
        .task(id: retry) {
            guard stage != .silhouette else { return }
            failed = false
            let result = await PerchPhotos.shared.image("photos/" + photo.file)
            guard !Task.isCancelled else { return }
            image = result
            failed = image == nil
        }
    }
}

private struct StudyPhoto: View {
    let photo: PerchCatalog.Bird.Photo
    var mark: FieldGuide.Mark?
    var enlarged = false
    var challenge: FieldGuide.Mark?
    var onGuess: ((Bool) -> Void)?
    @State private var pan = CGSize.zero
    @GestureState private var drag = CGSize.zero

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let dx = min(size.width / 2, max(-size.width / 2, pan.width + drag.width))
            let dy = min(size.height / 2, max(-size.height / 2, pan.height + drag.height))
            PerchImage(file: "photos/" + photo.file, mark: mark, challenge: challenge, onGuess: onGuess)
                .frame(width: size.width, height: size.height)
                .scaleEffect(enlarged ? 2 : 1)
                .offset(x: enlarged ? dx : 0, y: enlarged ? dy : 0)
                .contentShape(Rectangle())
                .gesture(DragGesture().updating($drag) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        pan.width = min(size.width / 2, max(-size.width / 2, pan.width + value.translation.width))
                        pan.height = min(size.height / 2, max(-size.height / 2, pan.height + value.translation.height))
                    }, including: enlarged ? .all : .none)
        }.clipped()
        #if DEBUG && targetEnvironment(macCatalyst) && !CWORLD_LOCAL_DISTRIBUTION
        .overlay(alignment: .bottomLeading) { PhotoFlag(file: photo.file) }
        #endif
    }
}

// Share in-flight work with the visible gallery. Retain just a few decoded
// images in RAM so switching birds does not require a disk read or a decode.
@MainActor
private final class PerchPhotos {
    static let shared = PerchPhotos()
    private let ready = NSCache<NSString, UIImage>()
    private var pending: [String: Task<UIImage?, Never>] = [:]

    private init() {
        ready.countLimit = 12
        ready.totalCostLimit = 32 * 1024 * 1024
    }

    func cached(_ file: String) -> UIImage? {
        ready.object(forKey: file as NSString)
    }

    func image(_ file: String) async -> UIImage? {
        if let image = cached(file) { return image }
        if let request = pending[file] { return await request.value }
        guard !Task.isCancelled else { return nil }
        let request = Task.detached(priority: Task.currentPriority) { () -> UIImage? in
            guard let bytes = try? await PerchMedia.shared.load(file),
                  let image = UIImage(data: bytes) else { return nil }
            return image.preparingForDisplay() ?? image
        }
        pending[file] = request
        let image = await request.value
        pending[file] = nil
        if let image = image, let cg = image.cgImage {
            ready.setObject(image, forKey: file as NSString, cost: cg.bytesPerRow * cg.height)
        }
        return image
    }
}

// The overlay inherits the fitted image bounds, excluding letterboxing.
private struct FieldRing: View {
    let mark: FieldGuide.Mark
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var drawn = false

    var body: some View {
        GeometryReader { proxy in
            let diameter = proxy.size.width * mark.diameter
            Circle()
                .trim(from: 0, to: drawn || reduce ? 1 : 0)
                .stroke(PerchPalette.cream, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: .black, radius: 2)
                .frame(width: diameter, height: diameter)
                .position(x: proxy.size.width * mark.x, y: proxy.size.height * mark.y)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
        .onAppear { withAnimation(reduce ? nil : .easeOut(duration: 0.42)) { drawn = true } }
    }
}

private struct MasteryMeter: View {
    let level: PerchProgress.Mastery
    var advanced = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var visible = false
    var body: some View {
        let levels = Array(PerchProgress.Mastery.allCases.dropFirst())
        let count = (levels.firstIndex(of: level) ?? -1) + 1
        let tone = level == .mastered ? PerchPalette.gold : PerchPalette.correct
        HStack(spacing: 9) {
            HStack(spacing: 4) {
                ForEach(levels.indices, id: \.self) { i in
                    Capsule().fill(i < count && (visible || reduce) ? tone : PerchPalette.ivory.opacity(0.17))
                        .frame(width: 14, height: 6)
                        .animation(reduce ? nil : .easeOut(duration: 0.2).delay(Double(i) * 0.055), value: visible)
                }
            }
            if advanced { Image(systemName: "arrow.up.circle.fill").foregroundStyle(tone) }
            Text(level.rawValue).font(.subheadline.weight(.semibold)).foregroundStyle(tone)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((advanced ? "Advanced to " : "Mastery level ") + level.rawValue)
        .onAppear { visible = true }
    }
}

private struct PerchImage: View {
    let file: String
    var fill = false
    var mark: FieldGuide.Mark?
    var challenge: FieldGuide.Mark?
    var onGuess: ((Bool) -> Void)?
    @State private var image: UIImage?
    @State private var failed = false
    @State private var retry = 0

    var body: some View {
        Group {
            if let image = image ?? PerchPhotos.shared.cached(file) {
                Image(uiImage: image).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
                    .overlay {
                        if let mark = mark { FieldRing(mark: mark).id(mark.feature) }
                        if let challenge {
                            GeometryReader { proxy in
                                Color.clear.contentShape(Rectangle())
                                    .gesture(SpatialTapGesture().onEnded { tap in
                                        let size = proxy.size
                                        let dx = tap.location.x - size.width * challenge.x
                                        let dy = tap.location.y - size.height * challenge.y
                                        onGuess?(hypot(dx,dy) <= max(16, size.width * challenge.diameter / 2))
                                    })
                            }
                        }
                    }
            } else if failed {
                Button("Retry photo") { retry += 1 }.buttonStyle(.plain)
            } else {
                ProgressView()
            }
        }
        .task(id: file + String(retry)) {
            image = nil
            failed = false
            let loaded = await PerchPhotos.shared.image(file)
            guard !Task.isCancelled else { return }
            image = loaded
            failed = loaded == nil
        }
    }
}

// Keep hit testing stationary. Only the contents respond to the pointer.
private struct DiscoveryBadge: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var appeared = false
    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(PerchPalette.gold.opacity(0.18))
                BirdBrainGlyph().foregroundStyle(PerchPalette.cream)
                    .scaleEffect(appeared || reduce ? 1 : 0.52)
                    .rotationEffect(.degrees(appeared || reduce ? 0 : -16))
                    .animation(reduce ? nil : .spring(response: 0.39, dampingFraction: 0.58), value: appeared)
                if !reduce {
                    ForEach(0..<6, id: \.self) { i in
                        Image(systemName: "sparkle").font(.system(size: i % 2 == 0 ? 10 : 7))
                            .foregroundStyle(PerchPalette.gold)
                            .offset(y: appeared ? -28 : -10)
                            .rotationEffect(.degrees(Double(i) * 60 + 15))
                            .opacity(appeared ? 0 : 1)
                            .animation(.easeOut(duration: 0.66).delay(0.09), value: appeared)
                    }
                }
            }.frame(width: 34, height: 34).accessibilityHidden(true)
            Text("Added to your Field Guide").font(.subheadline.weight(.semibold))
                .foregroundStyle(PerchPalette.correct)
        }
        .padding(.vertical, 7).padding(.leading, 9).padding(.trailing, 16)
        .background(PerchPalette.correct.opacity(0.10), in: Capsule())
        .overlay(Capsule().strokeBorder(PerchPalette.correct.opacity(0.22)))
        .onAppear { appeared = true }
    }
}

private struct StreakRibbon: View {
    let replay: () -> Void
    let report: BirdMissions
    let compact: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var visible = false
    private var active: Bool { report.week[report.weekday] }
    private var lit: Bool { visible || reduced }
    private let ember = Color(red: 1, green: 0.59, blue: 0.29)
    private let honey = Color(red: 1, green: 0.83, blue: 0.48)

    private var count: some View {
        HStack(spacing: 12) {
            Image(systemName: "flame.fill").font(.system(size: 30, weight: .bold))
                .foregroundStyle(LinearGradient(colors: [honey, ember], startPoint: .top, endPoint: .bottom))
                .shadow(color: ember.opacity(active ? 0.5 : 0), radius: 8)
                .scaleEffect(lit ? 1 : 0.48).rotationEffect(.degrees(lit ? 0 : -18))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(report.streak) day streak").font(.system(size: 21, weight: .heavy, design: .rounded))
                    .foregroundColor(honey).monospacedDigit()
                    .offset(y: lit ? 0 : 5)
                Text(active ? "Today secured · Replay" : report.streak == 0 ? "Start with one answer" : "One answer to extend")
                    .font(.caption).foregroundColor(PerchPalette.ivory.opacity(0.8))
            }
        }.animation(reduced ? nil : .spring(response: 0.5, dampingFraction: 0.6), value: visible)
    }

    private func day(_ i: Int) -> some View {
        let done = report.week[i]
        let today = i == report.weekday
        let connected = i > 0 && done && report.week[i-1]
        let label = ["Mon","Tue","Wed","Thu","Fri","Sat","Sun"][i]
        return VStack(spacing: 7) {
            Text(label).font(.caption.bold()).foregroundColor(today ? honey : PerchPalette.ivory.opacity(0.75))
            ZStack {
                if i > 0 {
                    GeometryReader { cell in
                        let span = max(0, cell.size.width - 24)
                        Rectangle().fill(Color.white.opacity(0.11))
                            .overlay(alignment: .leading) {
                                Rectangle().fill(ember).scaleEffect(x: connected && lit ? 1 : 0, anchor: .leading)
                            }.frame(width: span, height: 4).offset(x: -span/2, y: 13)
                    }
                }
                Circle().fill(Color(red: 0.21, green: 0.18, blue: 0.15))
                    .overlay {
                        if done {
                            Circle().fill(LinearGradient(colors: [honey,ember], startPoint: .top, endPoint: .bottom))
                                .overlay(Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundColor(.black))
                                .scaleEffect(lit ? 1 : 0.01)
                        } else if today { Circle().fill(honey).padding(9) }
                    }
                    .frame(width: 26, height: 26)
                    .overlay(Circle().stroke(today ? honey : .clear, lineWidth: 1.5).padding(-3))
                    .shadow(color: today && done ? ember.opacity(0.45) : .clear, radius: 6)
            }.frame(maxWidth: .infinity).frame(height: 30)
        }
        .animation(reduced ? nil : .spring(response: 0.42, dampingFraction: 0.7).delay(0.12 + Double(i)*0.065), value: visible)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label + (today ? ", today" : "") + (done ? ", studied" : ", no practice"))
    }

    var body: some View {
        BirdBrainStack(vertical: compact, spacing: 16) {
            if active {
                Button(action: replay) { count.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .help("Replay Brain Streak")
            } else {
                count
            }
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in day(i) }
            }.frame(maxWidth: compact ? .infinity : 490)
            VStack(alignment: .leading, spacing: 5) {
                Text(report.days >= 4 ? "Weekly goal met · \(report.days) days" : "This week · \(report.days)/4 days")
                    .font(.caption.bold()).foregroundColor(PerchPalette.cream)
                GeometryReader { proxy in
                    Capsule().fill(Color.white.opacity(0.12))
                        .overlay(alignment: .leading) {
                            Capsule().fill(LinearGradient(colors: [ember,honey], startPoint: .leading, endPoint: .trailing))
                                .frame(width: lit ? proxy.size.width * min(1, CGFloat(report.days)/4) : 0)
                        }
                }.frame(height: 7)
                .animation(reduced ? nil : .easeOut(duration: 0.65).delay(0.25), value: visible)
            }.frame(maxWidth: compact ? .infinity : 175)
        }
        .frame(maxWidth: .infinity).padding(16)
        .background(LinearGradient(colors: [ember.opacity(0.16), Color.white.opacity(0.035)], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(ember.opacity(0.22)))
        .onAppear { visible = true }
    }
}

private struct DiscoveryReveal: ViewModifier {
    let enabled: Bool
    @State private var revealed = false
    func body(content: Content) -> some View {
        content.saturation(enabled && !revealed ? 0 : 1)
            .onAppear { withAnimation(.easeOut(duration: 0.75)) { revealed = true } }
    }
}

// The wave and the badge share a rounded crest with a smaller trailing tip.

private struct BrainContinueStyle: ButtonStyle {
    let continuing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed || continuing
        let raised = hovering && !down
        return configuration.label
            .font(.headline.bold()).foregroundColor(PerchPalette.charcoal)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(down ? PerchPalette.gold : raised ? PerchPalette.ivory : PerchPalette.cream, in: Capsule())
            .contentShape(Capsule())
            .compositingGroup()
            .shadow(color: PerchPalette.gold.opacity(0.68), radius: 0, y: down ? 0 : 4)
            .shadow(color: PerchPalette.gold.opacity(raised ? 0.24 : 0), radius: 12, y: 4)
            .scaleEffect(reduced ? 1 : down ? 0.98 : raised ? 1.02 : 1)
            .offset(y: reduced ? 0 : down ? 4 : raised ? -2 : 0)
            .animation(reduced ? nil : .easeOut(duration: 0.16), value: hovering)
            .animation(reduced ? nil : .easeOut(duration: 0.075), value: down)
            .onHover { hovering = $0 }
    }
}

private struct BrainStreakCelebration: View {
    let report: BirdMissions
    let dismiss: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var counted = false
    @State private var lifted = false
    @State private var stamped = false
    @State private var continuing = false

    private func day(_ i: Int) -> some View {
        let done = report.week[i] && (i != report.weekday || stamped || reduced)
        return VStack(spacing: 7) {
            Text(["M","T","W","T","F","S","S"][i])
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundColor(i == report.weekday ? PerchPalette.gold : PerchPalette.ivory.opacity(0.7))
            Circle().fill(done ? PerchPalette.gold : PerchPalette.ivory.opacity(0.1))
                .overlay {
                    if done {
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .black)).foregroundColor(PerchPalette.charcoal)
                    }
                }
                .frame(width: 26, height: 26)
                .scaleEffect(done ? 1 : 0.84)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(["Monday","Tuesday","Wednesday","Thursday","Friday","Saturday","Sunday"][i] + (report.week[i] ? ", complete" : ""))
    }

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let unit = min(210, h * 0.29, geo.size.width * 0.52)
            let raised = lifted || reduced
            let lit = counted || reduced
            let rise = min(90, h * 0.11)
            let diameter = max(geo.size.width * 1.7, h * 2)
            ZStack {
                PerchPalette.charcoal.ignoresSafeArea()
                RadialGradient(colors: [PerchPalette.clay.opacity(0.44), PerchPalette.clay.opacity(0.12)],
                               center: .top, startRadius: 0, endRadius: h * 0.6)
                    .ignoresSafeArea().opacity(raised ? 1 : 0)
                Circle().fill(PerchPalette.charcoal)
                    .frame(width: diameter, height: diameter)
                    .offset(y: diameter / 2 - h * 0.5 + (raised ? h * 0.29 : -h * 0.45))
                    .accessibilityHidden(true)
                VStack(spacing: min(14, h * 0.016)) {
                    ZStack {
                        StreakFlame(celebration: true, streak: 5)
                        Image("BirdBrainMark").renderingMode(.template).resizable().scaledToFit()
                            .foregroundColor(PerchPalette.ivory)
                            .frame(width: unit * 0.43, height: unit * 0.43)
                            .offset(y: unit * 0.106)
                            .rotationEffect(.degrees(lit ? 0 : -12))
                    }
                    .frame(width: unit, height: unit)
                    .shadow(color: PerchPalette.gold.opacity(0.24), radius: 16, y: 8)
                    .accessibilityHidden(true)
                    Text(String(lit ? report.streak : report.streak - 1))
                        .font(.system(size: unit * 0.61, weight: .black, design: .rounded))
                        .foregroundColor(lit ? PerchPalette.gold : PerchPalette.ivory.opacity(0.24))
                        .scaleEffect(lit ? 1 : 0.68)
                        .accessibilityLabel("\(report.streak) day streak")
                    Text("Brain Streak")
                        .font(.system(size: min(32, unit * 0.19), weight: .heavy, design: .rounded))
                        .foregroundColor(PerchPalette.ivory).opacity(lit ? 1 : 0)
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { day($0) }
                    }
                    .padding(.vertical, min(16, h * 0.018))
                    .background(PerchPalette.ivory.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
                    .opacity(raised ? 1 : 0)
                    Button {
                        if reduced { dismiss() } else { continuing = true }
                    } label: {
                        Text("Continue →")
                    }
                    .buttonStyle(BrainContinueStyle(continuing: continuing))
                    .keyboardShortcut(.defaultAction)
                    .task(id: continuing) {
                        guard continuing else { return }
                        do { try await Task.sleep(nanoseconds: 110_000_000) } catch { return }
                        dismiss()
                    }
                    .opacity(raised ? 1 : 0)
                }
                .frame(width: min(376, geo.size.width - 32))
                .scaleEffect(min(1, h / 400)).offset(y: raised ? 0 : rise)
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44)
                        .foregroundColor(PerchPalette.ivory)
                }
                .accessibilityLabel("Close celebration").buttonStyle(.plain).keyboardShortcut(.cancelAction)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(8)
            }
            .frame(width: geo.size.width, height: h)
        }
        .task {
            guard !reduced else { return }
            do {
                try await Task.sleep(nanoseconds: 480_000_000)
                withAnimation(.interpolatingSpring(stiffness: 190, damping: 12)) { counted = true }
                try await Task.sleep(nanoseconds: 740_000_000)
                withAnimation(.easeInOut(duration: 0.62)) { lifted = true }
                try await Task.sleep(nanoseconds: 640_000_000)
                withAnimation(.interpolatingSpring(stiffness: 230, damping: 10)) { stamped = true }
            } catch { return }
        }
    }
}


private struct StreakFlame: View {
    var celebration = false
    let streak: Int
    var banner = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var phase
    @State private var start = Date.now

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduce || phase != .active)) { clock in
            let age = reduce ? 2.0 : max(0, clock.date.timeIntervalSince(start))
            Canvas { context, size in
                if banner { wave(&context, size, age) }
                else if celebration {
                    context.scaleBy(x: size.width / 54, y: size.height / 54)
                    badge(&context, CGSize(width: 54, height: 54), age)
                } else { badge(&context, size, age) }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func badge(_ context: inout GraphicsContext, _ size: CGSize, _ age: Double) {
        let level = Double(min(5, streak) - 3)
        let t = age * (5.5 + level)
        let pop = sin(min(1, age / 0.52) * .pi)
        let height = 32 + level * 4 + 2 * sin(t * 2) + pop * (4 + level)
        let width = 27 + level * 3 - sin(t * 2)
        let x = size.width / 2, y = size.height / 2 + 19
        var path = Path()
        let lean = 0.11 * sin(t)
        func p(_ a: Double, _ b: Double) -> CGPoint {
            CGPoint(x: x + width * a, y: y - height * b)
        }
        path.move(to: p(0,0))
        path.addCurve(to: p(-0.5,0.4), control1: p(-0.29,0), control2: p(-0.5,0.17))
        path.addCurve(to: p(lean-0.13,0.96), control1: p(-0.5,0.7), control2: p(lean-0.15,0.67))
        path.addCurve(to: p(0.18,0.59), control1: p(lean-0.12,1.1), control2: p(0.24,0.85))
        path.addCurve(to: p(0.32,0.69+lean*0.4), control1: p(0.27,0.65), control2: p(0.25,0.73+lean*0.4))
        path.addCurve(to: p(0,0), control1: p(0.62,0.54), control2: p(0.56,0))
        context.fill(path, with: .linearGradient(Gradient(colors: [
            Color(red:1, green:0.84, blue:0.26), Color(red:1, green:0.45, blue:0.06), Color(red:0.85, green:0.15, blue:0.03)
        ]), startPoint:p(0,1), endPoint:p(0,0)))
        if !reduce {
            for i in 0..<Int(level)+1 {
                let u = (age * 1.4 + Double(i)*0.37).truncatingRemainder(dividingBy: 1)
                let dx = (i == 1 ? -1.0 : 1.0) * (11 + 6*u)
                let r = 3.6 * sin(u * .pi)
                context.fill(Path(ellipseIn: CGRect(x:x+dx-r/2,y:y-27-19*u,width:r,height:r*1.4)),
                             with:.color(Color(red:1,green:0.58,blue:0.08)))
            }
        }
    }

    private func wave(_ context: inout GraphicsContext, _ size: CGSize, _ age: Double) {
        let w = size.width, h = size.height
        let colors = [Color(red:0.63,green:0.15,blue:0.035), Color(red:0.94,green:0.33,blue:0.035), Color(red:1,green:0.73,blue:0.14)]
        for layer in 0..<3 {
            let d = Double(layer)
            let step = 100 - d*21
            var path = Path()
            path.move(to: CGPoint(x:-step,y:h))
            for i in -1...Int(w/step)+1 {
                let x = Double(i) * step + d*13
                let t = age * (4 + d) - Double(i)*1.87 + d
                let ignition = min(1, max(0, (age - x/max(w,1)*0.48)*3))
                let height = h * (0.78 - d*0.29) * (0.82 + 0.17*sin(t)) * ignition
                let lean = 0.10 * sin(t*0.76)
                func p(_ a: Double, _ b: Double) -> CGPoint {
                    CGPoint(x:x+step*a,y:h-height*b)
                }
                path.addCurve(to:p(0.4+lean,0.94),control1:p(0.12,0.64),control2:p(0.31+lean,0.50))
                path.addCurve(to:p(0.62,0.48),control1:p(0.47+lean,1.12),control2:p(0.65,0.75))
                path.addCurve(to:p(0.77,0.68),control1:p(0.72,0.54),control2:p(0.70,0.79))
                path.addCurve(to:p(1,0.28),control1:p(0.91,0.53),control2:p(0.87,0.34))
            }
            path.addLine(to:CGPoint(x:w+step*3,y:h))
            path.closeSubpath()
            let fill = Gradient(colors: [colors[layer].opacity(layer == 1 ? 0.42 : 1), colors[layer]])
            context.fill(path, with: .linearGradient(fill, startPoint: CGPoint(x:0, y:h*0.55), endPoint: CGPoint(x:0, y:h)))
        }
        // Use the existing flame clock and keep the highlight continuous across the seam.
        guard w > 40, h > 40 else { return }
        let rim = Path(roundedRect: CGRect(x:1.5, y:1.5, width:w-3, height:h-3), cornerRadius:18.5)
        context.stroke(rim, with:.color(.orange.opacity(0.55)), lineWidth:1)
        guard !reduce else { return }
        let perimeter = 2 * (w + h - 80) + 37 * Double.pi
        let head = perimeter * (age / 4.2).truncatingRemainder(dividingBy:1)
        let bands: [(Double, Double, Color)] = [
            (90, 7, .orange.opacity(0.23)), (62, 3, .yellow.opacity(0.52)), (28, 2, .white)
        ]
        for (length, width, color) in bands {
            let style = StrokeStyle(lineWidth: width, lineCap: .round,
                                    dash: [length, perimeter-length], dashPhase: length-head)
            context.stroke(rim, with: .color(color), style: style)
        }
    }
}


// The result stays visible while the identification clues are explored.
private struct BirdVerdict: View {
    let streak: Int
    let hit: Bool
    let name: String
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var arrived = false
    private var tint: Color { hit ? PerchPalette.correct : PerchPalette.retry }

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                if !reduce && hit && streak < 3 {
                    ForEach(0..<8, id: \.self) { i in
                        Capsule().fill(PerchPalette.charcoal.opacity(i.isMultiple(of: 2) ? 0.9 : 0.5))
                            .frame(width: 3, height: 7)
                            .offset(y: arrived ? -40 : -18)
                            .rotationEffect(.degrees(Double(i) * 45 + 15))
                    }
                    .opacity(arrived ? 0 : 1)
                    .animation(.easeOut(duration: 0.46).delay(0.06), value: arrived)
                }
                Circle().fill(hit && streak >= 3 ? PerchPalette.ivory : PerchPalette.charcoal)
                if hit && streak >= 3 {
                    StreakFlame(streak: streak)
                } else {
                    Image(systemName: hit ? "checkmark" : "xmark")
                    .font(.system(size: 25, weight: .heavy))
                    .foregroundColor(tint)
                    .scaleEffect(arrived || reduce ? 1 : 0.35)
                    .rotationEffect(.degrees(arrived || reduce ? 0 : -18))
                    .animation(reduce ? nil : .spring(response: 0.32, dampingFraction: 0.57), value: arrived)
                }
            }
            .frame(width: 54, height: 54)
            .scaleEffect(arrived || reduce ? 1 : 0.32)
            .animation(reduce ? nil : .spring(response: 0.42, dampingFraction: 0.55), value: arrived)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(hit ? (streak >= 3 ? "Correct! · \(streak) in a row" : "Correct!") : "Not quite · Correct answer")
                    .font(.subheadline.bold()).foregroundStyle((hit && streak >= 5 ? PerchPalette.ivory : PerchPalette.charcoal).opacity(0.88))
                Text(name).font(.custom(CWorldFonts.poppins(.semibold), size: 23)).foregroundStyle(hit && streak >= 5 ? PerchPalette.ivory : PerchPalette.charcoal)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .onAppear {
            arrived = true
            UIAccessibility.post(notification: .announcement, argument: (hit ? "Correct! " : "Not quite. Correct answer. ") + name + (hit && streak >= 3 ? ". \(streak) in a row." : ""))
        }
    }
}

private struct PracticeAdvanceStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline.bold())
            .padding(.horizontal, 22).frame(minHeight: 48)
            .foregroundStyle(PerchPalette.ivory)
            .background(PerchPalette.charcoal, in: RoundedRectangle(cornerRadius: 15))
            .compositingGroup().shadow(color: .black.opacity(0.36), radius: 0, y: configuration.isPressed ? 0 : 4)
            .brightness(hover ? 0.09 : 0)
            .offset(y: reduce ? 0 : configuration.isPressed ? 4 : hover ? -1 : 0)
            .animation(reduce ? nil : .easeOut(duration: 0.11), value: configuration.isPressed)
            .onHover { hover = $0 }
    }
}

private struct AnswerMotion: GeometryEffect {
    var animatableData: CGFloat
    let hit: Bool

    func effectValue(size: CGSize) -> ProjectionTransform {
        let t = animatableData
        let decay = (1 - t) * (1 - t)
        let x: CGFloat = hit ? 0 : 8 * sin(4 * .pi * t) * (1 - 0.58 * t)
        let y: CGFloat = hit ? -10 * sin(3 * .pi * t) * decay : 0
        return ProjectionTransform(CGAffineTransform(translationX: x, y: y))
    }
}

private struct ChoiceEntrance: ViewModifier {
    let order: Int
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var shown = false
    func body(content: Content) -> some View {
        content.opacity(shown || reduce ? 1 : 0)
            .offset(x: shown || reduce ? 0 : 32)
            .onAppear {
                withAnimation(reduce ? nil : .easeOut(duration: 0.28).delay(Double(order) * 0.055)) { shown = true }
            }
    }
}

private struct PerchAnswerStyle: ButtonStyle {
    enum Outcome { case idle, hit, miss, reveal, muted }
    let outcome: Outcome
    let prepareFeedback: () -> Void
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration, outcome: outcome)
            .onChange(of: configuration.isPressed) { down in if down { prepareFeedback() } }
    }

    private struct Row: View {
        let configuration: ButtonStyle.Configuration
        let outcome: Outcome
        @Environment(\.accessibilityReduceMotion) private var reduce
        @Environment(\.isEnabled) private var enabled
        @State private var inside = false

        var body: some View {
            let active = inside && enabled && outcome == .idle
            let pressed = configuration.isPressed && enabled && outcome == .idle
            let marked = outcome == .hit || outcome == .miss || outcome == .reveal
            let delay = outcome == .reveal ? 0.20 : 0.0
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            let tint = outcome == .miss ? Color(red: 0.886, green: 0.612, blue: 0.486)
                                       : Color(red: 0.74, green: 0.86, blue: 0.66)
            let edge = marked ? tint.opacity(0.7) : active ? PerchPalette.cream.opacity(0.8) : PerchPalette.ivory.opacity(0.32)
            return configuration.label
                .padding(.trailing, 30)
                .overlay(alignment: .trailing) {
                    ZStack {
                        Image(systemName: "arrow.right")
                            .foregroundColor(PerchPalette.cream)
                            .opacity(active ? 1 : 0)
                            .offset(x: active || reduce ? 0 : -6)
                        Image(systemName: outcome == .miss ? "xmark" : "checkmark")
                            .font(.system(size: 18, weight: .heavy))
                            .foregroundColor(PerchPalette.charcoal)
                            .opacity(marked ? 1 : 0)
                            .scaleEffect(marked || reduce ? 1 : 0.55)
                            .animation(reduce ? nil : .spring(response: 0.23, dampingFraction: 0.58).delay(delay), value: marked)
                    }.accessibilityHidden(true)
                }
                .padding(.horizontal, 15).padding(.vertical, 12)
                .foregroundColor(marked ? PerchPalette.charcoal : PerchPalette.ivory)
                .background(marked ? tint : active ? PerchPalette.cream.opacity(0.21) : PerchPalette.ivory.opacity(0.10), in: shape)
                .overlay(shape.strokeBorder(marked ? tint : PerchPalette.cream.opacity(active ? 0.8 : 0.13), lineWidth: 2))
                .background {
                    shape.strokeBorder(edge, lineWidth: 4)
                        .offset(y: 4)
                        .mask(Rectangle().frame(height: 6).offset(y: 4).frame(maxHeight: .infinity, alignment: .bottom))
                        .opacity(pressed ? 0 : 1)
                }
                .opacity(outcome == .muted ? 0.64 : 1)
                .animation(reduce ? nil : .easeOut(duration: 0.12).delay(delay), value: outcome)
                .scaleEffect(pressed && !reduce ? 0.985 : 1)
                .offset(y: reduce ? 0 : pressed ? 4 : active ? -2 : 0)
                .animation(reduce || pressed ? nil : .easeOut(duration: 0.1), value: pressed)
                .modifier(AnswerMotion(animatableData: !reduce && (outcome == .hit || outcome == .miss) ? 1 : 0, hit: outcome == .hit))
                .animation(reduce ? nil : .linear(duration: outcome == .miss ? 0.2 : 0.34), value: outcome)
                .contentShape(Rectangle())
                .animation(reduce ? nil : .easeOut(duration: 0.14), value: active)
                #if targetEnvironment(macCatalyst)
                .onHover { over in
                    inside = over
                    if over && enabled { NSCursor.pointingHand.set() }
                    else { NSCursor.arrow.set() }
                }
                .onDisappear { if inside { NSCursor.arrow.set() } }
                #endif
        }
    }
}

private struct PerchButtonStyle: ButtonStyle {
    var prominent = false
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        Surface(configuration: configuration, prominent: prominent, compact: compact)
    }
    private struct Surface: View {
        let configuration: ButtonStyle.Configuration
        let prominent: Bool
        let compact: Bool
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduce
        @State private var hovering = false
        var body: some View {
            let active = enabled && hovering
            let pressed = enabled && configuration.isPressed
            return configuration.label
                .font(.custom(CWorldFonts.poppins(.semibold), size: compact ? 12 : 14))
                .padding(.horizontal, compact ? 11 : 16).padding(.vertical, compact ? 8 : 12)
                #if !targetEnvironment(macCatalyst)
                .frame(minWidth: 44, minHeight: 44)
                #endif
                .foregroundStyle(prominent ? PerchPalette.charcoal : PerchPalette.ivory)
                .background(prominent ? PerchPalette.cream : PerchPalette.ivory.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(PerchPalette.ivory.opacity(0.13)))
                .brightness(pressed ? -0.06 : active ? 0.06 : 0)
                .opacity(enabled ? 1 : 0.5)
                .scaleEffect(pressed && !reduce ? 0.975 : 1)
                .offset(y: active && !pressed && !reduce ? -1 : 0)
                .animation(reduce ? nil : .easeOut(duration: 0.14), value: active)
                .animation(reduce ? nil : .easeOut(duration: 0.09), value: pressed)
                .contentShape(Rectangle())
                .onHover { over in
                    hovering = over
                    #if targetEnvironment(macCatalyst)
                    if enabled && over { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
                    #endif
                }
        }
    }
}

// The same 24-point glyph as the browser, including on older SF Symbols releases.
struct BirdBrainGlyph: View {
    var body: some View {
        Image("BirdBrainMark")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: 24, height: 24)
            .offset(y: -1.8) // Center the visible silhouette below the SVG’s top inset.
            .accessibilityHidden(true)
    }
}

@MainActor
private final class BirdBrainCues: ObservableObject {
    let selection = UISelectionFeedbackGenerator()
    let notification = UINotificationFeedbackGenerator()
    let soft = UIImpactFeedbackGenerator(style: .soft)
    let crisp = UIImpactFeedbackGenerator(style: .rigid)
    private var followUp: Task<Void, Never>?

    func cancelPulse() {
        followUp?.cancel()
        followUp = nil
    }

    func primeTouch() {
        soft.prepare()
        crisp.prepare()
    }

    func verdict(_ hit: Bool) {
        cancelPulse()
        if hit {
            soft.impactOccurred(intensity: 0.52)
            crisp.prepare()
        } else {
            soft.impactOccurred(intensity: 0.74)
            soft.prepare()
        }
        followUp = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: hit ? 78_000_000 : 112_000_000)
            guard !Task.isCancelled, let self else { return }
            if hit { self.crisp.impactOccurred(intensity: 0.82) }
            else { self.soft.impactOccurred(intensity: 0.32) }
        }
    }
    private var players: [String: AVAudioPlayer] = [:]

    func prepare() {
        for key in ["note", "retry", "finish"] where players[key] == nil {
            guard let url = Bundle.main.url(forResource: "perch-" + key, withExtension: "wav", subdirectory: "perch"),
                  let player = try? AVAudioPlayer(contentsOf: url) else { continue }
            player.prepareToPlay()
            players[key] = player
        }
    }

    func play(_ key: String) {
        stop()
        prepare()
        players[key]?.play()
    }

    func stop() {
        for player in players.values {
            player.stop()
            player.currentTime = 0
        }
    }
}

private struct BirdBrainStack<Content: View>: View {
    let vertical: Bool
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content
    var body: some View {
        if vertical { VStack(alignment: .leading, spacing: spacing, content: content) }
        else { HStack(spacing: spacing, content: content) }
    }
}

struct MacPerchView: View {
    private enum Page: String { case recap = "Lesson complete", home = "BirdBrain", explore = "Regional & Birdsong", guide = "Field Guide", practice = "Practice", settings = "Settings", progress = "Progress", journal = "From the Canopy" }
    private enum Order: String, CaseIterable { case species = "Species", seen = "Seen", accuracy = "Accuracy" }
    private let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.horizontalSizeClass) private var widthClass
    @FocusState private var photoFocused: Bool
    private var compact: Bool { widthClass == .compact }
    @State private var lesson: PerchLesson?
    @State private var tracks: [String: Int] = [:]
    @State private var atlas: PerchAtlas?
    @State private var selectedDeck: PerchCatalog?
    @State private var listening = false
    @State private var reviewOnly = false
    @State private var earProgress: PerchProgress
    @State private var earStats = false
    @State private var expandPractice = false
    @State private var expandQuests = false
    @State private var expandBadges = false
    @State private var statsSearch = ""
    @State private var statsLimit = 30
    @State private var previewSounds = false
    @State private var studio = false
    @State private var compareTakes = false
    @State private var studioA = ""
    @State private var studioB = ""
    @State private var showSoundHints = false
    @StateObject private var secondAudio = PerchAudio()
    @State private var previewPage = 0
    @State private var fromRegion = false
    @StateObject private var audio = PerchAudio()
    @State private var guideQuery = ""
    @State private var guideGroup = ""
    @State private var guideContinent = ""
    @State private var guideCountry = ""
    @State private var guideFamily = ""
    @State private var guideHabitat = ""
    private var continentName: String {
        let id = locationFilter.region
        if atlas?.continentalLists?[id] != nil { return id }
        guard let country = atlas?.regions.first(where: { $0.id == id })?.country else { return "" }
        return atlas?.continents?.first { $0.value.contains(country) }?.key ?? ""
    }
    @State private var locationQuery = ""
    @State private var showingPick = false
    @State private var guideRank = ""
    @State private var guideBird: PerchCatalog.Bird?
    @State private var guidePhoto = 0
    @State private var justUnlocked = false
    @State private var page: Page = .home
    @State private var returning = false
    @State private var photoStep = 1

    private var screenID: String {
        guideBird?.id ?? post?.slug ?? (page == .practice ? card?.id.uuidString : nil) ?? page.rawValue
    }

    private func openPage(_ destination: Page) {
        if destination == .progress {
            statsSearch = ""
            statsLimit = 30
        }
        returning = destination == .home
        page = destination
    }

    private func slide(_ distance: CGFloat) -> AnyTransition {
        guard !reducedMotion else { return .identity }
        if page == .practice {
            let travel = min(184, abs(distance) * 2.75)
            return .asymmetric(insertion: .opacity.combined(with: .offset(x: travel)),
                               removal: .opacity.combined(with: .offset(x: -travel)))
        }
        return .asymmetric(insertion: .opacity.combined(with: .offset(x: distance)), removal: .opacity)
    }
    @State private var catalog: PerchCatalog?
    @State private var posts: [PerchCatalog.Post] = []
    @State private var post: PerchCatalog.Post?
    @State private var loadFailed = false
    @State private var progress: PerchProgress
    @State private var card: PerchCatalog.Question?
    @State private var upcoming: PerchCatalog.Question?
    @State private var photo = 0
    @State private var coachZoom = 1.0
    @State private var studyMode: PerchCatalog.Mode = .practice
    @State private var zoom = false
    @State private var showContrast = false
    @State private var hintStep = 0
    @State private var confidence = 3
    private var unsure: Bool { confidence == 2 }
    private var confidencePicker: some View {
        Picker("Confidence before answering", selection: $confidence) {
            Text("Unsure").tag(2)
            Text("Good").tag(3)
            Text("Easy").tag(4)
        }.pickerStyle(.segmented).disabled(answer != nil)
    }
    @State private var guideFeature: String?
    @State private var guideHighlights = true
    @State private var findingMark = false
    @State private var markHit: Bool?
    @State private var rewards: [String] = []
    @State private var promoted = false
    @State private var highlights = true
    @State private var feature: String?
    @State private var answer: String?
    @State private var session = PerchProgress.Score()
    @State private var streak = 0
    @State private var streakDay: BirdMissions?
    private var celebrating: Bool { streakDay != nil && (page != .practice || !showingPick) }
    @State private var order: Order = .species
    @State private var ascending = true
    @State private var clearing = false
    private let key: String
    @AppStorage("birdbrain.habitat") private var habitatChoice = "auto"
    @State private var habitats: [String:HabitatEntry] = [:]
    private var habitatID: String {
        habitatChoice == "auto" ? HabitatEntry.automatic(locationFilter.region, continentName) : habitatChoice
    }
    @AppStorage("perch.answerSound") private var soundEnabled = true
    @AppStorage("perch.touchFeedback") private var touchEnabled = true
    @StateObject private var cues = BirdBrainCues()

    private func selectionTick() {
        if touchEnabled { cues.selection.selectionChanged() }
    }

    private func respond(_ correct: Bool) {
        if touchEnabled { cues.verdict(correct) }
        if soundEnabled { cues.play(correct ? "note" : "retry") }
    }

    private var soundControl: some View {
        Button {
            soundEnabled.toggle()
            if !soundEnabled { cues.stop() }
            selectionTick()
        } label: {
            Image(systemName: soundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .foregroundColor(soundEnabled ? PerchPalette.cream : PerchPalette.ivory.opacity(0.65))
                .frame(width: compact ? 44 : 38, height: compact ? 44 : 38)
                .background(PerchPalette.ivory.opacity(0.07), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(MacInteractiveButtonStyle())
        .accessibilityLabel(soundEnabled ? "Mute answer sounds" : "Enable answer sounds")
        .help(soundEnabled ? "Mute answer sounds" : "Enable answer sounds")
    }

    private func fieldClue(_ bird: PerchCatalog.Bird, correct: Bool) -> some View {
        let accent = correct ? PerchPalette.correct : PerchPalette.retry
        return VStack(alignment: .leading, spacing: 6) {
            Label(correct ? "FIELD MARK" : "WHAT TO LOOK FOR", systemImage: "eye.fill")
                .font(.caption.weight(.bold)).foregroundColor(accent)
            Text(bird.cueHeading)
                .perchHeading(24)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(18)
        .background(accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(accent.opacity(0.21)))
    }


    init(identity: String, close: @escaping () -> Void) {
        self.close = close
        let storage = "mac.perch.v1." + identity
        key = storage
        let saved = UserDefaults.standard.data(forKey: storage).flatMap { try? JSONDecoder().decode(PerchProgress.self, from: $0) }
        let heard = UserDefaults.standard.data(forKey: storage + ".audio").flatMap { try? JSONDecoder().decode(PerchProgress.self, from: $0) }
        _earProgress = State(initialValue: heard ?? PerchProgress())
        _progress = State(initialValue: saved ?? PerchProgress())
    }

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: compact ? 10 : 18) {
                navigationBar(narrow: compact || geometry.size.width < 680)
                    .padding(.bottom, compact ? 8 : 12)
                .overlay(Rectangle().fill(PerchPalette.ivory.opacity(0.1)).frame(height: 1), alignment: .bottom)
                .modifier(MacRecentEntrance(delay: 0.04))

                ScrollViewReader { reader in
                    ScrollView {
                        VStack(spacing: 0) {
                            if page == .practice { Color.clear.frame(height: 1).id("practice-top") }
                            if page == .progress {
                                Color.clear.frame(height: 1).id("perch-progress-top")
                            }
                            if let deck = catalog {
                                Group {
                                    switch page {
                                    case .recap: recap(deck)
                                    case .home: home(deck, size: geometry.size)
                                    case .explore: explore(deck, size: geometry.size)
                                    case .practice: practice(selectedDeck ?? deck, size: geometry.size)
                                    case .settings: settings(deck)
                                    case .progress: statistics(deck)
                                    case .journal: journal
                                    case .guide:
                                        if let bird = guideBird { species(bird, size: geometry.size) }
                                        else { guide(deck) }
                                    }
                                }
                                .frame(maxWidth: page == .journal && post != nil ? 800 : .infinity, alignment: .leading)
                                .frame(maxWidth: .infinity)
                                .padding(.horizontal, 6).padding(.vertical, 6).padding(.bottom, 28)
                            } else if loadFailed {
                                Text("BirdBrain study files are unavailable in this build.")
                            } else {
                                ProgressView("Opening BirdBrain…")
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .onChange(of: showingPick) { picking in
                        if page == .practice && !picking && answer != nil {
                            reader.scrollTo("practice-top", anchor: .top)
                        }
                    }
                    .onChange(of: answer) { value in
                        if page == .practice && reducedMotion && value != nil { reader.scrollTo("practice-top", anchor: .top) }
                    }
                    .task(id: earStats) {
                        guard page == .progress else { return }
                        await Task.yield()
                        guard !Task.isCancelled else { return }
                        reader.scrollTo("perch-progress-top", anchor: .top)
                    }
                }
                .id(screenID)
                .transition(slide((returning ? -1 : 1) * min(64, geometry.size.width * 0.09)))
                .animation(reducedMotion ? nil : (page == .practice ? .easeInOut(duration: 0.4) : .easeOut(duration: 0.26)), value: screenID)
                .clipped()
            }
            .padding(.top, compact ? 6 : geometry.size.height < 750 ? 12 : 24)
            .padding(.horizontal, min(76, max(16, geometry.size.width * 0.038)))
            .frame(maxWidth: 1680)
            .frame(maxWidth: .infinity)
        }
        .background {
            PerchWoodland(home: page == .home, habitat: habitatID, entry: habitats[habitatID])
                .ignoresSafeArea()
        }
        .disabled(celebrating)
        .accessibilityHidden(celebrating)
        .overlay {
            if celebrating, let report = streakDay {
                BrainStreakCelebration(report: report) {
                    withAnimation(reducedMotion ? nil : .easeOut(duration: 0.22)) { streakDay = nil }
                }
                .transition(.opacity)
                .onAppear { audio.stop() }
            }
        }
        .task { habitats = await HabitatStore.shared.index() }
        .foregroundStyle(PerchPalette.ivory)
        .environment(\.colorScheme, .dark)
        .accentColor(PerchPalette.cream)
        .buttonStyle(PerchButtonStyle())
        .onDisappear { audio.stop(); cues.stop(); cues.cancelPulse() }
        .onChange(of: touchEnabled) { enabled in if !enabled { cues.cancelPulse() } }
        .onChange(of: page) { destination in
            cues.cancelPulse()
            if destination != .practice { streakDay = nil }
            if destination == .recap {
                if soundEnabled { cues.play("finish") }
                if touchEnabled { cues.notification.notificationOccurred(.success) }
            } else { selectionTick() }
        }
        .onChange(of: soundEnabled) { enabled in
            if enabled { cues.prepare() } else { cues.stop() }
        }
        .onChange(of: previewPage) { _ in selectionTick() }
        .onChange(of: previewSounds) { _ in selectionTick() }
        .onChange(of: card?.id) { _ in
            if touchEnabled { cues.primeTouch() }
            if soundEnabled { cues.prepare() }
        }
        .onChange(of: photo) { [previousCard = card?.id] _ in
            if previousCard == card?.id { selectionTick() }
        }
        .onChange(of: guidePhoto) {
            findingMark = false
            markHit = nil
            if guideBird != nil { selectionTick() }
        }
        .onChange(of: guideFeature) { markHit = nil; findingMark = false }
        .onChange(of: guideBird?.id) { markHit = nil; findingMark = false }
        .onChange(of: locationFilter.region) { _ in selectionTick() }
        .task(id: page == .home) {
            guard page == .home else { return }
            if let local = try? await BirdBrainUpdates.shared.local() {
                await displayLibrary(local)
            } else {
                loadFailed = true
            }
            // Checking the small release pointer never delays the first screen.
            if let update = try? await BirdBrainUpdates.shared.refresh() {
                await displayLibrary(update)
            }
        }
    }

    @MainActor private func displayLibrary(_ library: BirdBrainLibrary) async {
        guard !Task.isCancelled, page == .home else { return }
        await PerchMedia.shared.register(library.media)
        guard !Task.isCancelled, page == .home else { return }
        atlas = library.atlas.playableAtlas()
        catalog = library.catalog
        posts = library.posts.sorted { $0.date > $1.date }
        loadFailed = false
    }

    private func navigateBack() {
        returning = true
        audio.stop()
        if guideBird != nil {
            guideBird = nil
            if fromRegion { page = .explore }
        } else if post != nil { post = nil }
        else {
            page = selectedDeck == nil || reviewOnly ? .home : .explore
            reviewOnly = false
            selectedDeck = nil
            listening = false
        }
    }

    private func navigationBar(narrow: Bool) -> some View {
        let home = page == .home
        let title = narrow && page == .explore ? "Atlas" : page.rawValue
        return HStack(spacing: narrow ? 9 : 14) {
            if home {
                BirdBrainGlyph()
                    .foregroundColor(PerchPalette.cream)
                    .padding(10).background(PerchPalette.cream.opacity(0.11), in: Circle())
            } else {
                Button(action: navigateBack) {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left").font(.system(size: 14, weight: .semibold))
                        if !narrow { Text(returnLabel).font(.custom(CWorldFonts.poppins(.semibold), size: 13)) }
                    }
                    .foregroundStyle(PerchPalette.cream)
                    .padding(.horizontal, narrow ? 0 : 15)
                    .frame(minWidth: 44, minHeight: narrow ? 44 : 38)
                    .background(PerchPalette.cream.opacity(0.10), in: Capsule())
                    .contentShape(Capsule())
                }
                .help("Back to " + returnLabel).accessibilityLabel("Back to " + returnLabel)
                .keyboardShortcut(.cancelAction)
                if !narrow { Capsule().fill(PerchPalette.ivory.opacity(0.18)).frame(width: 1, height: 20) }
            }
            Text(title).lineLimit(1).minimumScaleFactor(0.78)
                .font(.custom(CWorldFonts.poppins(.semibold), size: narrow ? 17 : 20))
                .accessibilityAddTraits(.isHeader)
                .id(title).transition(.opacity)
            Spacer(minLength: 0)
            soundControl
            if home {
                Button(action: close) {
                    HStack(spacing: 7) {
                        Image(systemName: narrow ? "xmark" : "arrow.left")
                        if !narrow { Text("Library") }
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, narrow ? 0 : 16).frame(minWidth: 44, minHeight: narrow ? 44 : 38)
                    .background(PerchPalette.ivory.opacity(0.09), in: Capsule())
                    .contentShape(Capsule())
                }
                .help("Back to Library").accessibilityLabel("Back to Library")
                .accessibilityIdentifier("mac.perch.back")
                .keyboardShortcut(.cancelAction)
            }
        }
        .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.035, pressedScale: 0.95))
        .animation(reducedMotion ? nil : .easeOut(duration: 0.18), value: title)
    }

    private var returnLabel: String {
        if guideBird != nil { return fromRegion ? "Regional study" : "Field Guide" }
        if post != nil { return "All Posts" }
        return selectedDeck == nil || reviewOnly ? "BirdBrain Home" : "Regional study"
    }

    private func save() {
        if let data = try? JSONEncoder().encode(earProgress) { UserDefaults.standard.set(data, forKey: key + ".audio") }
        if let data = try? JSONEncoder().encode(progress) { UserDefaults.standard.set(data, forKey: key) }
    }

    private var locationFilter: PerchAtlas.Filter { progress.localFilter ?? .init() }

    private func localSetting<T>(_ path: WritableKeyPath<PerchAtlas.Filter, T>) -> Binding<T> {
        Binding(get: { locationFilter[keyPath: path] }, set: { value in
            var updated = locationFilter
            updated[keyPath: path] = value
            previewPage = 0
            progress.localFilter = updated
            save()
        })
    }

    @ViewBuilder private func explore(_ deck: PerchCatalog, size: CGSize) -> some View {
        if let atlas = atlas {
            let filter = locationFilter
            let region = atlas.regions.first { $0.id == filter.region }
            let nearby = atlas.selection(deck, filter: filter, byEar: false)
            let sounds = atlas.selection(deck, filter: filter, byEar: true)
            VStack(alignment: .leading, spacing: 20) {
                let globe = PerchGlobe(atlas: atlas, progress: previewSounds ? earProgress : progress, filter: filter, region: localSetting(\.region), mapHeight: compact ? min(350, size.width - 64) : min(680, max(310, size.height * 0.54)))
                let controls = regionalControls(atlas, filter: filter, region: region, nearby: nearby, sounds: sounds)
                if studio, sounds.birds.count >= 2 {
                    songStudio(sounds.birds, atlas: atlas, vertical: size.width < 850)
                        .onDisappear { secondAudio.stop(); audio.stop() }
                } else if size.width >= 1200 {
                    HStack(alignment: .top, spacing: 20) {
                        globe
                        controls.frame(width: min(445, size.width * 0.33))
                    }
                } else {
                    globe
                    controls
                }
                regionalResults(previewSounds ? sounds : nearby)
                    .onChange(of: previewSounds) { _ in previewPage = 0 }
            }
        } else {
            Text("Regional study files are unavailable in this build.")
        }
    }

    private func regionalResults(_ preview: PerchCatalog) -> some View {
        let total = preview.birds.count
        let page = PerchResultsPage(total: total, requested: previewPage)
        return VStack(alignment: .leading, spacing: 14) {
            BirdBrainStack(vertical: compact, spacing: 10) {
                Picker("Preview study list", selection: $previewSounds) {
                    Text("Photos").tag(false)
                    Text("Recordings").tag(true)
                }.pickerStyle(.segmented).frame(maxWidth: 300)
                if total > 0 {
                    Text("\(page.range.lowerBound + 1)–\(page.range.upperBound) of \(total)")
                        .font(.subheadline).foregroundColor(PerchPalette.cream)
                }
                Spacer()
                if page.count > 1 {
                    pageControls(page)
                }
            }
            .monospacedDigit()
            if total == 0 {
                Text("No matching birds. Try a different habitat or choose the full catalog.")
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 185), spacing: 14)], spacing: 14) {
                    ForEach(page.range, id: \.self) { i in
                        birdTile(preview.birds[i])
                            .modifier(MacRecentEntrance(delay: Double(i - page.range.lowerBound) * 0.032))
                    }
                }
                .id(preview.birds[page.range].map(\.id))
            }
        }
    }

    private func pageControls(_ page: PerchResultsPage) -> some View {
        HStack(spacing: 10) {
            Button { previewPage = page.index - 1 } label: { Image(systemName: "chevron.left") }
                .disabled(page.index == 0).accessibilityLabel("Previous results")
            Menu("Page \(page.index + 1) of \(page.count)") {
                ForEach(0..<page.count, id: \.self) { index in
                    Button("Page \(index + 1)") { previewPage = index }
                }
            }
            Button { previewPage = page.index + 1 } label: { Image(systemName: "chevron.right") }
                .disabled(page.index + 1 == page.count).accessibilityLabel("Next results")
        }
        .buttonStyle(PerchButtonStyle(compact: true))
    }

    private func placeSearch(_ atlas: PerchAtlas) -> some View {
        VStack(alignment: .leading) {
            Menu(continentName.isEmpty ? "All continents" : continentName) {
                Button("All continents") {
                    localSetting(\.region).wrappedValue = ""
                }
                ForEach((atlas.continents ?? [:]).keys.sorted(), id: \.self) { name in
                    let pending = atlas.continents?[name]?.isEmpty != false
                    Button(pending ? name + " · Coming soon" : name) {
                        localSetting(\.region).wrappedValue = name
                    }.disabled(pending)
                }
            }
            TextField("Find a country or state", text: $locationQuery).textFieldStyle(.roundedBorder)
            if !locationQuery.isEmpty {
                let matches = atlas.regions.filter { $0.name.localizedCaseInsensitiveContains(locationQuery) }
                if matches.isEmpty { Text("No available locations") }
                ForEach(matches.prefix(5)) { place in
                    Button(place.name) {
                        localSetting(\.region).wrappedValue = place.id
                        locationQuery = ""
                    }
                }
            }
        }
    }

    private func regionalMastery(_ atlas: PerchAtlas, filter: PerchAtlas.Filter, deck: PerchCatalog) -> some View {
        let history = previewSounds ? earProgress : progress
        let mastered = deck.birds.filter { history.mastery($0.id) == .mastered }.count
        let unseen = deck.birds.filter { history.mastery($0.id) == .unseen }.count
        let total = deck.birds.count
        let additions = atlas.seasonalAdditions(deck, filter: filter)
        let picks = atlas.recommendations(deck, filter: filter, history: history)
        return VStack(alignment: .leading, spacing: 7) {
            Text("\(Int((100 * Double(mastered) / Double(max(1,total))).rounded()))% mastered " + (previewSounds ? "by ear" : "by sight")).bold()
            ProgressView(value: Double(mastered), total: Double(max(1,total))).tint(PerchPalette.gold)
            Text("\(mastered) mastered · \(total-mastered-unseen) developing · \(unseen) unseen").font(.footnote)
            if !picks.isEmpty {
                Text("New for you · " + picks.map(\.name).joined(separator: " · "))
                    .font(.footnote).foregroundColor(PerchPalette.cream).fixedSize(horizontal: false, vertical: true)
            }
            if let additions, !additions.birds.isEmpty {
                Text("\(additions.birds.count) new to the list since the previous season").bold()
                if additions.birds.count > 1 {
                    Button(previewSounds ? "Practice additions by ear" : "Practice additions by sight") {
                        startSelection(additions, byEar: previewSounds)
                    }.buttonStyle(PerchButtonStyle(compact: true))
                }
            }
        }
    }

    private func regionalControls(_ atlas: PerchAtlas, filter: PerchAtlas.Filter,
                                  region: PerchAtlas.Region?, nearby: PerchCatalog,
                                  sounds: PerchCatalog) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            placeSearch(atlas)
            Label(region?.name ?? (continentName.isEmpty ? "Regional study" : continentName), systemImage: "leaf.fill")
                .perchHeading(28)
            Text("Practice starts with common birds and adapts as you learn.")
                .fixedSize(horizontal: false, vertical: true).foregroundColor(PerchPalette.ivory.opacity(0.78))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 185), spacing: 12)], spacing: 12) {
                Picker("Country", selection: Binding(get: { region?.country ?? "" }, set: { localSetting(\.region).wrappedValue = $0.isEmpty ? continentName : $0 })) {
                    Text("All countries").tag("")
                    ForEach(atlas.countries) { item in
                        if continentName.isEmpty || atlas.continents?[continentName]?.contains(item.id) == true {
                            Text(item.name).tag(item.id)
                        }
                    }
                }
                if let region = region, atlas.regions.contains(where: { $0.country == region.country && $0.id != region.country }) {
                    Picker("Region", selection: localSetting(\.region)) {
                        Text("All regions").tag(region.country)
                        ForEach(atlas.regions.filter { $0.country == region.country && $0.id != region.country }) { item in
                            Text(item.name).tag(item.id)
                        }
                    }
                }
                Picker("Season", selection: localSetting(\.period)) {
                    Text("Current season").tag(0)
                    Text(["South America", "Africa", "Oceania"].contains(continentName) ? "Mar–May" : "Spring · Mar–May").tag(3)
                    Text(["South America", "Africa", "Oceania"].contains(continentName) ? "Jun–Aug" : "Summer · Jun–Aug").tag(6)
                    Text(["South America", "Africa", "Oceania"].contains(continentName) ? "Sep–Nov" : "Fall · Sep–Nov").tag(9)
                    Text(["South America", "Africa", "Oceania"].contains(continentName) ? "Dec–Feb" : "Winter · Dec–Feb").tag(12)
                }
                Picker("Habitat", selection: localSetting(\.habitat)) {
                    Text("All habitats").tag("")
                    ForEach(Set(atlas.habitats.values.flatMap { $0 }).sorted(), id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
            }.pickerStyle(.menu).labelsHidden()
            HStack {
                Button("By sight · \(nearby.birds.count)") { startSelection(nearby, byEar: false) }
                    .buttonStyle(PerchButtonStyle(prominent: true)).disabled(nearby.birds.count < 2)
                Button { startSelection(sounds, byEar: true) } label: {
                    Label("By ear · \(sounds.birds.count)", systemImage: "waveform")
                }.disabled(sounds.birds.count < 2)
            }
            Button { selectionTick(); audio.stop(); studio = true } label: {
                Label("Birdsong Studio", systemImage: "waveform")
            }.disabled(sounds.birds.count < 2)
            HStack {
                Button("Reset filters") { previewPage = 0; progress.localFilter = nil; save() }
            }
            regionalMastery(atlas, filter: filter, deck: previewSounds ? sounds : nearby)
            if nearby.birds.count < 2 {
                Text("Choose a wider area or habitat to find at least two birds.").foregroundColor(PerchPalette.cream)
            } else if sounds.birds.count < 2 {
                Text("Listening practice needs two recordings. Try all habitats or the full catalog.").foregroundColor(PerchPalette.cream)
            }
            Divider()
            if let region = region {
                let labels = ["South America", "Africa", "Oceania"].contains(continentName) ? [3: "Mar–May", 6: "Jun–Aug", 9: "Sep–Nov", 12: "Dec–Feb"] : [3: "Spring", 6: "Summer", 9: "Fall", 12: "Winter"]
                let period = labels[filter.month(at: Date())] ?? ""
                Text(period + " sightings").font(.headline).foregroundColor(PerchPalette.cream)
                Text("Historical iNaturalist observations vary with observer activity. Habitat categories are approximate.").font(.footnote)
                Link("View observations on iNaturalist", destination: URL(string: "https://www.inaturalist.org/observations?place_id=\(region.place)&taxon_id=3&quality_grade=research")!)
                    .foregroundColor(PerchPalette.cream)
            } else {
                Text(continentName.isEmpty ? "Full catalog · Select a region for a seasonal study list." : continentName + " · Seasonal study list").font(.headline)
            }
        }.padding(22).perchGlass()
    }

    private func showPracticeGlobe() {
        audio.stop()
        selectedDeck = nil
        listening = false
        openPage(.explore)
    }

    private func beginPractice(_ deck: PerchCatalog) {
        let filter = locationFilter
        guard !filter.region.isEmpty || !filter.habitat.isEmpty, let atlas = atlas else { start(deck); return }
        let nearby = atlas.selection(deck, filter: filter, byEar: false)
        guard nearby.birds.count >= 2 else { showPracticeGlobe(); return }
        startSelection(nearby, byEar: false)
    }

    @ViewBuilder private func practiceRegion(inSession: Bool) -> some View {
        if let atlas = atlas, let deck = catalog {
            let current = inSession && selectedDeck == nil ? "" : locationFilter.region
            Menu {
                Button("Choose on globe…", action: showPracticeGlobe)
                Divider()
                regionChoice("All regions", id: "", current: current, deck: deck, restart: inSession)
                ForEach((atlas.continentalLists ?? [:]).keys.sorted(), id: \.self) { name in
                    regionChoice(name, id: name, current: current, deck: deck, restart: inSession)
                }
                Divider()
                ForEach(atlas.regions.filter { !$0.id.hasPrefix("US-") }) { item in
                    regionChoice(item.name, id: item.id, current: current, deck: deck, restart: inSession)
                }
                Menu("US states & DC") {
                    ForEach(atlas.regions.filter { $0.id.hasPrefix("US-") }) { item in
                        regionChoice(item.name, id: item.id, current: current, deck: deck, restart: inSession)
                    }
                }
            } label: {
                Label(atlas.regions.first { $0.id == current }?.name ?? (atlas.continentalLists?[current] != nil ? current : "All regions"), systemImage: "mappin.and.ellipse")
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
            .tint(PerchPalette.cream)
            .help(inSession ? "Change region and start a new round" : "Choose a practice region")
        }
    }

    private func regionChoice(_ name: String, id: String, current: String, deck: PerchCatalog, restart: Bool) -> some View {
        Button {
            guard id != current else { return }
            var filter = locationFilter
            filter.region = id
            filter.habitat = ""
            previewPage = 0
            progress.localFilter = filter
            save()
            if restart { beginPractice(deck) }
        } label: {
            if current == id { Label(name, systemImage: "checkmark") }
            else { Text(name) }
        }
    }

    private func startSelection(_ deck: PerchCatalog, byEar: Bool, reviewing: Bool = false) {
        reviewOnly = reviewing
        audio.stop()
        listening = byEar
        selectedDeck = deck
        start(deck, selection: true)
    }

    private var activeRecord: PerchProgress { listening ? earProgress : progress }

    private struct EarCheck: View {
        let first, other: PerchAtlas.Focus
        let respond: (Bool) -> Void
        @State private var choice: String?
        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                if let drill = first.drill(other) {
                    if let choice {
                        Text((choice == "reveal" ? "Answer" : choice == drill.answer ? "Correct" : "Listen again") + " · " + drill.answer).bold()
                        Text(first.compare(other))
                        Button("Try again") { self.choice = nil }
                    } else {
                        Text(drill.prompt).bold()
                        Text("Loop both highlights. Follow the brightest band for pitch and the pauses for rhythm.").font(.caption)
                        HStack {
                            ForEach(["A", "B"], id: \.self) { letter in
                                Button(letter) {
                                    choice = letter
                                    respond(letter == drill.answer)
                                }
                            }
                            Button("Show comparison") { choice = "reveal" }
                        }
                    }
                } else { Text(first.compare(other)) }
            }.foregroundColor(PerchPalette.cream)
        }
    }

    private func songStudio(_ pool: [PerchCatalog.Bird], atlas: PerchAtlas, vertical: Bool) -> some View {
        let a = pool.first { $0.id == studioA } ?? pool[0]
        let rival = pool.first { $0.id == studioB && $0.id != a.id } ??
            atlas.comparison(for: a, in: pool, progress: earProgress) ?? (pool[0].id == a.id ? pool[1] : pool[0])
        let takes = compareTakes && atlas.tracks(a.id).count > 1
        let b = takes ? a : rival
        let sorted = pool.sorted { $0.name < $1.name }
        func focus(_ bird: PerchCatalog.Bird) -> PerchAtlas.Focus? {
            atlas.tracks(bird.id).first { ($0.file ?? bird.id) == clipID(bird.id) }?.focus
        }
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Birdsong Studio").perchHeading(26)
                Spacer()
                Button("Close studio") { selectionTick(); studio = false }
            }
            if atlas.tracks(a.id).count > 1 {
                Button(takes ? "Compare two species" : "Compare two recordings of A") {
                    selectionTick()
                    audio.stop()
                    secondAudio.stop()
                    compareTakes.toggle()
                }
            }
            if let first = takes ? atlas.tracks(a.id)[0].focus : focus(a),
               let other = takes ? atlas.tracks(b.id)[1].focus : focus(b) {
                EarCheck(first: first, other: other, respond: respond)
                    .id([a.id, b.id, clipID(a.id), clipID(b.id), String(takes)])
            }
            BirdBrainStack(vertical: vertical, spacing: 16) {
                studioTrack(a, excluding: b, birds: sorted, second: false)
                studioTrack(b, excluding: a, birds: sorted, second: true)
            }
            Text("Changing A suggests a comparison based on past mix-ups and recording similarity. Background sounds can affect the match.").font(.caption)
        }.padding(16).perchGlass()
    }

    private func studioTrack(_ bird: PerchCatalog.Bird, excluding other: PerchCatalog.Bird,
                             birds: [PerchCatalog.Bird], second: Bool) -> some View {
        let player = second ? secondAudio : audio
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(second ? "B" : "A").bold()
                if bird.id == other.id { Text(bird.name).bold() }
                else {
                Picker("Species", selection: Binding(get: { bird.id }, set: { id in
                    player.stop()
                    selectionTick()
                    studioA = second ? other.id : id
                    studioB = second ? id : ""
                    if !second { secondAudio.stop() }
                })) {
                    ForEach(birds) { option in
                        if option.id != other.id { Text(option.name + ((atlas?.tracks(option.id).count ?? 0) > 1 ? " · 2 clips" : "")).tag(option.id) }
                    }
                }.pickerStyle(.menu).labelsHidden()
            }
            }
            soundButton(bird, studioSide: second, fixed: bird.id == other.id)
            if let error = player.error { Text(error).font(.caption) }
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading).perchGlass()
    }

    private func soundButton(_ bird: PerchCatalog.Bird, blind: Bool = false, studioSide: Bool? = nil, fixed: Bool = false) -> some View {
        let audio = studioSide == true ? secondAudio : self.audio
        let beforePlay: () -> Void = {
            if let second = studioSide { (second ? self.audio : secondAudio).yieldPlayback() }
        }
        let mastery = earProgress.reviews?[bird.id]?.level ?? 0
        let aid = blind ? (mastery >= 4 ? 2 : mastery >= 2 ? 1 : 0) : 0
        let level = showSoundHints ? 0 : aid
        let choices = atlas?.tracks(bird.id) ?? []
        let index = min(fixed ? (studioSide == true ? 1 : 0) : (tracks[bird.id] ?? 0), max(0, choices.count - 1))
        let clip = choices.indices.contains(index) ? (choices[index].file ?? bird.id) : bird.id
        let active = audio.current == clip
        let running = active && audio.playing
        return VStack(alignment: .leading, spacing: 10) {
            RecordingMeter(audio: audio, clip: clip, large: blind, level: level)
            if aid > 0 {
                Button(showSoundHints ? "Hide visual hints" : "Show visual hints") {
                    selectionTick()
                    showSoundHints.toggle()
                }
            }
            HStack {
                Button { beforePlay(); audio.toggle(clip) } label: {
                    Label(audio.loading == clip ? "Loading…" : running ? "Pause" : active && audio.finished ? "Replay" : active && audio.position > 0 ? "Resume" : "Play recording",
                          systemImage: running ? "pause.fill" : "play.fill")
                }.buttonStyle(PerchButtonStyle(prominent: blind))
                Button { beforePlay(); audio.toggle(clip, restart: true) } label: {
                    Image(systemName: "arrow.counterclockwise")
                }.accessibilityLabel("Replay from start")
            }.disabled(audio.loading == clip)
            if active {
                SongControls(player: audio, focus: level == 0 && choices.indices.contains(index) ? choices[index].focus : nil,
                             beforePlay: beforePlay, tick: selectionTick)
            }
            if !blind, !choices.isEmpty {
                let recording = choices[index]
                if let place = recording.region { Text((recording.kind ?? "Recording") + " · " + place).font(.caption.bold()) }
                if choices.count > 1 && !fixed {
                    Picker("Listen again", selection: Binding(get: { index }, set: {
                        audio.stop()
                        tracks[bird.id] = $0
                    })) {
                        ForEach(choices.indices, id: \.self) { n in
                            Text((choices[n].kind ?? "Recording") + " · " + String(n + 1)).tag(n)
                        }
                    }.pickerStyle(.segmented)
                }
                HStack {
                    Link(recording.artist + " · " + recording.title, destination: recording.source).lineLimit(2).help(recording.title)
                    Link(recording.license, destination: recording.terms)
                }.font(.caption).foregroundColor(PerchPalette.cream)
                Text((recording.source.host == "commons.wikimedia.org" ? "Wikimedia Commons" : "iNaturalist") +
                     " · Up to 20 seconds, volume adjusted and converted to mono AAC. Same license as the original.")
                    .font(.caption).foregroundColor(PerchPalette.ivory.opacity(0.7)).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func listeningCard(_ question: PerchCatalog.Question) -> some View {
        let level = earProgress.reviews?[question.bird.id]?.level ?? 0
        return VStack(spacing: 16) {
            Text(level >= 4 ? "Ear only · Listen for the shape of each phrase." : level >= 2 ? "Rhythm · Follow the pulses by ear." : "Guided · Follow the pitch and gaps.").font(.headline)
            soundButton(question.bird, blind: true).frame(maxWidth: 440)
            if let error = audio.error {
                Text(error)
                Button("Skip recording") { lesson?.skipped.insert(question.bird.id)
                    if let deck = selectedDeck ?? catalog { next(deck) } }
            }
        }.padding(26).frame(maxWidth: .infinity)
            .perchGlass()
    }

    private func clipID(_ id: String) -> String {
        let options = atlas?.tracks(id) ?? []
        let n = tracks[id] ?? 0
        return options.indices.contains(n) ? options[n].file ?? id : id
    }

    @ViewBuilder private func credit(_ photo: PerchCatalog.Bird.Photo, reveal: Bool = true) -> some View {
        let text = [reveal ? photo.variantLabel : nil, photo.photographer].compactMap { $0 }.joined(separator: " · ")
        if let url = photo.source {
            Link(text + " · WebP", destination: url)
        } else {
            Text(text)
        }
    }

    private func beginLesson(_ deck: PerchCatalog) {
        let regional = !locationFilter.region.isEmpty || !locationFilter.habitat.isEmpty
        let source = regional ? atlas?.selection(deck, filter: locationFilter, byEar: false) ?? deck : deck
        guard Set(source.birds.map { FieldGuide.taxon($0.id) }).count >= 2 else { showPracticeGlobe(); return }
        let filtered = source.birds.filter { regional || progress.groups.isEmpty || progress.groups.contains($0.groupId) }
        let pool = Set(filtered.map { FieldGuide.taxon($0.id) }).count >= 2 ? filtered : source.birds
        let photos = PerchCatalog(birds: pool, groups: deck.groups)
        let sounds = PerchCatalog(birds: pool.filter { atlas?.recordings[$0.id] != nil }, groups: deck.groups)
        start(deck, daily: PerchLesson(length: progress.lessonLength ?? 10, photos: photos, sounds: sounds, regional: !locationFilter.region.isEmpty))
    }

    private func dailyLesson(_ deck: PerchCatalog) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").foregroundColor(PerchPalette.gold)
                Text("Your daily lesson").font(.headline)
            }
            Text("New birds, familiar faces and birdsong when available.")
                .font(.subheadline).foregroundColor(PerchPalette.ivory.opacity(0.84))
                .fixedSize(horizontal: false, vertical: true)
            BirdBrainStack(vertical: compact, spacing: 8) {
                Picker("Questions", selection: Binding(get: { progress.lessonLength ?? 10 }, set: {
                    progress.lessonLength = $0
                    save()
                })) {
                    ForEach([10, 15, 20], id: \.self) { n in Text(String(n)).tag(n) }
                }.pickerStyle(.segmented).frame(maxWidth: 220)
                if !compact { Spacer() }
                Button("Start lesson →") { beginLesson(deck) }
                    .buttonStyle(PerchButtonStyle(prominent: true, compact: true))
            }
        }.padding(18).perchGlass()
    }

    @ViewBuilder private func recap(_ deck: PerchCatalog) -> some View {
        if let lesson = lesson {
            let lookup = Dictionary(uniqueKeysWithValues: deck.birds.map { ($0.id, $0.name) })
            let review = lesson.results.filter { !$0.hit || $0.unsure }
            VStack(alignment: .leading, spacing: 16) {
                Text("\(session.correct) of \(lesson.length) correct").perchHeading(34)
                if !lesson.challenges.isEmpty {
                    ForEach(ChallengeStage.allCases, id: \.self) { stage in
                        let count = zip(lesson.challenges, lesson.results).filter { $0.0.challenge == stage && $0.1.hit }.count
                        Text(stage.rawValue + " · " + String(count) + " / 3")
                    }
                    Text("Challenge scores are separate from your review schedule.").font(.footnote)
                }
                ForEach([false, true], id: \.self) { ear in
                    let rows = lesson.results.filter { $0.heard == ear }
                    if !rows.isEmpty {
                        Text((ear ? "By ear" : "By sight") + " · \(rows.filter { $0.hit }.count) / \(rows.count)")
                        ProgressView(value: Double(rows.filter { $0.hit }.count), total: Double(rows.count)).tint(PerchPalette.gold)
                    }
                }
                let gains = lesson.results.filter { $0.improved }.map { $0.bird.name }
                if !gains.isEmpty { Text("Moved up · " + gains.joined(separator: ", ")).foregroundColor(PerchPalette.cream) }
                Text(review.isEmpty ? (lesson.challenges.isEmpty ? "All clear for today" : "Perfect round") : "Worth revisiting").perchHeading(24)
                ForEach(review.indices, id: \.self) { i in
                    let row = review[i]
                    VStack(alignment: .leading, spacing: 6) {
                        Label(row.bird.name, systemImage: row.heard ? "waveform" : "eye").font(.headline)
                        Text(row.hit ? "Marked unsure" : "You chose " + (lookup[row.choice] ?? row.choice))
                        let question = lesson.challenges.first { $0.bird.id == row.bird.id }
                        let clue = question?.challenge == .silhouette ? question?.photos.first?.outlineHint : question?.photos.first?.primaryMark?.note
                        Text(clue ?? row.bird.cueHeading).foregroundColor(PerchPalette.cream)
                        if row.heard { soundButton(row.bird) }
                    }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        .perchCard()
                }
                Button(lesson.challenges.isEmpty ? "Another lesson" : "Another challenge") {
                    if lesson.challenges.isEmpty { beginLesson(deck) } else { beginChallenge(deck) }
                }.buttonStyle(PerchButtonStyle(prominent: true))
            }
        }
    }

    private func beginChallenge(_ deck: PerchCatalog) {
        guard let round = PerchLesson.challenge(deck) else { return }
        start(deck, daily: round)
    }

    private func home(_ deck: PerchCatalog, size: CGSize) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            // Keep the feeding surface clear in the initial scroll position.
            HStack(alignment: .top, spacing: 20) {
                cover(deck, size: size)
                if size.width >= 1080 {
                    dailyLesson(deck).frame(width: min(500, size.width * 0.37))
                        .modifier(MacRecentEntrance(delay: 0.16))
                }
            }
            .frame(minHeight: max(215, size.height * 0.80 - 116), alignment: .top)
            if size.width < 1080 { dailyLesson(deck) }
            homeTools(deck, size: size)
                .padding(14)
                .perchGlass()
        }
    }

    private func cover(_ deck: PerchCatalog, size: CGSize) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Learn to identify\nbirds by sight.")
                .font(.custom("BirdBrainDisplay-Black", size: min(57, max(32, size.width * 0.037))))
                .tracking(0).lineLimit(2).minimumScaleFactor(0.72)
                .shadow(color: .black.opacity(0.36), radius: 8, y: 2)
            Text("\(deck.birds.count) species   ·   \(deck.groups.count) groups")
                .font(.subheadline.weight(.medium))
                .foregroundColor(PerchPalette.ivory.opacity(0.84))
            BirdBrainStack(vertical: compact, spacing: 12) {
                Button { beginPractice(deck) } label: {
                    Label("Start Practicing", systemImage: "play.fill")
                }.buttonStyle(PerchButtonStyle(prominent: true))
                Button(action: showPracticeGlobe) {
                    Label("Explore the globe", systemImage: "globe.americas.fill")
                        .foregroundColor(PerchPalette.cream)
                }
                .background(PerchPalette.gold.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(PerchPalette.gold.opacity(0.6)).allowsHitTesting(false))
                .help("Choose a region, season and habitat for photos and birdsong")
                .accessibilityIdentifier("mac.perch.globe")
                practiceRegion(inSession: false)
            }
        }
        .padding(.top, size.height < 750 ? 0 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(MacRecentEntrance(delay: 0.09))
    }

    private func homeTools(_ deck: PerchCatalog, size: CGSize) -> some View {
        let shortcuts = LazyVGrid(columns: [GridItem(.adaptive(minimum: 166), spacing: 8)], spacing: 8) {
                Button { beginChallenge(deck) } label: {
                    Label("ID challenge · 9 birds", systemImage: "viewfinder")
                }
                Button { start(deck, mode: .lookalikes) } label: {
                    Label("Lookalikes", systemImage: "rectangle.split.2x1")
                }.help("Practice \(FieldGuide.pairs.count) guided pairs across all groups")
                let personal = deck.personalPairs(progress)
                if !personal.isEmpty {
                    Button("My lookalikes · \(personal.count)") { start(deck, mode: .personal) }
                        .help("Compare birds you’ve mixed up at least twice")
                }
                if progress.confusions?.isEmpty == false {
                    Button("My mistakes") { start(deck, mode: .mistakes) }
                }
        }
        .buttonStyle(PerchButtonStyle(compact: true))
        .modifier(MacRecentEntrance(delay: 0.42))

        return VStack(alignment: .leading, spacing: 12) {
            TimelineView(.periodic(from: Date(), by: 60)) { time in
                missions(deck, now: time.date, showBadges: false)
            }
            TimelineView(.periodic(from: Date(), by: 60)) { time in
                let choices = deck.candidates(progress, mode: .practice)
                let count = progress.count
                let due = choices.filter { progress.isDue($0.id, now: time.date, count: count) }.count
                let sounds = earProgress.scores.isEmpty ? [] : deck.birds.filter { atlas?.recordings[$0.id] != nil }
                let audioCount = earProgress.count
                let byEar = sounds.filter { earProgress.isDue($0.id, now: time.date, count: audioCount) }.count
                BirdBrainStack(vertical: compact, spacing: 8) {
                    if due > 0 && choices.count > 1 {
                        Button("Review \(due) by sight") {
                            startSelection(PerchCatalog(birds: choices, groups: deck.groups), byEar: false, reviewing: true)
                        }
                    }
                    if byEar > 0 && sounds.count > 1 {
                        Button("Review \(byEar) by ear") {
                            startSelection(PerchCatalog(birds: sounds, groups: deck.groups), byEar: true, reviewing: true)
                        }
                    }
                }.buttonStyle(PerchButtonStyle(compact: true))
            }
            foldButton("More practice", detail: "", expanded: $expandPractice)
            if expandPractice {
                shortcuts
                milestones(deck)
            }
            Divider()
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: size.width >= 930 ? 4 : 2), spacing: 10) {
                tile(.guide, icon: "leaf.fill", subtitle: "\(deck.birds.filter { progress.unlocked($0.id) }.count) of \(deck.birds.count) in color", delay: 0.43)
                tile(.progress, icon: "chart.bar.fill", subtitle: "\(progress.scores.count) of \(deck.birds.count) studied", delay: 0.45)
                tile(.settings, icon: "slider.horizontal.3", subtitle: progress.groups.isEmpty ? "All groups" : "\(progress.groups.count) selected", delay: 0.51)
                tile(.journal, icon: "book.fill", subtitle: "\(posts.count) field notes", delay: 0.57)
            }
            Text("Photography courtesy of NABirds and iNaturalist contributors")
                .font(.custom(CWorldFonts.poppins(), size: 12)).foregroundStyle(PerchPalette.ivory.opacity(0.62))
                .modifier(MacRecentEntrance(delay: 0.62))
        }
    }

    private func collectionBadge(_ id: String) -> some View {
        let rank = (page == .explore && previewSounds ? earProgress : progress).collectionRank(id)
        let fraction: CGFloat = rank == "Mastered" ? 1 : rank == "Familiar" ? 0.67 : rank == "Discovered" ? 0.33 : 0
        let tone = rank == "Mastered" ? PerchPalette.gold : rank == "Familiar" ? Color(red: 0.73, green: 0.86, blue: 0.65) : PerchPalette.ivory
        return ZStack {
            Circle().fill(Color.black.opacity(0.65))
            Circle().stroke(Color.gray, lineWidth: 3)
            Circle().trim(from: 0, to: fraction).stroke(tone, lineWidth: 3).rotationEffect(.degrees(-90))
            if progress.favorites?.contains(id) == true {
                Image(systemName: "star.fill").font(.caption).foregroundColor(PerchPalette.gold)
            }
        }.frame(width: 26, height: 26).padding(10).accessibilityLabel(rank)
    }

    private func speciesHeader(_ bird: PerchCatalog.Bird) -> some View {
        let favorite = progress.favorites?.contains(bird.id) == true
        return VStack(alignment: .leading) {
            HStack {
                Text(bird.name).perchHeading(34)
                Spacer()
                Button {
                    var ids = progress.favorites ?? []
                    if favorite { ids.remove(bird.id) } else { ids.insert(bird.id) }
                    if touchEnabled {
                        if favorite { selectionTick() } else { cues.soft.impactOccurred(intensity: 0.75) }
                    }
                    progress.favorites = ids
                    save()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: favorite ? "star.fill" : "star")
                            .symbolEffect(.bounce, options: .nonRepeating, value: reducedMotion ? false : favorite)
                        Text(favorite ? "Saved" : "Favorite")
                    }
                }.buttonStyle(PerchButtonStyle(prominent: favorite))
                .animation(reducedMotion ? nil : .easeOut(duration: 0.16), value: favorite)
                .accessibilityLabel(favorite ? "Remove from favorites" : "Add to favorites")
            }
            if let taxon = atlas?.taxonomy?[bird.id] {
                Text((taxon.related == true ? "Related taxa · " : "") + taxon.name + " · " + taxon.family).italic()
            }
        }
    }

    private func birdTile(_ bird: PerchCatalog.Bird) -> some View {
        let unlocked = progress.unlocked(bird.id)
        return Button {
            fromRegion = page == .explore
            guideFeature = nil
            guideHighlights = true
            guidePhoto = 0
            guideBird = bird
            openPage(.guide)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Color.black.opacity(0.16).frame(height: 132)
                    .overlay {
                        if let image = bird.photos.first {
                            PerchImage(file: "photos/" + image.file, fill: true)
                                .saturation(unlocked ? 1 : 0)
                        }
                    }.clipped()
                    .overlay(alignment: .topTrailing) { collectionBadge(bird.id) }
                VStack(alignment: .leading, spacing: 5) {
                    Text(bird.name).font(.custom(CWorldFonts.poppins(.semibold), size: 14))
                        .lineLimit(1).minimumScaleFactor(0.72)
                    HStack {
                        let byEar = page == .explore && previewSounds
                        let record = byEar ? earProgress : progress
                        Label(page == .guide ? record.collectionRank(bird.id) : record.mastery(bird.id).rawValue, systemImage: record.unlocked(bird.id) ? "checkmark.circle.fill" : "circle")
                            .foregroundColor(record.unlocked(bird.id) ? PerchPalette.cream : PerchPalette.ivory.opacity(0.68))
                        Spacer()
                        if atlas?.recordings[bird.id] != nil {
                            Image(systemName: "waveform").foregroundColor(PerchPalette.cream).accessibilityLabel("Has recording")
                        }
                    }.font(.caption)
                }.padding(12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PerchPalette.ivory.opacity(0.065))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.015, pressedScale: 0.98, lift: 2))
        .help(bird.name + " · " + bird.group)
    }

    // Catalyst's native popup picker uses the longest option as its intrinsic width.
    // Only the selected label participates in layout. Menu items keep their full titles.
    private func guideMenu(_ label: String, _ choices: [(String, String)], _ value: Binding<String>) -> some View {
        let title = choices.first { $0.0 == value.wrappedValue }?.1 ?? label
        return Menu {
            Picker(label, selection: value) {
                Text(label).tag("")
                ForEach(choices, id: \.0) { item in Text(item.1).tag(item.0) }
            }.pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                Text(title).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.caption.bold())
            }
            .padding(.horizontal, 12).frame(minWidth: 0, maxWidth: .infinity, minHeight: 44)
            .foregroundColor(value.wrappedValue.isEmpty ? PerchPalette.ivory : PerchPalette.cream)
            .background(PerchPalette.ivory.opacity(0.075), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .menuIndicator(.hidden).buttonStyle(.plain)
        .frame(minWidth: 0, maxWidth: .infinity).clipped()
        .accessibilityLabel(label).accessibilityValue(title).help(title)
    }

    private func guideOptions(_ label: String, _ choices: [String], _ value: Binding<String>) -> some View {
        guideMenu(label, choices.map { ($0, $0) }, value)
    }

    private func guideMatches(_ deck: PerchCatalog) -> [PerchCatalog.Bird] {
        let query = guideQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let countries = atlas?.continents?[guideContinent] ?? []
        let areas = atlas?.regions.filter {
            guideCountry.isEmpty ? countries.contains($0.country) : $0.country == guideCountry
        } ?? []
        let local = Set(areas.flatMap { $0.periods.values.flatMap { $0 } })
        let dates = progress.discoveries ?? [:]
        return deck.birds.filter { bird in
            let id = bird.id
            if !guideGroup.isEmpty && guideGroup != bird.groupId { return false }
            if (!guideCountry.isEmpty || !guideContinent.isEmpty) && !local.contains(id) { return false }
            if !guideHabitat.isEmpty && atlas?.habitats[id]?.contains(guideHabitat) != true { return false }
            let taxon = atlas?.taxonomy?[id]
            if !guideFamily.isEmpty && guideFamily != taxon?.family { return false }
            switch guideRank {
            case "Favorites": if progress.favorites?.contains(id) != true { return false }
            case "Recent discoveries": if dates[id] == nil { return false }
            case "": break
            default: if guideRank != progress.collectionRank(id) { return false }
            }
            return query.isEmpty || [bird.name, bird.group, taxon?.name ?? "", taxon?.family ?? ""]
                .contains { $0.localizedCaseInsensitiveContains(query) }
        }.sorted {
            if guideRank == "Recent discoveries" { return (dates[$0.id] ?? .distantPast) > (dates[$1.id] ?? .distantPast) }
            return $0.name < $1.name
        }
    }

    private func guide(_ deck: PerchCatalog) -> some View {
        let matches = guideMatches(deck)
        return VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 12) {
                HStack {
                    Image(systemName: "magnifyingglass")
                    TextField("Search birds, scientific names or groups", text: $guideQuery).textFieldStyle(.plain)
                        .accessibilityLabel("Search birds, scientific names or groups")
                    Button("Clear") {
                        guideQuery = ""; guideGroup = ""; guideRank = ""; guideContinent = ""
                        guideCountry = ""; guideHabitat = ""; guideFamily = ""
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: compact ? 126 : 184), spacing: 10)], spacing: 10) {
                    guideOptions("All birds", ["Favorites", "Recent discoveries", "Undiscovered", "Discovered", "Familiar", "Mastered"], $guideRank)
                    guideMenu("All groups", deck.groups.map { ($0.id, $0.name) }, $guideGroup)
                    if let atlas = atlas {
                        guideOptions("All continents", (atlas.continents ?? [:]).filter { !$0.value.isEmpty }.keys.sorted(), $guideContinent)
                            .onChange(of: guideContinent) { _ in guideCountry = "" }
                        let countries = atlas.countries.filter {
                            guideContinent.isEmpty || atlas.continents?[guideContinent]?.contains($0.id) == true
                        }
                        guideMenu("All countries", countries.map { ($0.id, $0.name) }, $guideCountry)
                        guideOptions("All families", Set(atlas.taxonomy?.values.map(\.family) ?? []).sorted(), $guideFamily)
                        guideOptions("All habitats", Set(atlas.habitats.values.flatMap { $0 }).sorted(), $guideHabitat)
                    }
                }
            }.padding(12).perchGlass()
            Text("\(matches.count) of \(deck.birds.count) species   ·   Identify a bird correctly to unlock its photos in color.")
                .foregroundColor(PerchPalette.ivory.opacity(0.75))
            if matches.isEmpty { Text("No matching birds. Try a different name or clear the filters.") }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 185), spacing: 14)], spacing: 14) {
                ForEach(matches) { bird in birdTile(bird) }
            }
        }
    }

    private func species(_ bird: PerchCatalog.Bird, size: CGSize) -> some View {
        let score = progress.scores[bird.id, default: .init()]
        return VStack(alignment: .leading, spacing: 15) {
            speciesHeader(bird)
            BirdBrainStack(vertical: compact, spacing: 8) {
                Text(bird.group).foregroundColor(PerchPalette.cream)
                MasteryMeter(level: progress.mastery(bird.id))
            }
            if bird.photos.indices.contains(guidePhoto) {
                let image = bird.photos[guidePhoto]
                let clue = image.guideMarks?.first { $0.feature == guideFeature } ?? image.primaryMark
                let step = photoStepper($guidePhoto, count: bird.photos.count)
                VStack(spacing: 8) {
                    ZStack {
                        StudyPhoto(photo: image, mark: guideHighlights && !findingMark ? clue : nil,
                                   challenge: findingMark ? clue : nil, onGuess: { hit in
                            respond(hit)
                            markHit = hit
                            findingMark = false
                            guideHighlights = true
                        })
                            .id(image.file).transition(slide(CGFloat(photoStep) * (compact ? 64 : 104)))
                    }
                        .frame(height: min(460, max(230, size.height * 0.44)))
                        .saturation(score.correct > 0 ? 1 : 0)
                        .background(.black.opacity(0.22))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    HStack {
                        credit(image).font(.caption).lineLimit(2)
                        Spacer(minLength: 4)
                        photoControls(guidePhoto, count: bird.photos.count, step: step)
                    }
                }
                .modifier(PhotoKeys(step: step, count: bird.photos.count, focused: $photoFocused))
                if let clue = clue {
                    if findingMark {
                        Text("Find the mark · " + clue.feature).bold()
                        Button("Reveal location") { findingMark = false; guideHighlights = true }
                            .buttonStyle(PerchButtonStyle(compact: true))
                    } else {
                        markControls(image.guideMarks?.map(\.feature) ?? [], selected: clue.feature,
                                     choice: $guideFeature, visible: $guideHighlights)
                        Button("Find the mark") { markHit = nil; findingMark = true }
                            .buttonStyle(PerchButtonStyle(compact: true))
                        if guideHighlights {
                            if let hit = markHit { Text(hit ? "You found it!" : "Look inside the circle.").bold() }
                            Text(clue.note).foregroundColor(PerchPalette.cream)
                        }
                    }
                }
            }
            if score.correct == 0 { Text("Identify this bird correctly in practice to unlock color.") }
            if score.total > 0 {
                Text("\(score.correct) of \(score.total) correct   ·   \(score.percentage) accuracy").bold()
            }
            if let estimate = progress.reviews?[bird.id]?.recall(at: Date()) {
                Text("Estimated visual recall · " + estimate.formatted(.percent.precision(.fractionLength(0))))
            }
            if let review = progress.reviews?[bird.id] {
                Text(progress.isDue(bird.id, now: Date()) ? "Ready for review" :
                     "Next review by " + review.due.formatted(date: .abbreviated, time: .shortened))
            }
            if atlas?.recordings[bird.id] != nil {
                if let review = earProgress.reviews?[bird.id] {
                    if let estimate = review.recall(at: Date()) {
                        Text("Estimated recall by ear · " + estimate.formatted(.percent.precision(.fractionLength(0))))
                    }
                    Text(earProgress.isDue(bird.id, now: Date()) ? "Ready for listening review" :
                         "Listening review by " + review.due.formatted(date: .abbreviated, time: .shortened))
                }
                soundButton(bird)
                if let error = audio.error { Text(error) }
                Text("By ear · " + earProgress.mastery(bird.id).rawValue).foregroundColor(PerchPalette.cream)
            }
            if let atlas = atlas { StudyCoverage(areas: atlas.coverage(bird.id), continents: atlas.continents ?? [:]) }
            Text("Identification cue").perchHeading(22)
            Text(bird.cueHeading)
            if let tips = bird.identificationTips { Text("Field marks").perchHeading(22); Text(tips) }
            if let description = bird.description { Text(description).foregroundColor(PerchPalette.ivory.opacity(0.8)) }
            if let pair = FieldGuide.pair(for: bird.id) { Text(pair.takeaway).bold() }
        }.fixedSize(horizontal: false, vertical: true)
            .padding(20).perchGlass()
    }

    private func highlightsRow(_ title: String, birds: [PerchCatalog.Bird]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if !birds.isEmpty {
                Text(title).perchHeading(22)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(birds) { bird in birdTile(bird).frame(width: 206) }
                    }.padding(4)
                }
            }
        }
    }

    private func goalLabel(_ goal: BirdMissions.Goal, badge: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(goal.title, systemImage: goal.complete ? "checkmark.circle.fill" : goal.symbol)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Text(goal.complete ? (goal.id == "goal" ? "✓ \(goal.count) answers" : "Done") : "\(goal.count)/\(goal.target)").monospacedDigit()
            }.font(.subheadline.bold())
            if badge {
                let units = ["sight":"species by sight", "sound":"species by ear", "both":"species both ways", "days":"active days"]
                Text("\(goal.tier > 0 ? "Level \(goal.tier)" : "Locked") · \(goal.count) \(units[goal.id] ?? "")")
                    .font(.caption).foregroundColor(PerchPalette.ivory.opacity(0.8))
            }
            ProgressView(value: goal.fraction).tint(PerchPalette.cream).accessibilityLabel(goal.title)
        }
        .foregroundColor(goal.tier > 0 ? PerchPalette.cream : PerchPalette.ivory)
        .padding(12).background(PerchPalette.ivory.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
    }

    private func foldButton(_ title: String, detail: String, expanded: Binding<Bool>) -> some View {
        Button {
            selectionTick()
            withAnimation(reducedMotion ? nil : .easeOut(duration: 0.18)) { expanded.wrappedValue.toggle() }
        } label: {
            HStack(spacing: 10) {
                Text(title).font(.headline)
                Spacer()
                if !detail.isEmpty { Text(detail).font(.subheadline).foregroundColor(PerchPalette.cream) }
                Image(systemName: "chevron.right").font(.caption.bold())
                    .rotationEffect(.degrees(expanded.wrappedValue ? 90 : 0)).accessibilityHidden(true)
            }
            .frame(minHeight: 44).padding(.horizontal, 14)
            .background(PerchPalette.ivory.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(MacInteractiveButtonStyle(hoverScale: reducedMotion ? 1 : 1.005, pressedScale: reducedMotion ? 1 : 0.99, lift: 0))
        .accessibilityValue(expanded.wrappedValue ? "Expanded" : "Collapsed")
    }

    private func missions(_ deck: PerchCatalog, now: Date, showBadges: Bool) -> some View {
        let report = BirdMissions(deck.birds, sight: progress, ear: earProgress, now: now)
        return VStack(alignment: .leading, spacing: 10) {
            StreakRibbon(replay: { streakDay = report }, report: report, compact: compact)
                .id(report.weekday)
            let items = showBadges ? report.badges : report.quests
            let earned = items.filter { $0.tier > 0 }.count
            foldButton(showBadges ? "Field badges" : "Daily quests",
                       detail: "\(earned)/\(items.count) " + (showBadges ? "earned" : "done"),
                       expanded: showBadges ? $expandBadges : $expandQuests)
            if showBadges ? expandBadges : expandQuests {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                    ForEach(items) { goal in
                        if showBadges || goal.complete {
                            goalLabel(goal, badge: showBadges)
                        } else {
                            Button {
                                if goal.id == "ear" {
                                    let sounds = deck.birds.filter { atlas?.recordings[$0.id] != nil }
                                    if sounds.count > 1 { startSelection(PerchCatalog(birds: sounds, groups: deck.groups), byEar: true) }
                                    else { openPage(.explore) }
                                } else if goal.id == "groups" {
                                    startSelection(deck, byEar: false)
                                } else { beginPractice(deck) }
                            } label: { goalLabel(goal, badge: false) }
                            .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.01, pressedScale: 0.98, lift: 2))
                        }
                    }
                }
            }
        }
    }

    private func milestones(_ deck: PerchCatalog) -> some View {
        let dates = progress.discoveries ?? [:]
        let recent = deck.birds.filter { dates[$0.id] != nil }.sorted { dates[$0.id]! > dates[$1.id]! }
        let weak = deck.birds.filter {
            guard let score = progress.scores[$0.id] else { return false }
            return score.accuracy < 0.8 && progress.mastery($0.id) != .proficient
        }.sorted {
            let a = progress.scores[$0.id]!, b = progress.scores[$1.id]!
            return a.accuracy == b.accuracy ? a.total > b.total : a.accuracy < b.accuracy
        }
        return VStack(alignment: .leading, spacing: 18) {
            highlightsRow("Worth another look", birds: Array(weak.prefix(6)))
            highlightsRow("Recent discoveries", birds: Array(recent.prefix(6)))
        }
    }

    private func activityDay(_ date: Date, today: Date) -> some View {
        let score = progress.activity(date)
        let label = date.formatted(date: .abbreviated, time: .omitted) + " · \(score.correct) of \(score.total) correct"
        let intensity: Double = min(0.6, 0.2 + Double(score.total) / 25.0)
        let fill: Color = score.total == 0 ? PerchPalette.ivory.opacity(0.06) : PerchPalette.gold.opacity(intensity)
        let border: Color = date == today ? PerchPalette.cream : Color.clear
        let number = Calendar.current.component(.day, from: date)
        return Text(String(number))
            .font(.caption.bold()).frame(maxWidth: .infinity).padding(.vertical, 7)
            .background(fill, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(border))
            .help(label).accessibilityLabel(label)
    }

    private func analytics(now: Date) -> some View {
        let calendar = Calendar.current
        let week = progress.week(ending: now)
        let previous = progress.week(ending: calendar.date(byAdding: .day, value: -7, to: now)!)
        let dates = (0..<28).map { calendar.date(byAdding: .day, value: $0 - 27, to: now)! }
        return VStack(alignment: .leading, spacing: 12) {
            Text("Activity · 28 days").perchHeading(22)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(dates, id: \.self) { date in
                    activityDay(date, today: now)
                }
            }
            Text("Brighter days have more answers. Hover for details.").font(.caption)
            Text("Last 7 days · \(week.total) answers · \(week.total > 0 ? week.percentage : "—") accuracy")
            Text("Prior 7 days · \(previous.total) answers · \(previous.total > 0 ? previous.percentage : "—") accuracy").foregroundColor(PerchPalette.ivory.opacity(0.7))
            Text("Scheduled reviews build mastery. Reach Mastered with a 14-day review interval and at least 80% accuracy.").font(.footnote)
        }.padding().perchGlass()
    }

    private func tile(_ destination: Page, icon: String, subtitle: String, delay: Double) -> some View {
        Button { openPage(destination) } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundColor(PerchPalette.cream).frame(width: 20)
                VStack(alignment: .leading, spacing: 3) {
                    Text(destination.rawValue).font(.headline)
                    Text(subtitle).font(.caption).foregroundColor(PerchPalette.ivory.opacity(0.72))
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).opacity(0.5)
            }
            .padding(12)
            .background(PerchPalette.ivory.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.015, pressedScale: 0.98, lift: 2))
        .modifier(MacRecentEntrance(delay: delay))
    }

    private func start(_ deck: PerchCatalog, mode: PerchCatalog.Mode = .practice, selection: Bool = false, daily: PerchLesson? = nil) {
        lesson = daily
        if !selection { listening = false; reviewOnly = false; selectedDeck = nil }
        card = nil
        upcoming = nil
        session = .init()
        streak = 0
        studyMode = mode
        next(deck)
        openPage(.practice)
    }

    private func advance(_ deck: PerchCatalog, from question: PerchCatalog.Question, retry: Bool = false) {
        guard card?.id == question.id, answer != nil, !showingPick else { return }
        cues.cancelPulse()
        if touchEnabled && lesson?.complete != true { cues.crisp.impactOccurred(intensity: 0.42) }
        next(deck, retry: retry)
    }

    private func next(_ deck: PerchCatalog, retry: Bool = false) {
        audio.stop()
        let prepared = retry ? nil : upcoming
        upcoming = nil
        if lesson?.complete == true {
            openPage(.recap)
            return
        }
        if let lesson = lesson { listening = lesson.nextIsAudio }
        let current = card
        let avoid = retry ? current?.photos[photo].file : nil
        var record = activeRecord
        if selectedDeck != nil { record.groups.removeAll(); record.localFilter = locationFilter }
        if reviewOnly && !retry {
            let count = record.count
            let now = Date()
            if !deck.birds.contains(where: { record.isDue($0.id, now: now, count: count) }) {
                reviewOnly = false
                selectedDeck = nil
                listening = false
                openPage(.home)
                return
            }
        }
        let newCard = prepared ?? lesson?.next(visual: progress, hearing: earProgress, atlas: atlas) ?? deck.question(record, previous: current?.bird.id, mode: studyMode,
                                    retry: retry ? current : nil, avoid: avoid, regional: !reviewOnly && selectedDeck != nil && !locationFilter.region.isEmpty, hearing: listening, reviewOnly: reviewOnly, atlas: atlas)
        if listening, let id = newCard?.bird.id {
            let choices = atlas?.tracks(id) ?? []
            let last = earProgress.reviews?[id]?.file
            let fresh = choices.indices.filter { (choices[$0].file ?? id) != last }
            tracks[id] = fresh.randomElement() ?? 0
        }
        withAnimation(reducedMotion ? nil : .easeInOut(duration: 0.24)) {
            showSoundHints = false
            coachZoom = 1
            card = newCard
            showingPick = false
            answer = nil
            photo = 0
            showContrast = false
            hintStep = 0
            confidence = 3
            zoom = false
            highlights = true
            feature = nil
        }
        if lesson == nil, !listening, !reviewOnly, let current = newCard {
            upcoming = deck.question(record, previous: current.bird.id, mode: studyMode, anticipatingAnswer: true, regional: !reviewOnly && selectedDeck != nil && !locationFilter.region.isEmpty, atlas: atlas)
        }
    }

    private func choose(_ option: PerchCatalog.Bird, on question: PerchCatalog.Question) {
        guard question.id == card?.id, answer == nil else { return }
        let hit = option.id == question.bird.id
        audio.stop()
        respond(hit)
        let now = Date()
        let birds = catalog?.birds ?? []
        let before = BirdMissions(birds, sight: progress, ear: earProgress, now: now)
        let prior = activeRecord.mastery(question.bird.id)
        session.add(hit)
        streak = hit ? streak + 1 : 0
        justUnlocked = question.challenge == nil && !listening && hit && !progress.unlocked(question.bird.id)
        if listening {
            earProgress.record(question.bird.id, choice: option.id, file: clipID(question.bird.id), unsure: unsure, now: now, effortless: confidence == 4, target: progress.retention ?? 90)
        } else if question.challenge == nil {
            progress.record(question.bird.id, choice: option.id, file: question.photos[photo].file, unsure: unsure, now: now, effortless: confidence == 4)
        }
        let report = BirdMissions(birds, sight: progress, ear: earProgress, now: now)
        rewards = question.challenge == nil ? report.rewards(since: before) : []
        let after = activeRecord.mastery(question.bird.id)
        let ranks = PerchProgress.Mastery.allCases
        let improved = prior != .unseen && ranks.firstIndex(of: after)! > ranks.firstIndex(of: prior)!
        promoted = improved
        lesson?.results.append(.init(bird: question.bird, heard: listening, choice: option.id, improved: improved, unsure: unsure))
        // Wait for real results before selecting an adaptive question.
        if let lesson = lesson, !lesson.nextIsAudio {
            upcoming = lesson.next(visual: progress, hearing: earProgress, atlas: atlas)
        } else if lesson == nil, !listening, !reviewOnly, upcoming == nil, let deck = selectedDeck ?? catalog {
            var record = progress
            if selectedDeck != nil { record.groups.removeAll(); record.localFilter = locationFilter }
            upcoming = deck.question(record, previous: question.bird.id, mode: studyMode, regional: selectedDeck != nil && !locationFilter.region.isEmpty, atlas: atlas)
        }
        save()
        withAnimation(reducedMotion ? nil : .easeInOut(duration: 0.28)) {
            zoom = false
            showingPick = !reducedMotion
            if report.streak > before.streak { streakDay = report }
            showContrast = !hit && (activeRecord.confusions?[question.bird.id]?[option.id] ?? 0) > 1
            answer = option.id
        }
        if showingPick {
            DispatchQueue.main.asyncAfter(deadline: .now() + (hit ? 0.55 : 0.78)) {
                guard card?.id == question.id else { return }
                withAnimation(reducedMotion ? nil : .easeOut(duration: 0.30)) { showingPick = false }
            }
        }
    }

    private var sessionName: String {
        if let stage = card?.challenge {
            return stage.rawValue + " · " + String(min(9, session.total + (answer == nil ? 1 : 0))) + " of 9"
        }
        if let lesson = lesson {
            return (listening ? "Listen" : "Identify") + " · \(min(session.total + (answer == nil ? 1 : 0), lesson.length)) of \(lesson.length)"
        }
        if reviewOnly { return listening ? "Birdsong review" : "Review" }
        if listening { return "Birdsong" }
        if selectedDeck != nil { return "Regional study" }
        switch studyMode {
        case .practice: return "Practice"
        case .lookalikes: return "Lookalikes"
        case .personal: return "My lookalikes"
        case .mistakes: return "My mistakes"
        }
    }

    @ViewBuilder private func practice(_ deck: PerchCatalog, size: CGSize) -> some View {
        if let card = card {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: compact ? 6 : 14) {
                    Text(sessionName).bold().lineLimit(1).minimumScaleFactor(0.8)
                    if studyMode == .practice && lesson == nil && !listening {
                        practiceRegion(inSession: true)
                    }
                    if card.review && !compact { Text("Review").foregroundColor(PerchPalette.gold) }
                    Spacer()
                    Text("\(session.correct) / \(session.total)" + (compact ? "" : " correct"))
                        .contentTransition(reducedMotion ? .identity : .numericText())
                        .animation(reducedMotion ? nil : .easeOut(duration: 0.2), value: session.total)
                        .fixedSize().accessibilityLabel("\(session.correct) of \(session.total) correct")
                    if streak > 1 && !compact && (answer == nil || streak == 2) { Text("\(streak) in a row").foregroundColor(PerchPalette.cream) }
                }.font(compact ? .subheadline : .body).monospacedDigit()
                if !showingPick, let selected = card.options.first(where: { $0.id == answer }) {
                    feedback(deck, card, selected, size)
                        .transition(reducedMotion ? .identity : .opacity.combined(with: .offset(y: compact ? 38 : 52)))
                } else if listening {
                    listeningCard(card)
                    answers(card).disabled(audio.current != clipID(card.bird.id) || audio.error != nil)
                } else if size.width >= 830 && !zoom {
                    HStack(alignment: .center, spacing: 26) {
                        gallery(card, height: max(285, min(780, size.height - 230)))
                            .frame(width: min(875, size.width * 0.54))
                        answers(card)
                    }.transition(.opacity)
                } else {
                    gallery(card, height: zoom ? max(320, size.height - 190) : compact ? min(288, size.height * 0.33) : min(340, size.height * 0.43))
                    answers(card)
                }
            }
            .task(id: upcoming?.id, priority: .utility) {
                // Prioritize the visible photo, then the next bird's first frame.
                if !listening, answer == nil, let first = card.photos.first {
                    _ = await PerchPhotos.shared.image("photos/" + first.file)
                }
                let currentExtras = listening ? [] : Array(card.photos.dropFirst())
                let nextPhotos = upcoming?.photos ?? []
                for item in Array(nextPhotos.prefix(1)) + currentExtras + Array(nextPhotos.dropFirst()) {
                    guard !Task.isCancelled else { return }
                    _ = await PerchPhotos.shared.image("photos/" + item.file)
                }
            }
        } else { Text("No birds available in this session.") }
    }

    @ViewBuilder private func gallery(_ card: PerchCatalog.Question, height: CGFloat) -> some View {
        let image = card.photos[photo]
        let step = photoStepper($photo, count: card.photos.count)
        if let stage = card.prompt {
            ChallengeImage(photo: image, stage: stage).id(card.id)
                .frame(maxWidth: .infinity).frame(height: height)
                .clipShape(RoundedRectangle(cornerRadius: 18))
        } else {
            VStack(spacing: 12) {
                ZStack {
                    StudyPhoto(photo: image, enlarged: zoom)
                        .id(image.file).transition(slide(CGFloat(photoStep) * (compact ? 64 : 104)))
                }
                    .frame(height: height)
                    .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 18))
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                HStack {
                    credit(image, reveal: false).font(.footnote).lineLimit(2)
                    Spacer()
                    photoControls(photo, count: card.photos.count, step: step)
                    Button { zoom.toggle() } label: {
                        photoIcon(zoom ? "minus.magnifyingglass" : "plus.magnifyingglass")
                    }.keyboardShortcut(.space, modifiers: []).help("Zoom and drag (Space)")
                     .accessibilityLabel(zoom ? "Fit photo" : "Zoom photo")
                }.buttonStyle(MacInteractiveButtonStyle())
            }
            .modifier(PhotoKeys(step: step, count: card.photos.count, focused: $photoFocused, zoomed: zoom))
        }
    }

    private func photoIcon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 15, weight: .semibold))
            .frame(width: compact ? 44 : 36, height: compact ? 44 : 36)
            .background(PerchPalette.ivory.opacity(0.09), in: Circle())
            .contentShape(Circle())
    }

    // Keep the user's direction even when wrapping or alternating two images.
    private func photoStepper(_ index: Binding<Int>, count: Int) -> (Int) -> Void {
        { delta in
            guard count > 1 else { return }
            photoStep = delta
            withAnimation(reducedMotion ? nil : .easeOut(duration: 0.23)) {
                index.wrappedValue = (index.wrappedValue + delta + count) % count
            }
        }
    }

    @ViewBuilder private func photoControls(_ index: Int, count: Int, step: @escaping (Int) -> Void) -> some View {
        if count > 1 {
            HStack(spacing: 9) {
                Button { step(-1) } label: {
                    photoIcon("chevron.left")
                }.keyboardShortcut(.leftArrow, modifiers: []).accessibilityLabel("Previous photo").help("Previous photo (←)")
                VStack(spacing: 4) {
                    Text("\(index + 1) / \(count)").font(.footnote.weight(.semibold)).monospacedDigit()
                    if count <= 7 {
                        HStack(spacing: 4) {
                            ForEach(0..<count, id: \.self) { i in
                                Capsule().fill(PerchPalette.cream.opacity(i == index ? 1 : 0.35))
                                    .frame(width: i == index ? 13 : 5, height: 5)
                            }
                        }
                    }
                }
                .foregroundStyle(PerchPalette.cream)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Photo \(index + 1) of \(count)")
                Button { step(1) } label: {
                    photoIcon("chevron.right")
                }.keyboardShortcut(.rightArrow, modifiers: []).accessibilityLabel("Next photo").help("Next photo (→)")
            }.fixedSize().buttonStyle(MacInteractiveButtonStyle())
        }
    }

    private func answers(_ card: PerchCatalog.Question) -> some View {
        VStack(alignment: .leading, spacing: compact ? 9 : 14) {
            if let difficulty = card.difficulty {
                Text(difficulty.rawValue + (card.adaptiveStage.map { " · " + $0.rawValue } ?? ""))
                    .font(.caption.bold()).foregroundColor(PerchPalette.cream)
            }
            if let answer {
                let hit = answer == card.bird.id
                Label(hit ? "Correct!" : "Not quite", systemImage: hit ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.title2.bold()).foregroundStyle(hit ? PerchPalette.correct : PerchPalette.retry)
                    .transition(reducedMotion ? .identity : .scale(scale: 0.8, anchor: .leading).combined(with: .opacity))
            } else {
                Text(listening ? "Which bird do you hear?" : "What bird is this?").perchHeading(29)
            }
            ForEach(Array(card.options.enumerated()), id: \.element.id) { index, option in
                Button { choose(option, on: card) } label: {
                    HStack(spacing: 12) {
                        Text(String(index + 1)).font(.subheadline.bold()).frame(width: 32, height: 32)
                            .foregroundStyle(PerchPalette.charcoal)
                            .background(PerchPalette.cream, in: RoundedRectangle(cornerRadius: 10))
                        Text(option.name).font(.custom(CWorldFonts.poppins(.semibold), size: 16)).multilineTextAlignment(.leading)
                        Spacer()
                    }
                }
                .buttonStyle(PerchAnswerStyle(outcome: answer == nil ? .idle :
                    answer == option.id ? (option.id == card.bird.id ? .hit : .miss) :
                    option.id == card.bird.id ? .reveal : .muted, prepareFeedback: {
                        if touchEnabled { cues.primeTouch() }
                    }))
                .disabled(answer != nil)
                .accessibilityLabel(option.name)
                .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [])
                .modifier(ChoiceEntrance(order: index))
            }
            if let stage = card.prompt {
                Text(stage.hint).foregroundColor(PerchPalette.cream)
                if card.challenge != nil {
                    Text("Challenge only · No impact on reviews").font(.footnote)
                } else {
                    confidencePicker
                }
            } else {
                if !listening {
                    if hintStep > 0 {
                        Text(FieldGuide.sightHints(card.bird, options: card.options,
                             mistakes: activeRecord.confusions?[card.bird.id] ?? [:])[hintStep - 1])
                            .foregroundColor(PerchPalette.cream).fixedSize(horizontal: false, vertical: true)
                    }
                    Button(["Hint", "Show field clue", "Hide hint"][hintStep]) {
                        selectionTick()
                        if hintStep == 0 { confidence = 2 }
                        hintStep = (hintStep + 1) % 3
                    }.disabled(answer != nil)
                }
                confidencePicker
                Text(compact ? (listening ? "Listen, then tap your answer." : "Tap the photo to zoom.") : listening ? "Listen first · Number keys to answer" : zoom ? "Drag the photo to explore it. Space to fit." : "Number keys to answer · Space to zoom")
                    .font(.footnote).foregroundColor(PerchPalette.ivory.opacity(0.7))
            }
        }.padding(compact ? 12 : 18).perchGlass()
    }

    private func markControls(_ names: [String], selected: String?, choice: Binding<String?>,
                              visible: Binding<Bool>) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    selectionTick()
                    visible.wrappedValue.toggle()
                } label: {
                    Label(visible.wrappedValue ? "Hide marks" : "Show marks",
                          systemImage: visible.wrappedValue ? "eye.slash" : "eye")
                }
                ForEach(names, id: \.self) { name in
                    Button(name) {
                        selectionTick()
                        choice.wrappedValue = name
                        visible.wrappedValue = true
                    }.buttonStyle(PerchButtonStyle(prominent: visible.wrappedValue && selected == name, compact: true))
                }
            }.buttonStyle(PerchButtonStyle(compact: true)).padding(.vertical, 3)
        }
    }

    private func feedback(_ deck: PerchCatalog, _ card: PerchCatalog.Question,
                          _ selected: PerchCatalog.Bird, _ size: CGSize) -> some View {
        let bird = card.bird
        let hit = selected.id == bird.id
        let image = card.photos[photo]
        let mistakes = card.challenge != nil ? [:] : activeRecord.confusions?[bird.id] ?? [:]
        let rival = card.options.filter { $0.id != bird.id && (mistakes[$0.id] ?? 0) > 0 }
            .max { (mistakes[$0.id] ?? 0) < (mistakes[$1.id] ?? 0) }
        let paired = studyMode == .personal ? card.options.first { $0.id != bird.id } : card.options.first { $0.id == FieldGuide.pair(for: bird.id)?.other(bird.id) }
        let alternative = hit ? (rival ?? paired) : selected
        let misses = alternative.flatMap { mistakes[$0.id] } ?? 0
        let pairedMarks = !listening && card.challenge == nil && alternative != nil &&
            FieldGuide.pair(for: bird.id)?.other(bird.id) == alternative?.id
        let originalOnly = pairedMarks && image.primaryMark == nil && feature == nil
        let comparison = !pairedMarks || originalOnly ? nil : alternative.flatMap {
            FieldGuide.compare(bird, photo: image, with: $0, feature: feature, misses: misses)
        }
        let prompt = alternative.flatMap { FieldGuide.focusPrompt(bird, other: $0, comparison: comparison, misses: misses) }
        let lesson = alternative.map { FieldGuide.lesson(bird, choice: $0) }
        let sharedFeature = pairedMarks || listening ? nil : alternative.flatMap {
            FieldGuide.matchingFeature(image, other: $0, selected: feature, misses: misses)
        }
        let reference = alternative.flatMap { other in
            let aligned = sharedFeature.flatMap { name in
                other.photos.first { photo in
                    photo.detailOnly != true && photo.guideMarks?.contains { $0.feature == name } == true
                }
            }
            return comparison?.alternative ?? aligned ?? other.photos.first {
                $0.detailOnly != true && $0.variantLabel?.lowercased() == image.variantLabel?.lowercased()
            } ?? other.photos.first { $0.detailOnly != true } ?? other.photos.first
        }
        let activeFeature = originalOnly ? nil : (comparison?.actualMark.feature ?? sharedFeature ?? feature ?? image.primaryMark?.feature ?? reference?.primaryMark?.feature)
        let actualMark = comparison?.actualMark ?? image.guideMarks?.first { $0.feature == activeFeature }
        let otherMark = comparison?.alternativeMark ?? reference?.guideMarks?.first { $0.feature == activeFeature }
        let features = !pairedMarks
            ? Array(Set((image.guideMarks ?? []).map(\.feature) + (reference?.guideMarks ?? []).map(\.feature))).sorted()
            : FieldGuide.features(for: bird).filter { name in
                alternative.map { FieldGuide.features(for: $0).contains(name) } ?? false
            }
        let hot = hit && streak >= 5
        let columns = alternative != nil && size.width >= 650 ? 2 : 1
        let height = min(350, max(190, size.height * 0.39))
        return VStack(alignment: .leading, spacing: 14) {
            BirdBrainStack(vertical: compact, spacing: 10) {
                BirdVerdict(streak: streak, hit: hit, name: bird.name)
                if !compact { Spacer(minLength: 6) }
                HStack(spacing: 14) {
                    if !listening && !reviewOnly && self.lesson == nil {
                        Button("Try another photo") { advance(deck, from: card, retry: true) }
                            .buttonStyle(.plain).font(.subheadline.bold()).foregroundStyle(hot ? PerchPalette.ivory : PerchPalette.charcoal)
                    }
                    if compact { Spacer(minLength: 0) }
                    Button(self.lesson?.complete == true ? "See results →" : "Next Bird →") { advance(deck, from: card) }
                        .buttonStyle(PracticeAdvanceStyle()).keyboardShortcut(.defaultAction)
                }
            }
            .padding(compact ? 16 : 23)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if hot {
                    ZStack {
                        Color(red: 0.29, green: 0.085, blue: 0.035)
                        StreakFlame(streak: streak, banner: true)
                    }.clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 20, style: .continuous).fill(hit ? PerchPalette.correct : PerchPalette.retry)
                }
            }
            if let other = alternative, let count = mistakes[other.id], hit || count > 1 {
                let skill = listening ? "by ear" : "by sight"
                Text(hit ? "You distinguished \(bird.name) from \(other.name) \(skill) after a previous mix-up." :
                     "You’ve chosen \(other.name) for \(bird.name) \(count) times \(skill).")
                    .font(.subheadline.weight(.medium)).foregroundColor(PerchPalette.cream)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(rewards, id: \.self) { message in
                Label(message, systemImage: message.lowercased().contains("streak") ? "flame.fill" : "star.fill").font(.subheadline.bold())
                    .foregroundColor(PerchPalette.cream).fixedSize(horizontal: false, vertical: true)
                    .modifier(DiscoveryReveal(enabled: !reducedMotion))
            }
            if justUnlocked {
                DiscoveryBadge()
            }
            if card.prompt == .silhouette, let hint = image.outlineHint {
                Label(hint, systemImage: "viewfinder").foregroundColor(PerchPalette.cream)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !listening, comparison == nil {
                fieldClue(bird, correct: hit)
            }
            if listening {
                if let error = audio.error { Text(error) }
                if let other = alternative,
                   let first = atlas?.tracks(bird.id).first(where: { ($0.file ?? bird.id) == clipID(bird.id) })?.focus,
                   let second = atlas?.tracks(other.id).first(where: { ($0.file ?? other.id) == clipID(other.id) })?.focus {
                    Text("A · " + bird.name + "     B · " + other.name).bold()
                    Text(first.compare(second)).foregroundColor(PerchPalette.cream)
                } else {
                Text(hit ? "Listen again to remember the rhythm. Photos below are for reference." : "Compare the two recordings. Loop a phrase and listen for changes in pitch, spacing and note length.")
                    .foregroundColor(PerchPalette.cream)
                }
            }
            if !listening, let prompt {
                BirdBrainStack(vertical: compact, spacing: 10) {
                    Label(prompt, systemImage: "eye.fill")
                        .font(.headline).foregroundColor(PerchPalette.cream)
                        .fixedSize(horizontal: false, vertical: true)
                    if (comparison != nil || sharedFeature != nil) && highlights {
                        Button(coachZoom > 1 ? "Full view" : "Look closer") {
                            selectionTick()
                            withAnimation(reducedMotion ? nil : .easeOut(duration: 0.22)) {
                                coachZoom = coachZoom > 1 ? 1 : 1.8
                            }
                        }.buttonStyle(PerchButtonStyle(compact: true))
                    }
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(PerchPalette.cream.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
            }
            if originalOnly {
                Text("Choose a feature to see it on a marked photo. Plumage may differ.")
                    .font(.footnote).foregroundColor(PerchPalette.cream)
            }
            if !features.isEmpty {
                markControls(features, selected: activeFeature,
                             choice: $feature, visible: $highlights)
            }
            if let comparison, comparison.actual.file != image.file {
                BirdBrainStack(vertical: compact, spacing: 8) {
                    Text("Another view of \(bird.name) shows this mark. Plumage may differ.")
                        .font(.footnote).foregroundColor(PerchPalette.cream)
                    Button("Original photo") {
                        feature = image.primaryMark?.feature
                        coachZoom = 1
                    }.buttonStyle(PerchButtonStyle(compact: true))
                }
            }
            if !listening, alternative != nil {
                HStack {
                    Image(systemName: "magnifyingglass")
                    Slider(value: $coachZoom, in: 1...2.75).accessibilityLabel("Zoom both photos")
                    Button("Reset") { coachZoom = 1 }.disabled(coachZoom == 1)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .top), count: columns), spacing: 16) {
                evidence(bird, photo: comparison?.actual ?? image, mark: actualMark,
                         title: "Correct answer", height: height)
                    .modifier(DiscoveryReveal(enabled: justUnlocked && !reducedMotion))
                if let other = alternative, let reference = reference {
                    evidence(other, photo: reference, mark: otherMark,
                             title: hit ? "Similar species" : "Your choice", height: height)
                }
            }
            if !listening, let lesson {
                DisclosureGroup("How to tell them apart", isExpanded: $showContrast) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(lesson.context)
                        if !lesson.next.contains(bird.fieldCue) {
                            Label(lesson.next, systemImage: "lightbulb.fill")
                                .font(.headline).foregroundColor(PerchPalette.cream)
                        }
                    }.fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 10)
                }.id(card.id)
            }
            if !hit, !listening, card.challenge == nil, let alternative, let reference {
                CoachCheck(bird: bird, other: alternative,
                           excluded: Set(card.photos.map(\.file) + [reference.file, comparison?.actual.file ?? image.file]),
                           respond: respond).id(card.id)
            }
            if card.challenge == nil {
                MasteryMeter(level: activeRecord.mastery(bird.id), advanced: promoted)
                if let review = activeRecord.reviews?[bird.id], let score = activeRecord.scores[bird.id] {
                    HStack {
                        Text("Your record · \(score.correct) of \(score.total)")
                        Spacer()
                        Text("Next review · " + review.due.formatted(date: .abbreviated, time: .shortened))
                    }.font(.footnote).foregroundColor(PerchPalette.ivory.opacity(0.75))
                }
            }
            if let description = bird.description {
                DisclosureGroup("More about " + bird.name) { Text(description).padding(.top, 8) }
            }
        }
    }

    private func evidence(_ bird: PerchCatalog.Bird, photo: PerchCatalog.Bird.Photo,
                          mark: FieldGuide.Mark?, title: String, height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            if listening { soundButton(bird) }
            StudyPhoto(photo: photo, mark: highlights ? mark : nil)
                .scaleEffect(coachZoom, anchor: UnitPoint(x: mark?.x ?? 0.5, y: mark?.y ?? 0.5))
                .clipped()
                .id(photo.file)
                .frame(height: height).background(Color.black.opacity(0.22))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            Text(title.uppercased()).font(.caption.bold()).tracking(1.2)
                .foregroundColor(title == "Your choice" ? PerchPalette.retry : PerchPalette.correct)
            Text(bird.name).perchHeading(22)
            if let mark = mark {
                if highlights { Text(mark.feature + " · " + mark.note).fixedSize(horizontal: false, vertical: true) }
            } else if title == "Your choice" || title == "Similar species" {
                Text(bird.cueHeading).foregroundColor(PerchPalette.cream).fixedSize(horizontal: false, vertical: true)
            } else if let tips = bird.identificationTips, !tips.contains(bird.fieldCue) {
                Text(tips).fixedSize(horizontal: false, vertical: true)
            }
            credit(photo)
                .font(.caption).foregroundColor(PerchPalette.ivory.opacity(0.68))
        }
        .padding(14).perchGlass()
        .overlay(RoundedRectangle(cornerRadius: 18).stroke((title == "Your choice" ? PerchPalette.retry : PerchPalette.correct).opacity(0.32)))
        .modifier(MacRecentEntrance(delay: title == "Correct answer" ? 0 : 0.07))
    }

    private func preference<T>(_ keyPath: WritableKeyPath<PerchProgress, T>) -> Binding<T> {
        Binding(get: { progress[keyPath: keyPath] }, set: { newValue in
            progress[keyPath: keyPath] = newValue
            save()
        })
    }

    private func settings(_ deck: PerchCatalog) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            #if DEBUG && targetEnvironment(macCatalyst) && !CWORLD_LOCAL_DISTRIBUTION
            PhotoReviewQueue(deck: deck) { bird, index in
                fromRegion = false
                guideFeature = nil
                guideHighlights = true
                guidePhoto = index
                guideBird = bird
                openPage(.guide)
            }
            #endif
            BirdBrainStack(vertical: compact, spacing: 16) {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Living habitats").perchHeading(23)
                    Picker("Background", selection: $habitatChoice) {
                        Text("Follow practice region").tag("auto")
                        Text("Woodland").tag("woodland")
                        ForEach(habitats.keys.sorted(), id: \.self) { id in
                            Text(habitats[id]?.name ?? id).tag(id)
                        }
                    }
                    Text(habitats[habitatID]?.credit ?? "Woodland plays until a matching habitat is available.").font(.caption)
                    Text("Daily routine").perchHeading(23)
                    Toggle("Answer and lesson sounds", isOn: $soundEnabled).tint(PerchPalette.gold)
                    Toggle("Haptic feedback on supported devices", isOn: $touchEnabled).tint(PerchPalette.gold)
                    Picker("Target recall", selection: Binding(get: { progress.retention ?? 90 }, set: { progress.retention = $0; save() })) {
                        ForEach([85,90,95], id: \.self) { Text(String($0) + "%").tag($0) }
                    }.pickerStyle(.menu)
                    Text("Higher targets mean more frequent reviews. Applies to future answers by sight and ear.").font(.caption)
                    Stepper("Daily goal · \(progress.goal) answers", value: preference(\.goal), in: 1...100)
                }.padding(18).frame(maxWidth: .infinity, alignment: .leading).perchGlass()
                VStack(alignment: .leading, spacing: 12) {
                    Text("Difficulty").perchHeading(23)
                    Picker("Difficulty", selection: preference(\.easy)) {
                        Text("Easy").tag(true)
                        Text("Normal").tag(false)
                    }.labelsHidden().pickerStyle(.segmented)
                    Text("Easy uses random choices. Normal includes lookalikes. Reviews bring back previous mix-ups.").foregroundColor(PerchPalette.ivory.opacity(0.72))
                    Text("Images per question").font(.headline)
                    Picker("Images per question", selection: preference(\.imageCount)) {
                        ForEach(1...5, id: \.self) { Text(String($0)).tag($0) }
                    }.labelsHidden().pickerStyle(.segmented)
                }.padding(18).frame(maxWidth: .infinity, alignment: .leading).perchGlass()
            }
            HStack {
                Text("Bird Groups").perchHeading(23)
                Spacer()
                Button("All Groups") { progress.groups.removeAll(); save() }.disabled(progress.groups.isEmpty)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 12)], spacing: 12) {
                ForEach(deck.groups) { group in
                    Button {
                        if !progress.groups.insert(group.id).inserted { progress.groups.remove(group.id) }
                        save()
                    } label: {
                        HStack {
                            Image(systemName: progress.groups.contains(group.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(PerchPalette.cream)
                            Text(group.name)
                            Spacer()
                            Text(String(group.speciesCount)).foregroundColor(PerchPalette.ivory.opacity(0.72))
                        }.contentShape(Rectangle())
                    }
                }
            }.buttonStyle(PerchButtonStyle(compact: true))
        }
    }

    private func mixups(_ deck: PerchCatalog) -> some View {
        let byID = Dictionary(uniqueKeysWithValues: deck.birds.map { ($0.id, $0.name) })
        var rows: [(String, Int)] = []
        for (actual, guesses) in progress.confusions ?? [:] {
            for (guess, times) in guesses {
                if let name = byID[actual], let other = byID[guess] {
                    rows.append(("\(name) mistaken for \(other)", times))
                }
            }
        }
        rows.sort { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }
        return Group {
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Most common mix-ups").bold()
                        Spacer()
                        Button("Practice mistakes") { start(deck, mode: .mistakes) }
                    }
                    ForEach(Array(rows.prefix(5)), id: \.0) { row in
                        HStack {
                            Text(row.0)
                            Spacer()
                            Text("×\(row.1)").monospacedDigit().foregroundColor(PerchPalette.cream)
                        }
                    }
                }.padding().perchCard()
            }
        }
    }

    private func reviewForecast(_ history: PerchProgress, birds: [PerchCatalog.Bird], now: Date) -> some View {
        let labels = ["Due now", "Next 24h", "Days 2–3", "Days 4–7"]
        var counts = [0,0,0,0]
        for bird in birds {
            guard let date = history.reviews?[bird.id]?.due else { continue }
            let days = date.timeIntervalSince(now) / 86400
            if days <= 7 { counts[days <= 0 ? 0 : days <= 1 ? 1 : days <= 3 ? 2 : 3] += 1 }
        }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Review forecast").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: compact ? 2 : 4)) {
                ForEach(labels.indices, id: \.self) { n in
                    VStack {
                        Text(String(counts[n])).font(.title2.bold()).foregroundColor(PerchPalette.cream)
                        Text(labels[n]).font(.caption)
                    }
                }
            }
        }.padding(14).perchGlass()
    }

    private func statistics(_ deck: PerchCatalog) -> some View {
        let progress = earStats ? earProgress : self.progress
        let numberWidth: CGFloat = compact ? 60 : 110
        let rows = deck.birds.filter { progress.scores[$0.id] != nil }.sorted { lhs, rhs in
            let a = ascending ? lhs : rhs
            let b = ascending ? rhs : lhs
            let x = progress.scores[a.id, default: .init()]
            let y = progress.scores[b.id, default: .init()]
            if order == .accuracy && x.accuracy != y.accuracy { return x.accuracy < y.accuracy }
            if order == .seen && x.total != y.total { return x.total < y.total }
            return a.name < b.name
        }
        let totals = progress.scores.values.reduce(into: PerchProgress.Score()) {
            $0.correct += $1.correct
            $0.total += $1.total
        }
        return VStack(spacing: 16) {
            TimelineView(.periodic(from: Date(), by: 60)) { time in
                missions(deck, now: time.date, showBadges: true)
            }
            Picker("Skill", selection: $earStats) {
                Text("By sight").tag(false)
                Text("By ear").tag(true)
            }.pickerStyle(.segmented).frame(maxWidth: 330)
                .onChange(of: earStats) { _ in statsSearch = ""; statsLimit = 30 }
            if rows.isEmpty {
                Text("No birds studied yet.").perchHeading(26).padding(.top, 50)
                Button("Start Practicing") {
                    if earStats { openPage(.explore) } else { beginPractice(deck) }
                }
            } else {
                Text("\(rows.count) species seen · \(totals.total) answers · \(totals.percentage) accuracy").font(.headline)
                reviewForecast(progress, birds: rows, now: Date())
                let weak = PerchCatalog.weaknesses(rows, progress)
                if !weak.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(earStats ? "Listening focus" : "Identification focus").bold()
                        ForEach(weak.prefix(3), id: \.name) { row in
                            HStack {
                                Text(row.name)
                                Spacer()
                                Text("\(row.score.correct)/\(row.score.total) · \(row.score.percentage)").monospacedDigit()
                            }
                        }
                    }.padding().perchCard()
                }
                if !earStats {
                    analytics(now: Date())
                    mixups(deck)
                }
                let filtered = statsSearch.isEmpty ? rows : rows.filter { $0.name.localizedCaseInsensitiveContains(statsSearch) }
                HStack {
                    Image(systemName: "magnifyingglass").accessibilityHidden(true)
                    TextField("Find a studied bird", text: $statsSearch)
                        .accessibilityLabel("Find a studied bird")
                        .onChange(of: statsSearch) { _ in statsLimit = 30 }
                    if !statsSearch.isEmpty {
                        Button { statsSearch = "" } label: { Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44) }
                            .accessibilityLabel("Clear search")
                    }
                }.padding(.horizontal).frame(minHeight: 46).perchCard()
                if filtered.isEmpty { Text("No matching birds") }
                HStack(spacing: 6) {
                    ForEach(Order.allCases, id: \.self) { column in
                        Button {
                            ascending = order == column ? !ascending : column == .species
                            order = column
                            selectionTick()
                        } label: {
                            HStack(spacing: 3) {
                                Text(column.rawValue).lineLimit(1).minimumScaleFactor(0.8)
                                if order == column {
                                    Image(systemName: ascending ? "arrow.up" : "arrow.down")
                                        .font(.caption2.bold())
                                }
                            }
                            .font(compact ? .caption.bold() : .subheadline.bold())
                            .foregroundStyle(order == column ? PerchPalette.cream : PerchPalette.ivory)
                            .frame(maxWidth: column == .species ? .infinity : numberWidth, minHeight: 44,
                                   alignment: column == .species ? .leading : .center)
                            .contentShape(Rectangle())
                        }
                        .accessibilityValue(order == column ? (ascending ? "Ascending" : "Descending") : "Unsorted")
                        .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.02))
                    }
                }
                .padding(.horizontal, compact ? 10 : 16)
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(filtered.prefix(statsLimit)) { bird in
                        if let score = progress.scores[bird.id] {
                            HStack(spacing: 6) {
                                VStack(alignment: .leading) {
                                    Text(bird.name).fixedSize(horizontal: false, vertical: true)
                                    Text(progress.mastery(bird.id).rawValue).font(.caption).foregroundColor(PerchPalette.cream)
                                    if let value = progress.reviews?[bird.id]?.recall(at: Date()) {
                                        HStack {
                                            ProgressView(value: value).tint(PerchPalette.gold).frame(maxWidth: 76)
                                            Text(value.formatted(.percent.precision(.fractionLength(0))) + " recall").font(.caption2)
                                        }
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading)
                                Text(String(score.total)).frame(width: numberWidth)
                                Text(score.percentage).frame(width: numberWidth)
                            }
                            .padding(.vertical, 4)
                            .overlay(Divider(), alignment: .bottom)
                        }
                    }
                }.monospacedDigit().padding(compact ? 10 : 16).perchCard()
                if filtered.count > statsLimit {
                    Button("Show more · \(statsLimit) of \(filtered.count)") { statsLimit += 30 }
                        .buttonStyle(PerchButtonStyle(compact: true))
                }
                Button(earStats ? "Clear listening progress" : "Clear visual progress", role: .destructive) { clearing = true }
                    .alert("Clear \(earStats ? "listening" : "visual") progress for this profile on this device?", isPresented: $clearing) {
                        Button("Cancel", role: .cancel) {}
                        Button("Clear", role: .destructive) {
                            if earStats { earProgress.clearHistory() } else { self.progress.clearHistory() }
                            save()
                        }
                    }
            }
        }
    }

    @ViewBuilder private var journal: some View {
        if let post = post {
            VStack(alignment: .leading, spacing: 14) {
                Text(post.date).font(.subheadline).foregroundColor(PerchPalette.gold)
                Text(post.title).perchHeading(36)
                Text(post.blurb).foregroundColor(PerchPalette.ivory.opacity(0.72))
                Divider()
                ForEach(Array(post.content.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                    if line.hasPrefix("#") {
                        Text(String(line.drop(while: { $0 == "#" || $0 == " " }))).perchHeading(24)
                    } else if !line.isEmpty {
                        let text = line.hasPrefix("- ") ? "• " + line.dropFirst(2) : line
                        Text((try? AttributedString(markdown: String(text))) ?? AttributedString(String(text)))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }.lineSpacing(5).padding(24).perchGlass()
            .environment(\.openURL, OpenURLAction { url in
                if url.host == "perch.study" { self.post = nil; openPage(.home); return .handled }
                return ["http", "https"].contains(url.scheme ?? "") ? .systemAction : .discarded
            })
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: compact ? 250 : 350), spacing: 16)], spacing: 16) {
                ForEach(posts) { article in
                    Button { returning = false; post = article } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(article.date).font(.caption).foregroundColor(PerchPalette.gold)
                            Text(article.title).perchHeading(24)
                            Text(article.blurb).font(.custom(CWorldFonts.poppins(), size: 14))
                            Text("Read more →").font(.subheadline.weight(.semibold)).foregroundColor(PerchPalette.cream)
                        }.padding(18).frame(maxWidth: .infinity, alignment: .leading).perchCard()
                    }.buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.01, pressedScale: 0.98, lift: 2))
                }
            }
        }
    }
}
import SceneKit

private struct StudyCoverage: View {
    let areas: [PerchAtlas.Region]
    let continents: [String: [String]]
    private var center: String {
        let covered = continents.keys.filter { name in
            areas.contains { continents[name]?.contains($0.country) == true }
        }
        if covered.count == 1 { return covered[0] }
        return covered.contains("South America") ? "Americas" : "Atlantic"
    }
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var arrived = false

    var body: some View {
        HStack {
            if !areas.isEmpty {
                let values = Dictionary(uniqueKeysWithValues: areas.map { ($0.id, GlobeStat(label: $0.name, level: 1)) })
                GlobeSurface(values: values, selected: "", layer: 0, target: nil, focus: arrived ? center : "",
                             revision: arrived ? 1 : 0, reduce: reduce, spin: false, hover: .constant(nil),
                             spinning: .constant(false), select: { _ in })
                    .frame(width: 240, height: 200).allowsHitTesting(false)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .onAppear { arrived = true }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Study coverage · \(areas.count) areas").bold()
                Text("Highlights show appearances in seasonal study lists. Actual ranges may extend beyond these areas.")
                Text(areas.map(\.name).joined(separator: ", ")).font(.caption)
            }
        }.padding(12).perchGlass()
    }
}

private struct PerchGlobe: View {
    let atlas: PerchAtlas
    let progress: PerchProgress
    let filter: PerchAtlas.Filter
    @Binding var region: String
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var hover: String?
    @State private var layer = 0
    @State private var focus = ""
    @State private var revision = 0
    @State private var spinning = true

    let mapHeight: CGFloat

    private func fly(_ id: String) {
        focus = id
        revision += 1
        spinning = false
        hover = nil
    }

    private var stats: [String: GlobeStat] {
        let month = filter.month(at: Date())
        return Dictionary(uniqueKeysWithValues: atlas.regions.map { place in
            let ids = (place.periods[String(month)] ?? []).filter {
                filter.habitat.isEmpty || atlas.habitats[$0]?.contains(filter.habitat) == true
            }
            let previous = Set(place.periods[String(month == 3 ? 12 : month - 3)] ?? [])
            let new = ids.filter { !previous.contains($0) }.count
            let learned = ids.filter { progress.mastery($0) == .mastered }.count
            let count = ids.count
            let value = [count, new, learned][layer]
            // Use a continuous scale, preserving distinctions above the old caps.
            let scale = [atlas.habitats.count, atlas.habitats.count, max(1, count)][layer]
            let recorded = ids.filter { atlas.recordings[$0] != nil }.count
            let label = "\(place.name) · \(count) species · \(recorded) with audio · \(new) seasonal additions · \(learned) mastered · \(Int((100 * Double(learned) / Double(max(1,count))).rounded()))%"
            let ratio = CGFloat(value) / CGFloat(max(1, scale))
            return (place.id, GlobeStat(label: label, level: sqrt(min(1, ratio))))
        })
    }

    var body: some View {
        let values = stats
        let target = atlas.regions.first { $0.id == (revision == 0 ? region : focus) }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Explore the atlas", systemImage: "globe.americas.fill").perchHeading(26)
                Spacer()
                if !reduce {
                    Button(spinning && region.isEmpty ? "Pause rotation" : "Rotate") {
                        if spinning && region.isEmpty { spinning = false }
                        else { region = ""; fly(""); spinning = true }
                    }
                }
            }
            Picker("Map layer", selection: $layer) {
                Text("Discover").tag(0)
                Text(mapHeight < 360 ? "Seasonal" : "Seasonal change").tag(1)
                Text("Mastery").tag(2)
            }.pickerStyle(.segmented)
            GlobeSurface(values: values, selected: region, layer: layer, target: target,
                         focus: revision == 0 ? region : focus, revision: revision, reduce: reduce, spin: spinning && region.isEmpty,
                         hover: $hover, spinning: $spinning, select: { id in
                region = id
                fly(id)
            })
            .frame(maxWidth: .infinity).frame(height: mapHeight).clipShape(RoundedRectangle(cornerRadius: 16))
            .background(RadialGradient(colors: [Color.teal.opacity(0.24), .clear], center: .center, startRadius: 30, endRadius: mapHeight * 0.58))
            .overlay(alignment: .bottom) {
                if let label = values[hover ?? region]?.label {
                    Text(label).font(.subheadline).monospacedDigit()
                        .padding(12).background(Color.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 14))
                        .padding(8).allowsHitTesting(false)
                }
            }
            .accessibilityLabel("Interactive bird atlas. Select a region using the menu below.")
            ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Button("World") { region = ""; fly("") }
                    .buttonStyle(PerchButtonStyle(prominent: region.isEmpty, compact: mapHeight < 360))
                ForEach((atlas.continentalLists ?? [:]).keys.sorted(), id: \.self) { name in
                    Button(name) { region = name; fly(name) }
                        .buttonStyle(PerchButtonStyle(prominent: region == name, compact: mapHeight < 360))
                }
                Spacer()
                if mapHeight >= 420 {
                    Text("Drag to turn · Pinch to zoom").font(.caption).lineLimit(2)
                }
            }

            .padding(.vertical, 3)
            }
            HStack {
                LinearGradient(colors: [Color(uiColor: PerchPalette.terrain(0)), Color(uiColor: PerchPalette.terrain(1))], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 68, height: 7).clipShape(Capsule())
                Text(["Brighter regions have more catalog species reported this season.",
                      "Brighter regions have more species newly on the list since last season. Sightings alone cannot confirm migration.",
                      "Brighter regions have a higher share of birds mastered by sight."][layer])
                    .font(.caption).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(20).perchGlass()
        .onChange(of: region) { id in
            if id.isEmpty { fly(""); spinning = true }
            else if !id.isEmpty && focus != id { fly(id) }
        }
    }
}

private struct GlobeStat: Equatable {
    let label: String
    let level: CGFloat
}

private struct GlobeSurface: UIViewRepresentable {
    let values: [String: GlobeStat]
    let selected: String
    let layer: Int
    let target: PerchAtlas.Region?
    let focus: String
    let revision: Int
    let reduce, spin: Bool
    @Binding var hover: String?
    @Binding var spinning: Bool
    let select: (String) -> Void

    func makeUIView(context: Context) -> EarthView { EarthView(frame: .zero, options: nil) }
    func updateUIView(_ view: EarthView, context: Context) { view.update(self) }

    final class EarthView: SCNView {
        private var lands: [PerchGlobeFrame.Land] = []
        private var framedSize = CGSize.zero
        private var manual = false

        override func layoutSubviews() {
            super.layoutSubviews()
            if let config = settings, bounds.size != framedSize {
                if manual {
                    framedSize = bounds.size
                    scheduleDetail()
                } else { frameSelection(config, animated: false) }
            }
        }

        private func frameSelection(_ config: GlobeSurface, animated: Bool) {
            guard bounds.width > 0, bounds.height > 0 else { return }
            framedSize = bounds.size
            let id = config.target?.id ?? config.focus
            let aspect = Double(bounds.width / bounds.height)
            let fit = lands.first { $0.id == id }.flatMap { land -> PerchGlobeFrame? in
                // Center on mainland France instead of framing French Guiana as well.
                let rings = id == "FR" ? land.rings.filter { ($0.first?.first ?? 0) > -10 } : land.rings
                return PerchGlobeFrame.fit(.init(id: id, rings: rings), aspect: aspect)
            }
            let frame: PerchGlobeFrame
            if id == "South America" {
                frame = .init(longitude: -60 * .pi / 180, latitude: -19 * .pi / 180, distance: 2.85)
            } else if id == "Africa" {
                frame = .init(longitude: 21 * .pi / 180, latitude: -3 * .pi / 180, distance: 2.95)
            } else if id == "Asia" {
                frame = .init(longitude: 96 * .pi / 180, latitude: 34 * .pi / 180, distance: 3.18)
            } else if id == "Oceania" {
                frame = .init(longitude: 151 * .pi / 180, latitude: -26 * .pi / 180, distance: 2.8)
            } else if id == "Americas" {
                frame = .init(longitude: -78 * .pi / 180, latitude: 12 * .pi / 180, distance: 3.25)
            } else if id == "Europe" {
                frame = .init(longitude: 10 * .pi / 180, latitude: 52 * .pi / 180, distance: 2.15)
            } else if id == "Atlantic" {
                frame = .init(longitude: -45 * .pi / 180, latitude: 48 * .pi / 180, distance: 3.25)
            } else {
                frame = fit ?? .init(longitude: -100 * .pi / 180, latitude: 35 * .pi / 180,
                                     distance: id == "North America" ? 2.75 : 3.25)
            }
            SCNTransaction.begin()
            SCNTransaction.animationDuration = animated && !config.reduce ? 0.68 : 0
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            // Absolute orientations avoid Euler angle ambiguity after the idle spin.
            earth.simdOrientation = simd_quatf(angle: -Float(frame.longitude), axis: [0, 1, 0])
            tilt.simdOrientation = simd_quatf(angle: Float(frame.latitude), axis: [1, 0, 0])
            lens.position.z = Float(frame.distance)
            SCNTransaction.commit()
            refreshDetail()
        }

        private let tilt = SCNNode(), earth = SCNNode(), lens = SCNNode()
        private var paths: [(String, UIBezierPath)] = []
        private var settings: GlobeSurface?
        private var lastHover: String?
        private let texture = CGSize(width: 3072, height: 1536)

        private func globeMesh(x: Range<Int>, y: Range<Int>) -> SCNGeometry {
            let rows = PerchMapPatch.rows, columns = PerchMapPatch.columns
            var points: [SCNVector3] = [], uv: [CGPoint] = [], indices: [Int32] = []
            let stride = Int32(x.count + 1)
            for j in y.lowerBound...y.upperBound {
                let lat = Float.pi * (0.5 - Float(j) / Float(rows))
                let radius: Float = j == 0 || j == rows ? 0 : cos(lat)
                for i in x.lowerBound...x.upperBound {
                    // Identical vertices on both sides of the longitude seam.
                    let lon = Float.pi * (2 * Float(i % columns) / Float(columns) - 1)
                    points.append(SCNVector3(radius * sin(lon), sin(lat), radius * cos(lon)))
                    uv.append(CGPoint(x: CGFloat(i - x.lowerBound) / CGFloat(x.count),
                                      y: CGFloat(j - y.lowerBound) / CGFloat(y.count)))
                    if j < y.upperBound && i < x.upperBound {
                        let a = Int32(points.count - 1)
                        if j != 0 { indices += [a, a+stride, a+1] }
                        if j != rows - 1 { indices += [a+1, a+stride, a+stride+1] }
                    }
                }
            }
            return SCNGeometry(sources: [.init(vertices: points), .init(normals: points), .init(textureCoordinates: uv)],
                               elements: [.init(indices: indices, primitiveType: .triangles)])
        }

        private func prepare() {
            let world = SCNScene()
            scene = world
            backgroundColor = .clear
            isOpaque = false
            lens.camera = SCNCamera()
            lens.camera?.fieldOfView = 40
            lens.camera?.projectionDirection = .vertical
            lens.camera?.zNear = 0.001
            lens.camera?.zFar = 12
            lens.position.z = 3.25
            world.rootNode.addChildNode(lens)
            pointOfView = lens
            world.rootNode.addChildNode(tilt)
            tilt.addChildNode(earth)
            let mesh = globeMesh(x: 0..<PerchMapPatch.columns, y: 0..<PerchMapPatch.rows)
            let surface = SCNMaterial()
            surface.lightingModel = .lambert
            mesh.materials = [surface]
            surface.diffuse.maxAnisotropy = 8
            surface.diffuse.mipFilter = .linear
            earth.geometry = mesh
            earth.categoryBitMask = 1
            detail.categoryBitMask = 2
            detail.renderingOrder = 2
            earth.addChildNode(detail)
            outline.categoryBitMask = 2
            outline.renderingOrder = 3
            outline.scale = SCNVector3(1.0002, 1.0002, 1.0002)
            earth.addChildNode(outline)
            autoenablesDefaultLighting = true
            if let file = Bundle.main.url(forResource: "globe", withExtension: "json", subdirectory: "perch"),
               let data = try? Data(contentsOf: file),
               let shapes = try? JSONDecoder().decode([PerchGlobeFrame.Land].self, from: data) {
                lands = shapes
                for land in shapes {
                    let path = UIBezierPath()
                    path.lineJoinStyle = .round
                    for ring in land.rings {
                        for (i, pair) in ring.enumerated() {
                            let point = CGPoint(x: (180 + CGFloat(pair[0])) * texture.width / 360, y: (90 - CGFloat(pair[1])) * texture.height / 180)
                            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                        }
                        path.close()
                    }
                    paths.append((land.id, path))
                }
            }
            addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(turn)))
            addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(zoom)))
            addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(pick)))
            addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(inspect)))
        }

        func update(_ config: GlobeSurface) {
            let old = settings
            settings = config
            if old == nil { prepare() }
            let repaint = old?.values != config.values || old?.selected != config.selected || old?.layer != config.layer
            if repaint {
                paint(config)
            }
            let rotate = config.spin && !config.reduce && config.hover == nil
            if !rotate && (!manual || old?.revision != config.revision) { freeze() }
            if old?.revision != config.revision || old?.target?.id != config.target?.id {
                manual = false
                frameSelection(config, animated: old != nil)
            } else if repaint || old?.spin != config.spin {
                refreshDetail()
            }
            if rotate && !earth.hasActions {
                detail.childNodes.forEach { $0.removeFromParentNode() }
                earth.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 180)))
            }
        }

        private let detail = SCNNode()
        // Only these cells sample the detailed map. Off-patch cells keep the
        // base texture, including when the camera is travelling or spinning.
        private func scheduleDetail() {
            NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(refreshDetail), object: nil)
            perform(#selector(refreshDetail), with: nil, afterDelay: 0.10)
        }

        @objc private func refreshDetail() {
            detail.childNodes.forEach { $0.removeFromParentNode() }
            guard let config = settings, bounds.height > 0, bounds.width > 0,
                  lens.position.z < 2.55, !earth.hasActions else { return }
            let center = earth.simdWorldOrientation.inverse.act(SIMD3<Float>(0, 0, 1))
            let half = Double(lens.position.z - 1) * PerchGlobeFrame.slope
            let regions = PerchMapPatch.visible(
                longitude: atan2(Double(center.x), Double(center.z)),
                latitude: asin(Double(max(-1, min(1, center.y)))),
                halfHeight: half * 1.4, aspect: Double(bounds.width / bounds.height))
            let columns = regions.reduce(0) { $0 + $1.x.count }
            for region in regions {
                addDetail(region, fraction: CGFloat(region.x.count) / CGFloat(columns), config: config)
            }
        }

        private func addDetail(_ region: PerchMapPatch, fraction: CGFloat, config: GlobeSurface) {
            let dx = texture.width / CGFloat(PerchMapPatch.columns)
            let dy = texture.height / CGFloat(PerchMapPatch.rows)
            let rect = CGRect(x: CGFloat(region.x.lowerBound) * dx, y: CGFloat(region.y.lowerBound) * dy,
                              width: CGFloat(region.x.count) * dx, height: CGFloat(region.y.count) * dy)
            let display = max(1, contentScaleFactor)
            let pixels = CGSize(width: max(16, ceil(min(3072, bounds.width * display * 1.4) * fraction)),
                                height: min(2048, ceil(bounds.height * display * 1.4)))
            let material = SCNMaterial()
            material.lightingModel = .lambert
            material.diffuse.contents = mapImage(config, rect: rect, pixels: pixels)
            material.diffuse.mipFilter = .linear
            material.diffuse.maxAnisotropy = 8
            material.readsFromDepthBuffer = false
            material.writesToDepthBuffer = false
            let node = SCNNode(geometry: globeMesh(x: region.x, y: region.y))
            node.geometry?.materials = [material]
            node.categoryBitMask = 2
            node.renderingOrder = 2
            detail.addChildNode(node)
        }

        private func paint(_ config: GlobeSurface) {
            earth.geometry?.firstMaterial?.diffuse.contents = mapImage(
                config, rect: CGRect(origin: .zero, size: texture), pixels: texture)
        }

        private func mapImage(_ config: GlobeSurface, rect: CGRect, pixels: CGSize) -> UIImage {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.preferredRange = .standard
            format.opaque = true
            let sx = pixels.width / rect.width, sy = pixels.height / rect.height
            let line = pixels == texture ? 1 : max(1, contentScaleFactor * 0.85) / sqrt(sx * sy)
            return UIGraphicsImageRenderer(size: pixels, format: format).image { renderer in
                let ctx = renderer.cgContext
                let canvas = CGRect(origin: .zero, size: pixels)
                UIColor(red: 0.105, green: 0.145, blue: 0.17, alpha: 1).setFill()
                ctx.fill(canvas)
                ctx.scaleBy(x: sx, y: sy)
                ctx.translateBy(x: -rect.minX, y: -rect.minY)
                let visible = rect.insetBy(dx: -3 * line, dy: -3 * line)
                for (id, path) in paths where path.bounds.intersects(visible) {
                    if let value = config.values[id] {
                        PerchPalette.terrain(value.level).setFill()
                    } else { UIColor(red: 0.29, green: 0.28, blue: 0.26, alpha: 1).setFill() }
                    path.fill()
                    UIColor(white: 0, alpha: 0.45).setStroke()
                    path.lineWidth = line
                    path.stroke()
                }
                if let path = paths.first(where: { $0.0 == config.selected })?.1 {
                    UIColor(PerchPalette.ivory).setStroke()
                    path.lineWidth = line * 2.5
                    path.stroke()
                }
            }
        }

        private func freeze() {
            if earth.hasActions {
                let pose = earth.presentation.orientation
                earth.removeAllActions()
                earth.orientation = pose
            }
        }
        private func identify(_ gesture: UIGestureRecognizer) -> String? {
            guard let hit = hitTest(gesture.location(in: self), options: [.categoryBitMask: 1]).first else { return nil }
            let uv = hit.textureCoordinates(withMappingChannel: 0)
            let p = CGPoint(x: uv.x * texture.width, y: uv.y * texture.height)
            let global = settings?.selected.isEmpty == true && settings?.focus.isEmpty == true && !manual
            return paths.reversed().first { id, path in
                (!global || !id.hasPrefix("US-")) && settings?.values[id] != nil && path.bounds.contains(p) && path.contains(p)
            }?.0
        }
        private let outline = SCNNode()
        private func border(_ land: PerchGlobeFrame.Land) -> SCNGeometry {
            var points: [SCNVector3] = []
            var indices: [Int32] = []
            for ring in land.rings where ring.count > 2 {
                let start = Int32(points.count)
                for pair in ring {
                    let lon = Float(pair[0] * .pi / 180), lat = Float(pair[1] * .pi / 180)
                    let i = Int32(points.count)
                    points.append(SCNVector3(cos(lat)*sin(lon), sin(lat), cos(lat)*cos(lon)))
                    indices += [i, i + 1]
                }
                indices[indices.count - 1] = start
            }
            let line = SCNGeometry(sources: [.init(vertices: points)], elements: [.init(indices: indices, primitiveType: .line)])
            let material = SCNMaterial()
            material.lightingModel = .constant
            material.diffuse.contents = UIColor(PerchPalette.cream)
            line.materials = [material]
            return line
        }

        @objc private func inspect(_ sender: UIHoverGestureRecognizer) {
            let id = sender.state == .ended || sender.state == .cancelled ? nil : identify(sender)
            if id != lastHover {
                lastHover = id
                settings?.hover = id
                outline.geometry = nil
                if let id = id, let shape = lands.first(where: { $0.id == id }) {
                    outline.geometry = border(shape)
                }
            }
        }
        @objc private func pick(_ sender: UITapGestureRecognizer) {
            if let id = identify(sender) { settings?.select(id) }
        }
        @objc private func turn(_ sender: UIPanGestureRecognizer) {
            freeze()
            manual = true
            settings?.spinning = false
            let delta = sender.translation(in: self)
            sender.setTranslation(.zero, in: self)
            let speed = max(0.00001, (lens.position.z - 1) / Float(max(1, bounds.height)))
            earth.simdOrientation = simd_quatf(angle: Float(delta.x) * speed, axis: [0, 1, 0]) * earth.simdOrientation
            tilt.eulerAngles.x = min(.pi/2, max(-.pi/2, tilt.eulerAngles.x + Float(delta.y) * speed))
            if sender.state == .ended && settings?.reduce == false {
                let angle = max(-0.5, min(0.5, Float(sender.velocity(in: self).x) * speed * 0.13))
                let glide = SCNAction.rotateBy(x: 0, y: CGFloat(angle), z: 0, duration: 0.32)
                glide.timingMode = .easeOut
                earth.runAction(glide)
                perform(#selector(refreshDetail), with: nil, afterDelay: 0.36)
            } else { scheduleDetail() }
        }
        @objc private func zoom(_ sender: UIPinchGestureRecognizer) {
            freeze()
            manual = true
            settings?.spinning = false
            lens.position.z = min(4, max(1.014, 1 + (lens.position.z - 1) / Float(sender.scale)))
            sender.scale = 1
            scheduleDetail()
        }
    }
}
