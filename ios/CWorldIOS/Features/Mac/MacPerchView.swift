import SwiftUI
import ImageIO
import UIKit
#if os(iOS) && !targetEnvironment(macCatalyst)
import CoreHaptics
#endif
#if targetEnvironment(macCatalyst)
import AppKit
#else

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

// iOS and Catalyst share the same silent 2160p HEVC resources.
private let woodlandFolder = "Perch4K"

private struct HabitatEntry: Codable, Equatable {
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

    // Both resolutions of the atlas and the key use the same sRGB stops.
    static func terrain(_ level: CGFloat, layer: Int) -> UIColor {
        let colors: [(CGFloat, CGFloat, CGFloat)]
        switch layer {
        case 1: colors = [(0.35,0.47,0.39), (0.88,0.62,0.31), (1,0.91,0.55)]
        case 2: colors = [(0.22,0.42,0.41), (0.24,0.74,0.60), (0.77,1,0.81)]
        default: colors = [(0.14,0.44,0.35), (0.41,0.72,0.43), (0.86,0.91,0.54)]
        }
        let t = min(1, max(0, level)) * 2
        let i = min(1, Int(t)), u = t - CGFloat(i)
        let a = colors[i], b = colors[i+1]
        return UIColor(red: a.0 + (b.0-a.0)*u, green: a.1 + (b.1-a.1)*u, blue: a.2 + (b.2-a.2)*u, alpha: 1)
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
                // The publisher calls the 4K rendition "mac". Keep older mobile-only releases playable.
                let tier = (0...entry.species.count).allSatisfy { entry.hashes["mac-\($0).mp4"] != nil }
                    ? "mac" : "mobile"
                let clearing = try await store.asset(habitat, entry, tier + "-0.mp4")
                // One unavailable visit must not block the other birds in this release.
                var visits: [URL] = []
                var pending = (1...entry.species.count).shuffled()
                for pass in 0...2 {
                    if pass > 0 { try await Task.sleep(for: .seconds(pass == 1 ? 5 : 30)) }
                    var failed: [Int] = []
                    for i in pending {
                        try Task.checkCancellation()
                        do {
                            let url = try await store.asset(habitat, entry, tier + "-" + String(i) + ".mp4")
                            try Task.checkCancellation()
                            visits.append(url)
                            files = HabitatFiles(clearing: clearing, visits: visits)
                        } catch {
                            try Task.checkCancellation()
                            failed.append(i)
                        }
                    }
                    if failed.isEmpty { break }
                    pending = failed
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

    private let prefetchSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.allowsCellularAccess = false
        config.allowsExpensiveNetworkAccess = false
        config.allowsConstrainedNetworkAccess = false
        config.timeoutIntervalForRequest = 8
        return URLSession(configuration: config)
    }()

    func load(_ file: String, prefetch: Bool = false) async throws -> Data {
        try Task.checkCancellation()
        guard let hash = hashes[file] else { throw URLError(.fileDoesNotExist) }
        let transferKey = prefetch ? "prefetch/" + hash : hash
        if let task = pending[hash] ?? pending[transferKey] { return try await task.value }
        let local = folder.appendingPathComponent(hash)
        if let data = try? Data(contentsOf: local), SHA256.hash(data: data).hexString == hash {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: local.path)
            return data
        }
        let session = prefetch ? prefetchSession : self.session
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
        pending[transferKey] = task
        defer { pending[transferKey] = nil }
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
                // Match the web fingerprint's soft knee so adjacent loud bins stay distinct.
                let db: Float = 10 * log10(max(1e-10, power))
                let intensity: Float = db <= -32 ? max(0, (db + 82) / 64) : min(1, 1 + db * 7 / 1024)
                let i = ((height-k)*width+x)*4
                let glow = intensity * intensity
                pixels[i] = UInt8(min(255, 28 + 315 * glow))
                pixels[i+1] = UInt8(21 + 210 * glow)
                pixels[i+2] = UInt8(19 + 135 * glow * glow)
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
    private static let spectra = NSCache<NSString, CachedSpectrum>()
    private final class CachedSpectrum {
        let value: SongSpectrum
        init(_ value: SongSpectrum) { self.value = value }
    }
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
                if let hit = Self.spectra.object(forKey: id as NSString) {
                    self.spectrum = hit.value
                    return
                }
                let job = Task.detached(priority: .utility) { try? SongSpectrum.render(bytes) }
                self.analysis = job
                let result = await job.value
                guard !Task.isCancelled, self.current == id else { return }
                if let result {
                    Self.spectra.totalCostLimit = 8 * 1024 * 1024
                    Self.spectra.setObject(CachedSpectrum(result), forKey: id as NSString,
                        cost: result.image.bytesPerRow * result.image.height)
                }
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

private struct PlaybackKey: ViewModifier {
    let enabled: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if enabled { content.keyboardShortcut(.space, modifiers: []) } else { content }
    }
}

private struct SongFingerprint: View {
    let spectrum: SongSpectrum
    let fraction: Double
    let duration: Double
    let focus: PerchAtlas.Focus?
    let phrase: ClosedRange<Double>?
    let photo: String?
    let height: CGFloat
    let seek: (Double) -> Void
    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1
    @State private var dragOrigin: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var scale: CGFloat { min(4, max(1, zoom * pinch)) }

    private func plot(_ size: CGSize) -> some View {
        let width = max(1, size.width)
        let full = width * scale
        let x = CGFloat(fraction) * full
        let start = dragOrigin ?? min(full - width, max(0, x - width / 2))
        let cursor = min(width - 1, max(1, x - start))
        return ZStack(alignment: .leading) {
            Color.black
            if let photo {
                PerchImage(file: "photos/" + photo, fill: true)
                    .frame(width: width, height: size.height).clipped().opacity(0.42)
                    .accessibilityHidden(true)
            }
            Image(decorative: spectrum.image, scale: 1).resizable()
                .frame(width: full, height: size.height).offset(x: -start)
                .blendMode(.screen)
            Rectangle().fill(Color.black.opacity(0.28)).frame(width: width - cursor).offset(x: cursor)
            if let focus, phrase == nil, focus.start >= 0, focus.end <= duration, focus.start < focus.end {
                Rectangle().fill(PerchPalette.gold.opacity(0.12))
                    .overlay(Rectangle().strokeBorder(PerchPalette.gold.opacity(0.7)))
                    .frame(width: full * (focus.end - focus.start) / duration)
                    .offset(x: full * focus.start / duration - start)
            }
            if let phrase {
                Rectangle().fill(PerchPalette.cream.opacity(0.18))
                    .frame(width: full * (phrase.upperBound - phrase.lowerBound) / duration)
                    .offset(x: full * phrase.lowerBound / duration - start)
            }
            if !reduce {
                LinearGradient(colors: [.clear, PerchPalette.gold.opacity(0.38), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 36).offset(x: cursor - 18).blendMode(.screen)
            }
            Rectangle().fill(PerchPalette.cream).frame(width: 2).offset(x: cursor - 1)
        }
        .frame(width: width, height: size.height, alignment: .leading)
        .compositingGroup().clipShape(RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
        .gesture(MagnifyGesture().updating($pinch) { value, state, _ in state = value.magnification }
            .onEnded { zoom = min(4, max(1, zoom * $0.magnification)) })
        .simultaneousGesture(SpatialTapGesture().onEnded { seek((start + $0.location.x) / full) })
        .simultaneousGesture(DragGesture(minimumDistance: 6)
            .onChanged { event in
                guard pinch == 1, abs(event.translation.width) > abs(event.translation.height) else { return }
                if dragOrigin == nil { dragOrigin = start }
                seek((start + event.location.x) / full)
            }
            .onEnded { _ in dragOrigin = nil })
    }

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 6) {
                Text("Song fingerprint").fontWeight(.semibold)
                Spacer(minLength: 2)
                Text(String(format: "0–%.1f kHz", spectrum.topKHz)).foregroundStyle(PerchPalette.ivory.opacity(0.74))
                Button { zoom = zoom < 2 ? 2 : zoom < 4 ? 4 : 1 } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus.magnifyingglass")
                        Text(String(format: "%g×", (scale * 10).rounded() / 10))
                    }.frame(minWidth: 48, minHeight: 32).contentShape(Rectangle())
                }.buttonStyle(MacInteractiveButtonStyle()).accessibilityLabel("Change fingerprint zoom")
                    .accessibilityValue(String(format: "%.1f times", scale)).help("Zoom around the playhead")
            }.font(.caption).foregroundStyle(PerchPalette.cream)
            GeometryReader { geo in plot(geo.size) }.frame(height: height)
        }
    }
}

private struct RecordingMeter: View {
    @State private var inView = true
    @Environment(\.scenePhase) private var phase
    @ObservedObject var audio: PerchAudio
    let clip: String
    let large: Bool
    var practice = false
    var photo: String?
    var level = 0
    var focus: PerchAtlas.Focus?
    @Environment(\.accessibilityReduceMotion) private var reduce

    private func clock(_ seconds: Double) -> String {
        String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }

    var body: some View {
        let active = audio.current == clip
        let running = active && audio.playing
        let duration = active ? audio.duration : 0
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !running || !inView || phase != .active)) { _ in
            let seconds = active ? min(duration, max(0, audio.position)) : 0
            let fraction = duration > 0 ? seconds / duration : 0
            let levels = running && !reduce ? audio.levels(at: seconds) : []
            VStack(spacing: 2) {
                if active, level == 0, duration > 0, let spectrum = audio.spectrum {
                    SongFingerprint(spectrum: spectrum, fraction: fraction, duration: duration,
                                    focus: focus, phrase: audio.phrase, photo: photo,
                                    height: practice ? (large ? 90 : 74) : 88,
                                    seek: { audio.seek(to: $0) }).id(clip)
                }
                if level < 2 {
                HStack(spacing: large ? 4 : 3) {
                    ForEach(0..<9, id: \.self) { i in
                        let height = levels.isEmpty ? CGFloat([2,5,3,7,9,6,3,5,2][i]) / 10 : levels[i]
                        Capsule().fill(PerchPalette.cream)
                            .frame(width: large ? 5 : 3, height: 4 + height * (practice ? (large ? 30 : 22) : 26))
                    }
                }
                .frame(height: practice ? (large ? 36 : 26) : 32)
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
        .onGeometryChange(for: Bool.self) { proxy in
            let bounds = proxy.frame(in: .scrollView)
            return bounds.maxY > 0 && bounds.minY < (proxy.bounds(of: .scrollView)?.height ?? .infinity)
        } action: { inView = $0 }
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
        .buttonStyle(MacInteractiveButtonStyle())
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
    private let thumbnails = NSCache<NSString, UIImage>()
    private var warming: Set<String> = []
    private var speculativeKeys = Set<String>()
    func clearMemory() {
        ready.removeAllObjects()
        thumbnails.removeAllObjects()
    }

    func prefetch(_ files: [String]) async {
        guard !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
        // One speculative transfer at a time. A speculative failure must never fail a visible request.
        for file in files {
            guard !Task.isCancelled else { return }
            if cached(file, thumbnail: true) != nil || pending["thumb/" + file] != nil || !warming.isEmpty { continue }
            warming.insert(file)
            _ = await image(file, thumbnail: true, prefetch: true)
            warming.remove(file)
        }
    }
    private var pending: [String: Task<UIImage?, Never>] = [:]

    private init() {
        thumbnails.countLimit = 36
        thumbnails.totalCostLimit = 24 * 1024 * 1024
        ready.countLimit = 12
        ready.totalCostLimit = 32 * 1024 * 1024
    }

    func cached(_ file: String, thumbnail: Bool = false) -> UIImage? {
        (thumbnail ? thumbnails : ready).object(forKey: file as NSString)
    }

    func image(_ file: String, thumbnail: Bool = false, prefetch: Bool = false) async -> UIImage? {
        if let image = cached(file, thumbnail: thumbnail) { return image }
        let key = thumbnail ? "thumb/" + file : file
        if let request = pending[key] {
            let speculative = warming.contains(file) || speculativeKeys.contains(key)
            if let result = await request.value { return result }
            guard speculative && !prefetch else { return nil }
        }
        guard !Task.isCancelled else { return nil }
        let request = Task.detached(priority: prefetch ? .utility : Task.currentPriority) { () -> UIImage? in
            guard let bytes = try? await PerchMedia.shared.load(file, prefetch: prefetch) else { return nil }
            if thumbnail, let source = CGImageSourceCreateWithData(bytes as CFData, nil) {
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 576,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true
                ]
                if let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                    return UIImage(cgImage: cg)
                }
            }
            guard let image = UIImage(data: bytes) else { return nil }
            return image.preparingForDisplay() ?? image
        }
        if prefetch { speculativeKeys.insert(key) }
        pending[key] = request
        let image = await request.value
        if pending[key] == request { pending[key] = nil; speculativeKeys.remove(key) }
        if let image, let cg = image.cgImage {
            (thumbnail ? thumbnails : ready).setObject(image, forKey: file as NSString, cost: cg.bytesPerRow * cg.height)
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

private struct BirdPhotoPlaceholder: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var pulse = false
    var body: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(PerchPalette.ivory.opacity(pulse ? 0.11 : 0.045))
            .overlay { Image(systemName: "bird.fill").font(.title2).foregroundStyle(.white.opacity(0.22)) }
            .onAppear {
                if !reduce && !ProcessInfo.processInfo.isLowPowerModeEnabled {
                    withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
                }
            }
            .allowsHitTesting(false).accessibilityLabel("Loading photo")
    }
}

private struct PerchImage: View {
    let file: String
    var fill = false
    var fitThumbnail = false
    var mark: FieldGuide.Mark?
    var challenge: FieldGuide.Mark?
    var onGuess: ((Bool) -> Void)?
    @State private var image: UIImage?
    @State private var failed = false
    @State private var retry = 0

    var body: some View {
        Group {
            if let image = image ?? PerchPhotos.shared.cached(file, thumbnail: fill) {
                Image(uiImage: image).resizable().aspectRatio(contentMode: fill && !fitThumbnail ? .fill : .fit)
                    .frame(maxWidth: fitThumbnail ? .infinity : nil, maxHeight: fitThumbnail ? .infinity : nil)
                    .background {
                        if fitThumbnail {
                            Image(uiImage: image).resizable().scaledToFill().blur(radius: 8).opacity(0.52)
                        }
                    }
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
            } else if failed && fill {
                Image(systemName: "photo").foregroundStyle(PerchPalette.ivory.opacity(0.55))
                    .accessibilityLabel("Photo unavailable")
            } else if failed {
                Button("Retry photo") { retry += 1 }.buttonStyle(PerchButtonStyle(compact: true))
            } else {
                BirdPhotoPlaceholder()
            }
        }
        .task(id: file + String(retry)) {
            image = nil
            failed = false
            let loaded = await PerchPhotos.shared.image(file, thumbnail: fill)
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

// Snap only between the two home sections. Leave overflow in the second section
// freely scrollable when quests, practice options or larger text need more room.
private struct HomeStops: ScrollTargetBehavior {
    let enabled: Bool
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let height = context.containerSize.height
        guard enabled, height > 0 else { return }
        if context.contentSize.height <= height * 2 + 1 {
            PagingScrollTargetBehavior().updateTarget(&target, context: context)
            return
        }
        // Expanded tools may extend beyond the second page. Only snap across the seam.
        let fromCover = context.originalTarget.rect.minY < height / 2
        guard fromCover || target.rect.minY < height else { return }
        target.rect.origin.y = target.rect.minY < height * (fromCover ? 0.28 : 0.72) ? 0 : height
    }
}

private struct PhoneHomeTrack<Cover: View, Tools: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var coverHeight: CGFloat = 0
    @ViewBuilder let cover: () -> Cover
    @ViewBuilder let tools: (CGSize) -> Tools

    var body: some View {
        GeometryReader { viewport in
            let h = max(1, viewport.size.height)
            let snap = h >= 385 && !voiceOver && !typeSize.isAccessibilitySize && coverHeight <= h + 1
            let tracked = snap && !reduced
            ScrollView {
                VStack(spacing: 0) {
                    cover()
                        .frame(maxWidth: 480, minHeight: max(0, h - 16), alignment: .topLeading)
                        .padding(.vertical, 8)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { coverHeight = $0 }
                        .visualEffect { view, geo in
                            let distance = -geo.frame(in: .scrollView).minY / h
                            let t = tracked ? min(1, max(0, distance / 0.58)) : 0
                            let eased = t * t * (3 - 2 * t)
                            return view.opacity(1 - eased).scaleEffect(1 - 0.07 * eased, anchor: .bottom)
                                .offset(y: -18 * eased)
                        }
                    tools(viewport.size)
                        .padding(.horizontal, 14).padding(.vertical, 14)
                        .frame(maxWidth: 480, minHeight: max(0, h - 12), alignment: .top)
                        .perchGlass()
                        .padding(.vertical, 6)
                        .visualEffect { view, geo in
                            let t = tracked ? min(1, max(0, 1 - geo.frame(in: .scrollView).minY / h)) : 1
                            let eased = t * t * (3 - 2 * t)
                            return view.opacity(min(1, 2.5 * t)).scaleEffect(0.91 + 0.09 * eased, anchor: .top)
                                .offset(y: 24 * (1 - eased))
                        }
                }
                .frame(maxWidth: .infinity).padding(.horizontal, 6)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(HomeStops(enabled: snap))
        }
    }
}

private struct StreakRibbon: View {
    let replay: () -> Void
    let report: BirdMissions
    let compact: Bool
    var panelHeight: CGFloat = 0
    private var scrollReveal: Bool { panelHeight > 0 }
    private var roomy: Bool { panelHeight >= 550 }
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var visible = false
    private var active: Bool { report.week[report.weekday] }
    private var lit: Bool { visible || reduced }
    private let ember = Color(red: 1, green: 0.59, blue: 0.29)
    private let honey = Color(red: 1, green: 0.83, blue: 0.48)

    private var count: some View {
        HStack(spacing: 12) {
            Image(systemName: "flame.fill").font(.system(size: roomy ? 40 : 30, weight: .bold))
                .foregroundStyle(LinearGradient(colors: [honey, ember], startPoint: .top, endPoint: .bottom))
                .shadow(color: ember.opacity(active ? 0.5 : 0), radius: 8)
                .scaleEffect(lit ? 1 : 0.48).rotationEffect(.degrees(lit ? 0 : -18))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(report.streak) day streak").font(.system(size: roomy ? 27 : 21, weight: .heavy, design: .rounded))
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
        return VStack(spacing: scrollReveal ? 10 : 7) {
            Text(label).font(.caption.bold()).foregroundColor(today ? honey : PerchPalette.ivory.opacity(0.75))
            ZStack {
                if i > 0 {
                    GeometryReader { cell in
                        let span = max(0, cell.size.width - 24)
                        Rectangle().fill(Color.white.opacity(0.11))
                            .overlay(alignment: .leading) {
                                Rectangle().fill(ember).scaleEffect(x: connected && (lit || scrollReveal) ? 1 : 0, anchor: .leading)
                            }.frame(width: span, height: 4).offset(x: -span/2, y: 13)
                    }
                }
                Circle().fill(Color(red: 0.21, green: 0.18, blue: 0.15))
                    .overlay {
                        if done {
                            Circle().fill(LinearGradient(colors: [honey,ember], startPoint: .top, endPoint: .bottom))
                                .overlay(Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundColor(.black))
                                .scaleEffect(lit || scrollReveal ? 1 : 0.01)
                        } else if today { Circle().fill(honey).padding(9) }
                    }
                    .frame(width: 26, height: 26)
                    .overlay(Circle().stroke(today ? honey : .clear, lineWidth: 1.5).padding(-3))
                    .shadow(color: today && done ? ember.opacity(0.45) : .clear, radius: 6)
            }.frame(maxWidth: .infinity).frame(height: 30)
        }
        .visualEffect { [animate = scrollReveal && !reduced] view, geo in
            let depth = geo.bounds(of: .scrollView)?.maxY ?? 400
            let t = animate ? min(1, max(0, (depth - 12 - CGFloat(i) * 16) / 90)) : 1
            let ease = t * t * (3 - 2 * t)
            return view.opacity(ease).scaleEffect(0.68 + 0.32 * ease + 0.12 * sin(t * .pi))
                .offset(y: 12 * (1 - ease))
        }
        .animation(reduced || !visible ? nil : .spring(response: 0.42, dampingFraction: 0.68).delay(0.10 + Double(i)*0.065), value: visible)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label + (today ? ", today" : "") + (done ? ", studied" : ", no practice"))
    }

    var body: some View {
        BirdBrainStack(vertical: compact, spacing: roomy ? min(40, 18 + (panelHeight - 550) * 0.12) : 16) {
            if active {
                Button(action: replay) { count.contentShape(Rectangle()) }
                    .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.015, pressedScale: 0.97))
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
        .frame(maxWidth: .infinity)
        .padding(.horizontal, scrollReveal ? 12 : 16)
        .padding(.vertical, roomy ? min(36, 16 + (panelHeight - 550) * 0.10) : 16)
        .background {
            if scrollReveal {
                RadialGradient(colors: [ember.opacity(active ? 0.22 : 0.12), .clear],
                               center: .topLeading, startRadius: 0, endRadius: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
            }
        }
        .background(LinearGradient(colors: [ember.opacity(0.16), Color.white.opacity(0.035)], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(ember.opacity(0.22)))
        .onAppear { if !scrollReveal { visible = true } }
        .background {
            if scrollReveal {
                GeometryReader { proxy in
                    let depth = proxy.bounds(of: .scrollView)?.maxY ?? proxy.size.height
                    // Start when the day row enters; rearm only after returning to the lesson.
                    let phase = depth >= min(128, proxy.size.height * 0.65) ? 1 : depth <= 0 ? -1 : 0
                    Color.clear.onChange(of: phase, initial: true) { _, next in
                        if next != 0 { visible = next > 0 }
                    }
                }
            }
        }
    }
}

private struct DiscoveryReveal: ViewModifier {
    let enabled: Bool
    @State private var revealed = false
    func body(content: Content) -> some View {
        content.saturation(enabled && !revealed ? 0 : 1)
            .overlay { if enabled { GildedSweep(lit: revealed).clipShape(RoundedRectangle(cornerRadius: 16)) } }
            .onAppear { if enabled { withAnimation(.easeOut(duration: 0.85)) { revealed = true } } }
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


private struct GildedSweep: View {
    let lit: Bool
    var body: some View {
        GeometryReader { proxy in
            LinearGradient(colors: [.clear, PerchPalette.cream.opacity(0.48), .clear],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: proxy.size.width * 0.28, height: proxy.size.height * 1.6)
                .rotationEffect(.degrees(17))
                .offset(x: proxy.size.width * (lit ? 1.4 : -0.8), y: -proxy.size.height * 0.3)
        }.clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
}


private struct BirdCirclePanel: View {
    let client: CWorldAPIClient?
    let pins: [BirdMissions.Goal]
    @State private var data: CircleResponse?
    @State private var waiting = false
    @State private var message = ""
    @State private var code = ""
    @State private var leaving = false
    @State private var removing: CircleResponse.Member?
    private func send(_ action: String, _ value: String = "") {
        guard let client, !waiting else { return }
        waiting = true
        message = ""
        Task { @MainActor in
            defer { waiting = false }
            do {
                data = try await client.birdCircle(action, value)
                if action == "request" || action == "leave" { code = "" }
            } catch {
                message = action == "request" ? "Check the code. Invites expire after 24 hours." : "Friends unavailable. Check your profile and connection."
            }
        }
    }
    private func title(_ id: String?) -> String {
        pins.first { $0.id == id }?.title ?? ""
    }
    private func goal(_ label: String, _ score: Int?, _ target: Int) -> some View {
        let value = min(score ?? 0, target)
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(label)
                Spacer()
                if value == target { Image(systemName: "checkmark.circle.fill").foregroundStyle(PerchPalette.gold) }
                Text("\(value)/\(target)").monospacedDigit()
            }
            ProgressView(value: Double(value), total: Double(target)).tint(PerchPalette.gold)
        }
    }
    private func member(_ row: CircleResponse.Member, index: Int) -> some View {
        let own = row.id == data?.me?.id
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(row.position ?? index + 1)").font(.subheadline.bold()).monospacedDigit()
                    .frame(minWidth: 34, minHeight: 34).background(PerchPalette.gold.opacity(0.16), in: Circle())
                Text(own ? "You" : row.name).bold()
                Spacer()
                Text("\(row.weekly ?? 0) correct").foregroundStyle(PerchPalette.cream)
            }
            Text(["\(row.discoveries ?? 0) discoveries", title(row.featured), row.received == true ? "Cheered you today" : ""].filter { !$0.isEmpty }.joined(separator:" · ")).font(.caption)
            if !own {
                DisclosureGroup("\(row.streak ?? 0) days together") {
                    VStack(alignment: .leading, spacing: 9) {
                        goal("Correct this week", row.together, 50)
                        goal("Continents this week", row.regions, 3)
                        goal("Species this month", row.expedition, 8)
                        HStack {
                            Button(row.cheered == true ? "Cheered" : "Cheer") { send("cheer", String(row.id)) }.disabled(row.cheered == true)
                            Button("Remove friend") { removing = row }
                        }.buttonStyle(PerchButtonStyle(compact: true))
                    }.font(.subheadline).padding(.top, 8)
                }.tint(PerchPalette.gold)
            }
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(own ? PerchPalette.gold.opacity(0.12) : Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 16))
    }
    private func board(_ data: CircleResponse, _ me: CircleResponse.Member) -> some View {
        let rows = ([me] + (data.friends ?? [])).sorted {
            if $0.weekly == $1.weekly { return $0.id < $1.id }
            return ($0.weekly ?? 0) > ($1.weekly ?? 0)
        }
        return VStack(alignment: .leading, spacing: 8) {
            Text("This week · Resets Monday").font(.subheadline.bold())
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in member(row, index: index) }
            if rows.count == 1 { Text("Create an invite or enter a friend’s code to get started.").font(.footnote) }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if client == nil {
                Text("Sign in to use Friends.")
            } else if let data, data.enabled, let me = data.me {
                ForEach(data.incoming ?? []) { row in
                    Text(row.name + " wants to connect.")
                    HStack {
                        Button("Accept") { send("accept", String(row.id)) }
                        Button("Decline") { send("decline", String(row.id)) }
                    }.buttonStyle(PerchButtonStyle(compact: true))
                }
                ForEach(data.outgoing ?? []) { row in
                    HStack {
                        Text(row.name + " · Pending").font(.subheadline)
                        Spacer()
                        Button("Cancel") { send("cancel", String(row.id)) }
                    }
                }
                board(data, me)
                DisclosureGroup("Add a friend") {
                VStack(alignment: .leading, spacing: 10) {
                    if let invite = data.invite {
                        Text(invite).font(.body.monospaced()).textSelection(.enabled)
                        Text("Single use · Valid for 24 hours").font(.caption)
                        HStack {
                            Button("Copy code") { UIPasteboard.general.string = invite; message = "Invite copied" }
                            Button("Revoke") { send("revoke") }
                        }
                    } else {
                        Button("Create invite") { send("invite") }
                    }
                    TextField("Friend’s invite code", text: $code).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                    Button("Send request") { send("request", code) }
                        .disabled(code.filter { $0.isHexDigit }.count != 16)
                }.padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
                }.tint(PerchPalette.cream)
                DisclosureGroup("Sharing and privacy") {
                Menu("Featured badge · " + (title(me.featured).isEmpty ? "None" : title(me.featured))) {
                    Button("None") { send("feature") }
                    ForEach(pins.filter { $0.tier > 0 }) { pin in Button(pin.title) { send("feature", pin.id) } }
                }.tint(PerchPalette.cream)
                Button("Leave Friends", role: .destructive) { leaving = true }
                }.tint(PerchPalette.cream)
            } else if data != nil {
                Text("Friends see your profile name, featured badge, discoveries, weekly score and shared goals. Your name appears on friend requests.")
                Button("Enable Friends") { send("join") }.buttonStyle(PerchButtonStyle(prominent: true))
            }
            if !message.isEmpty { Text(message).font(.footnote) }
            if waiting { ProgressView() }
            else if client != nil { Button("Refresh") { send("status") } }
        }
        .buttonStyle(PerchButtonStyle(compact: true)).disabled(waiting)
        .onAppear { send("status") }
        .confirmationDialog("Remove this friend?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { row in
            Button("Remove " + row.name, role: .destructive) { send("remove", String(row.id)) }
        }
        .confirmationDialog("Remove all friendships and invites?", isPresented: $leaving) {
            Button("Leave Friends", role: .destructive) { send("leave") }
        }
    }
}

private struct RankFlightPath: View {
    let report: BirdMissions
    let feedback: Bool
    @State private var preview: Int?
    @State private var hovering: Int?
    @Namespace private var marker
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.dynamicTypeSize) private var textSize
    static let symbols = ["bird","binoculars","eye","map","leaf","scope","graduationcap","crown"]
    private var selected: Int { preview ?? min(report.tier + 1, BirdMissions.titles.count - 1) }

    private func stop(_ index: Int) -> some View {
        let earned = index <= report.tier
        let focused = index == selected
        let goal = BirdMissions.ranksAt[index]
        return Button {
            withAnimation(reduce ? nil : .spring(duration: 0.32, bounce: 0.16)) { preview = index }
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(earned ? PerchPalette.cream : Color(red: 0.23, green: 0.19, blue: 0.17))
                    Circle().strokeBorder(PerchPalette.cream.opacity(hovering == index ? 0.8 : 0.22))
                    Image(systemName: Self.symbols[index]).font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(earned ? PerchPalette.charcoal : PerchPalette.cream)
                    if focused {
                        Circle().stroke(PerchPalette.gold, lineWidth: 2).padding(-4)
                            .matchedGeometryEffect(id: "preview", in: marker)
                    }
                }.frame(width: 38, height: 38)
                Text(goal.formatted()).font(.caption.bold()).monospacedDigit().minimumScaleFactor(0.7).lineLimit(1)
                    .foregroundStyle(focused || earned ? PerchPalette.cream : PerchPalette.ivory.opacity(0.74))
            }.padding(.vertical, 6).frame(maxWidth: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(MacInteractiveButtonStyle(pressedScale: 0.92))
        .onHover { over in
            if over { hovering = index } else if hovering == index { hovering = nil }
        }
        .help(BirdMissions.titles[index])
        .accessibilityLabel("\(BirdMissions.titles[index]), \(goal) species" + (index == report.tier ? ", current rank" : earned ? ", earned" : ""))
        .accessibilityAddTraits(focused ? .isSelected : [])
    }

    private func route(_ range: Range<Int>) -> some View {
        HStack(spacing: 0) {
            ForEach(range, id: \.self) { i in
                stop(i).offset(y: i.isMultiple(of: 2) ? 6 : -6)
            }
        }
        .background(alignment: .top) {
            Canvas { context, size in
                let step = size.width / CGFloat(range.count)
                for i in range.dropLast() {
                    let x = step * (CGFloat(i - range.lowerBound) + 0.5)
                    let y: CGFloat = i.isMultiple(of: 2) ? 31 : 19
                    var path = Path()
                    path.move(to: CGPoint(x: x, y: y))
                    path.addCurve(to: CGPoint(x: x + step, y: 50 - y),
                                  control1: CGPoint(x: x + step / 2, y: y),
                                  control2: CGPoint(x: x + step / 2, y: 50 - y))
                    let earned = i < report.tier
                    context.stroke(path, with: .color(PerchPalette.gold.opacity(earned ? 1 : 0.58)),
                                   style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: earned ? [] : [2, 5]))
                }
            }.frame(height: 50).allowsHitTesting(false)
        }.padding(.vertical, 6)
    }

    var body: some View {
        let goal = BirdMissions.ranksAt[selected]
        let remaining = goal - report.mastered
        VStack(alignment: .leading, spacing: 8) {
            Text("FLIGHT PATH  ·  RANK \(selected + 1)").font(.caption.bold()).tracking(1.3)
                .foregroundStyle(PerchPalette.gold)
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text(BirdMissions.titles[selected]).font(.title2.bold()).fixedSize()
                    Spacer()
                    Text(remaining > 0 ? "\(remaining) more species to unlock" : selected == report.tier ? "Current rank" : "Earned")
                        .font(.subheadline.bold()).fixedSize()
                }
                VStack(alignment: .leading) {
                    Text(BirdMissions.titles[selected]).font(.title2.bold())
                    Text(remaining > 0 ? "\(remaining) more species to unlock" : selected == report.tier ? "Current rank" : "Earned")
                        .font(.subheadline.bold())
                }
            }.id(selected).transition(.opacity)
            ViewThatFits(in: .horizontal) {
                route(0..<8).frame(minWidth: textSize.isAccessibilitySize ? 720 : 540)
                VStack(spacing: 0) { route(0..<4); route(4..<8) }
            }
            Text("Reach review level 5 with at least 80% accuracy by sight or ear. Each species counts once.")
                .font(.footnote).foregroundStyle(PerchPalette.ivory.opacity(0.76))
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(PerchPalette.charcoal.opacity(0.94), in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(PerchPalette.gold.opacity(0.22)).allowsHitTesting(false))
            .sensoryFeedback(.selection, trigger: selected) { _, _ in feedback }
    }
}

private struct BirdingTrailView: View {
    let deck: PerchCatalog
    let record: PerchProgress
    let feedback: Bool
    let width: CGFloat
    let launch: (PerchLesson) -> Void
    @State private var landscape: UIImage?
    private let trail = BirdingTrail.course
    @State private var selection: Int?
    @State private var focus: String?
    @State private var batch = 0
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.dynamicTypeSize) private var typeSize
    private var current: Int { trail.current(record) }
    private var selected: Int { min(selection ?? current, trail.steps.count - 1) }
    private var wide: Bool { width >= 970 && !typeSize.isAccessibilitySize }
    private var small: Bool { width < 650 || typeSize.isAccessibilitySize }
    private var motion: Animation? { reduce ? nil : .easeInOut(duration: 0.24) }

    private func choose(_ index: Int) {
        guard index != selected else { return }
        withAnimation(motion) {
            selection = index
            focus = nil
            batch = 0
        }
    }

    var body: some View {
        Group {
            if trail.steps.indices.contains(selected) {
                let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 20)) :
                    AnyLayout(VStackLayout(spacing: 12))
                layout {
                    route.frame(width: wide ? 276 : nil)
                    preview(trail.steps[selected])
                }
            } else { Text("The Birding Trail is unavailable in this build.") }
        }
        .frame(maxWidth: wide ? 1140 : 740).frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: selected) { _, _ in feedback }
        .sensoryFeedback(.selection, trigger: focus) { _, value in feedback && value != nil }
        .sensoryFeedback(.selection, trigger: batch) { _, _ in feedback }
    }

    private var route: some View {
        VStack(spacing: wide ? 16 : 9) {
            HStack(spacing: 6) {
                Text("NORTH AMERICA").tracking(1.25)
                Spacer(minLength: 2)
                Text(current == trail.steps.count ? "Trail complete" : "\(current) / \(trail.steps.count) lessons")
                    .monospacedDigit().foregroundStyle(PerchPalette.cream)
            }.font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.8)
            GeometryReader { proxy in
                Capsule().fill(PerchPalette.ivory.opacity(0.13))
                    .overlay(alignment: .leading) {
                        Capsule().fill(PerchPalette.gold)
                            .frame(width: proxy.size.width * CGFloat(current) / CGFloat(trail.steps.count))
                    }
            }.frame(height: 5).accessibilityHidden(true)
            let layout = wide ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                ForEach(trail.habitats.indices, id: \.self) { index in station(index) }
            }
            .background(alignment: wide ? .leading : .center) {
                if wide {
                    Rectangle().fill(PerchPalette.cream.opacity(0.22)).frame(width: 2)
                        .padding(.leading, 29).padding(.vertical, 32)
                } else {
                    Rectangle().fill(PerchPalette.cream.opacity(0.22)).frame(height: 2).padding(.horizontal, 24)
                }
            }
        }
        .padding(wide ? 16 : 0)
        .background(PerchPalette.charcoal.opacity(wide ? 0.94 : 0), in: RoundedRectangle(cornerRadius: 23))
        .overlay(RoundedRectangle(cornerRadius: 23).strokeBorder(PerchPalette.ivory.opacity(wide ? 0.13 : 0)))
    }

    private func visit(_ unit: Int) {
        guard trail.habitats.indices.contains(unit) else { return }
        let first = unit * 3
        choose((first..<(first + 3)).contains(current) ? current : first)
    }

    private func station(_ unit: Int) -> some View {
        let habitat = trail.habitats[unit]
        let active = unit == selected / 3
        let passed = min(3, max(0, current - unit * 3))
        let locked = unit * 3 > current
        return Button { visit(unit) } label: {
            HStack(spacing: 12) {
                Image(systemName: habitat.symbol).font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(active ? PerchPalette.charcoal : locked ? PerchPalette.ivory.opacity(0.66) : PerchPalette.cream)
                    .frame(width: 36, height: 36)
                    .background(active ? PerchPalette.cream : Color(red: 0.22, green: 0.21, blue: 0.19), in: Circle())
                    .overlay(Circle().strokeBorder(PerchPalette.cream.opacity(0.17)))
                    .overlay {
                        Circle().trim(from: 0, to: CGFloat(passed) / 3)
                            .stroke(PerchPalette.gold, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90)).padding(-3)
                    }
                    .shadow(color: PerchPalette.gold.opacity(active ? 0.36 : 0), radius: 7)
                if wide {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("UNIT \(unit + 1)").tracking(1.4).font(.caption2.bold()).foregroundStyle(PerchPalette.cream)
                        Text(habitat.name).font(.subheadline.bold()).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: locked ? "lock.fill" : passed == 3 ? "checkmark" : "location.fill")
                        .font(.caption).foregroundStyle(PerchPalette.cream.opacity(locked ? 0.56 : 1))
                }
            }
            .padding(.horizontal, wide ? 12 : 0)
            .frame(maxWidth: .infinity, minHeight: wide ? 73 : 44)
            .background(PerchPalette.gold.opacity(wide && active ? 0.13 : 0), in: RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
        }.buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.025, pressedScale: 0.95))
            .accessibilityLabel("Unit \(unit + 1), " + habitat.name)
            .accessibilityValue(locked ? "Preview only" : "\(passed) of 3 lessons passed")
            .accessibilityAddTraits(active ? .isSelected : [])
            .help(habitat.name)
    }

    private func banner(_ step: BirdingTrail.Step) -> some View {
        Color.clear.aspectRatio(small ? 3.15 : 3.8, contentMode: .fit)
            .overlay {
                if let landscape {
                    Image(uiImage: landscape).resizable().scaledToFill()
                        .id(ObjectIdentifier(landscape)).transition(.opacity).accessibilityHidden(true)
                }
            }
            .task(id: step.habitat.id) {
                let url = Bundle.main.url(forResource: step.habitat.id, withExtension: "webp", subdirectory: "perch/trail")
                let image = url.flatMap { UIImage(contentsOfFile: $0.path) }
                withAnimation(motion) { landscape = image }
            }
            .clipped()
            .overlay(LinearGradient(stops: [.init(color: .black.opacity(0.75), location: 0),
                                             .init(color: .black.opacity(0.45), location: 0.4),
                                             .init(color: .clear, location: 0.69)],
                                    startPoint: .leading, endPoint: .trailing))
            .overlay {
                GeometryReader { bounds in
                    VStack(alignment: .leading, spacing: small ? 5 : 9) {
                        Text("UNIT \(step.index / 3 + 1)   /   \(trail.habitats.count)")
                            .tracking(1.8).font(.caption.bold()).foregroundStyle(PerchPalette.cream)
                        Text(step.habitat.name.uppercased()).perchHeading(small ? 27 : 43)
                            .lineLimit(1).minimumScaleFactor(0.62)
                    }
                    .padding(.leading, small ? 16 : 26)
                    .frame(width: bounds.size.width * 0.61, height: bounds.size.height, alignment: .leading)
                }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { gesture in
                let travel = gesture.translation
                guard abs(travel.width) > max(46, abs(travel.height) * 1.5) else { return }
                visit(step.index / 3 + (travel.width < 0 ? 1 : -1))
            })
    }

    private func stageButton(_ step: BirdingTrail.Step) -> some View {
        let active = step.index == selected
        let locked = step.index > current
        let passed = step.index < current
        let glyph = locked ? "lock.fill" : step.best(record) == step.count ? "star.fill" :
            passed ? "checkmark" : step.stage == 2 ? "flag.fill" : "play.fill"
        return Button { choose(step.index) } label: {
            VStack(spacing: 5) {
                Image(systemName: glyph).font(.system(size: 13, weight: .bold)).frame(height: 16)
                Text(step.title).font(.system(size: small ? 12 : 14, weight: .semibold))
                    .lineLimit(2).minimumScaleFactor(0.84).multilineTextAlignment(.center)
            }
            .foregroundStyle(active ? PerchPalette.cream : PerchPalette.ivory.opacity(locked ? 0.64 : 0.9))
            .frame(maxWidth: .infinity, minHeight: small ? 60 : 64)
            .background(PerchPalette.cream.opacity(active ? 0.08 : 0))
            .overlay(alignment: .bottom) {
                Capsule().fill(PerchPalette.gold.opacity(active ? 1 : 0)).frame(height: 3)
            }.contentShape(Rectangle())
        }.buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.015, pressedScale: 0.96))
            .accessibilityLabel(step.title)
            .accessibilityValue(locked ? "Preview only" : passed ? "Passed" : "Up next")
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func preview(_ step: BirdingTrail.Step) -> some View {
        let birds = trail.targets(step, deck: deck, record: record)
        let pages = max(1, (birds.count + 3) / 4)
        let page = min(batch, pages - 1)
        let start = page * 4
        let clue = birds.first { $0.id == focus }
        let inset: CGFloat = small ? 14 : 22
        return VStack(spacing: 0) {
            banner(step)
            HStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { i in stageButton(trail.steps[step.index / 3 * 3 + i]) }
            }.background(PerchPalette.ivory.opacity(0.035))
            VStack(alignment: .leading, spacing: small ? 10 : 15) {
                HStack {
                    Text(step.stage == 2 ? "Field check" : "Meet the birds").font(.headline)
                    Spacer()
                    if pages > 1 {
                        pageButton(-1, disabled: page == 0)
                        Text("\(start + 1)–\(min(start+4, birds.count)) of \(birds.count)").font(.caption.bold()).monospacedDigit()
                        pageButton(1, disabled: page == pages - 1)
                    } else {
                        Text("Select for clues").font(.caption).foregroundStyle(PerchPalette.ivory.opacity(0.72))
                    }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: small ? 2 : 4), spacing: 10) {
                    ForEach(Array(birds.dropFirst(start).prefix(4).enumerated()), id: \.element.id) { i, bird in
                        portrait(bird).modifier(MacRecentEntrance(delay: Double(i) * 0.045))
                    }
                }.id("\(step.key)-\(page)").transition(.opacity)
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "lightbulb.fill").foregroundStyle(PerchPalette.gold)
                    Text(clue.map { $0.name + " · " + $0.cueHeading } ?? step.habitat.tip)
                        .font(.subheadline).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                .foregroundStyle(PerchPalette.cream)
                if step.stage == 2 && step.index > 2 {
                    Text("Includes two birds from earlier units.").font(.footnote)
                }
                action(step, available: birds.count == step.count)
            }.padding(inset)
        }
        .background(PerchPalette.charcoal.opacity(0.96))
        .clipShape(RoundedRectangle(cornerRadius: 23))
        .overlay(RoundedRectangle(cornerRadius: 23).strokeBorder(PerchPalette.ivory.opacity(0.16)).allowsHitTesting(false))
    }

    private func pageButton(_ delta: Int, disabled: Bool) -> some View {
        Button {
            withAnimation(motion) { batch += delta; focus = nil }
        } label: {
            Image(systemName: delta < 0 ? "chevron.left" : "chevron.right").font(.caption.bold())
                .frame(width: 44, height: 44).background(PerchPalette.ivory.opacity(0.07), in: Circle())
        }.buttonStyle(MacInteractiveButtonStyle()).disabled(disabled).opacity(disabled ? 0.35 : 1)
            .accessibilityLabel(delta < 0 ? "Previous birds" : "More birds")
    }

    private func action(_ step: BirdingTrail.Step, available: Bool) -> some View {
        let best = step.best(record)
        let locked = step.index > current
        let layout = small ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 3) {
                if locked {
                    Text("Pass “" + trail.steps[step.index-1].title + "” in " + trail.steps[step.index-1].habitat.name + " to unlock.")
                } else {
                    Text("Pass with \(step.goal) of \(step.count)").bold()
                    if best > 0 { Text("Best \(best)/\(step.count)").foregroundStyle(PerchPalette.cream) }
                }
            }.font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
            if locked {
                Button("Back to next lesson") { choose(current) }.buttonStyle(PerchButtonStyle())
            } else if available {
                Button {
                    if let lesson = trail.lesson(step.index, deck: deck, record: record) { launch(lesson) }
                } label: {
                    Label(step.index < current ? "Replay lesson" : "Start lesson", systemImage: "play.fill")
                        .frame(maxWidth: small ? .infinity : nil)
                }.buttonStyle(PerchButtonStyle(prominent: true))
            } else { Text("Some birds in this lesson are unavailable.") }
        }
    }

    private func portrait(_ bird: PerchCatalog.Bird) -> some View {
        Button {
            withAnimation(reduce ? nil : .easeOut(duration: 0.18)) {
                focus = focus == bird.id ? nil : bird.id
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                if let photo = bird.photos.first {
                    Color.clear.frame(height: small ? 82 : 126)
                        .overlay(PerchImage(file: "photos/" + photo.file, fill: true, fitThumbnail: true))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(PerchPalette.cream.opacity(focus == bird.id ? 1 : 0.1), lineWidth: 2))
                        .accessibilityHidden(true)
                }
                Text(bird.name).font(.caption.bold()).fixedSize(horizontal: false, vertical: true)
            }.foregroundStyle(focus == bird.id ? PerchPalette.cream : PerchPalette.ivory).contentShape(Rectangle())
        }
        .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.02, lift: 1))
        .accessibilityValue(focus == bird.id ? bird.cueHeading : "Show field clue")
    }

}

private struct ExpeditionCard: View {
    let feedback: Bool
    private enum Panel { case ranks, medals }
    @State private var panel: Panel?
    private func toggle(_ item: Panel, _ text: String) -> some View {
        Button {
            withAnimation(reduce ? nil : .easeInOut(duration: 0.26)) {
                panel = panel == item ? nil : item
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: item == .ranks ? "point.topleft.down.to.point.bottomright.curvepath" : "medal.fill")
                Text(text).multilineTextAlignment(.leading)
                Image(systemName: "chevron.down").font(.caption.bold()).rotationEffect(.degrees(panel == item ? 180 : 0))
            }.font(.subheadline.bold()).foregroundStyle(PerchPalette.cream)
                .frame(minHeight: 36).contentShape(Rectangle())
        }.buttonStyle(MacInteractiveButtonStyle(pressedScale: 0.97))
            .hoverEffect(.highlight)
            .accessibilityValue(panel == item ? "Expanded" : "Collapsed")
    }
    @ViewBuilder private var detail: some View {
        if panel == .ranks {
            RankFlightPath(report: report, feedback: feedback)
        } else if panel == .medals {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(report.awards, id: \.self) { date in
                    if let m = Int(date.split(separator: "-").last ?? ""), (1...12).contains(m) {
                        Label(BirdMissions.trips[m-1].name + " · " + date, systemImage: "medal.fill")
                    }
                }
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading).perchCard()
        }
    }
    let report: BirdMissions
    let launch: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var shown = false
    private var rankBackdrop: some View {
        LinearGradient(colors: [Color(red: 0.34, green: 0.23, blue: 0.17),
                                Color(red: 0.19, green: 0.15, blue: 0.16)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(alignment: .topTrailing) {
                ZStack {
                    Circle().fill(PerchPalette.gold.opacity(0.10))
                        .frame(width: 88, height: 88).offset(x: 20, y: -10)
                    Image(systemName: "bird.fill").resizable().scaledToFit()
                        .frame(width: 112).rotationEffect(.degrees(-12))
                        .foregroundStyle(PerchPalette.cream.opacity(0.13))
                }.frame(width: 130, height: 130)
            }
            .accessibilityHidden(true)
    }
    private var rank: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.1), lineWidth: 5)
                    Circle().trim(from: 0, to: shown ? CGFloat(report.mastered) / CGFloat(report.nextRank ?? max(1, report.mastered)) : 0)
                        .stroke(PerchPalette.gold, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: RankFlightPath.symbols[report.tier])
                        .font(.title2).foregroundStyle(PerchPalette.cream)
                }.padding(2.5).frame(width: 63, height: 63).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("RANK \(report.tier + 1)").font(.caption.bold()).tracking(1.4).foregroundStyle(PerchPalette.gold)
                    Text(report.title).font(.title2.bold())
                    Text("\(report.mastered) species mastered").font(.footnote)
                }
            }
            if let next = report.nextRank {
                toggle(.ranks, "\(next - report.mastered) more to \(BirdMissions.titles[report.tier+1])")
            } else { toggle(.ranks, "Highest rank earned") }
        }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background { rankBackdrop }
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(PerchPalette.gold.opacity(0.27)).allowsHitTesting(false))
    }
    private var trip: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("MONTHLY EXPEDITION").font(.caption.bold()).tracking(1.4).foregroundStyle(PerchPalette.cream)
            Text(report.expedition.name).font(.title2.bold())
            Text(report.expeditionCount >= 5 ? "Complete · Medal earned" : "Identify 5 species by sight or sound").font(.footnote)
            HStack(spacing: 8) {
                ForEach(0..<5, id: \.self) { i in
                    Image(systemName: i < report.expeditionCount ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(i < report.expeditionCount ? PerchPalette.cream : Color.white.opacity(0.52))
                        .scaleEffect(shown ? 1 : 0.45)
                        .animation(reduce ? nil : .spring(duration: 0.4).delay(Double(i)*0.065), value: shown)
                }
                Spacer()
                Button(action: launch) {
                    Label(report.expeditionCount >= 5 ? "Replay" : "Practice", systemImage: "arrow.right")
                }.buttonStyle(PerchButtonStyle(prominent: true, compact: true))
            }.accessibilityElement(children: .contain).accessibilityLabel("\(min(5, report.expeditionCount)) of 5 species")
            if !report.awards.isEmpty {
                toggle(.medals, "Medals · \(report.awards.count)")
            }
        }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(alignment: .topTrailing) {
                ZStack(alignment: .topTrailing) {
                    LinearGradient(colors: [Color(red: 0.14, green: 0.25, blue: 0.22), Color(red: 0.10, green: 0.15, blue: 0.14)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "mountain.2.fill").font(.system(size: 98)).foregroundStyle(PerchPalette.cream.opacity(0.10)).offset(x: 16, y: 10)
                }
            }.clipShape(RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.white.opacity(0.13)).allowsHitTesting(false))
    }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            VStack(spacing: 12) {
                HStack(spacing: 12) { rank.frame(minWidth: 330); trip.frame(minWidth: 330) }
                    .fixedSize(horizontal: false, vertical: true)
                detail
            }.frame(minWidth: 672)
            VStack(spacing: 12) {
                rank
                if panel == .ranks { detail }
                trip
                if panel == .medals { detail }
            }.fixedSize(horizontal: false, vertical: true)
        }.onAppear { withAnimation(reduce ? nil : .easeOut(duration: 0.58)) { shown = true } }
    }
}

private struct FieldPin: View {
    let goal: BirdMissions.Goal
    var unlock = false
    var side: CGFloat = 50
    private var unit: CGFloat { side / 50 }
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var shown = false
    private var finish: Int { Int(ceil(4 * Double(goal.tier) / Double(goal.levels.count))) }
    private var rim: [Color] {
        if goal.tier == 0 { return [.gray, .gray.opacity(0.35)] }
        switch finish {
        case 1: return [.orange, PerchPalette.clay, .brown]
        case 2: return [.white, Color(red: 0.64, green: 0.75, blue: 0.83), .gray]
        case 3: return [.yellow, PerchPalette.cream, PerchPalette.gold]
        default: return [.mint, PerchPalette.cream, Color(red: 0.57, green: 0.74, blue: 0.97), .pink, .mint]
        }
    }
    var body: some View {
        let raised = shown || reduce || !unlock
        let metal = LinearGradient(colors: rim, startPoint: .topLeading, endPoint: .bottomTrailing)
        ZStack {
            Circle().fill(metal).shadow(color: .black.opacity(0.4), radius: 2, y: 2)
            Circle().fill(LinearGradient(colors: [Color(red: 0.18, green: 0.25, blue: 0.22), PerchPalette.charcoal],
                                         startPoint: .top, endPoint: .bottom)).padding(3 * unit)
            Circle().stroke(metal, lineWidth: 0.7 * unit).padding(6 * unit)
            Image(systemName: goal.symbol).resizable().scaledToFit().padding(14 * unit)
                .foregroundStyle(metal).scaleEffect(raised ? 1 : 0.25)
            if goal.tier > 0 {
                ForEach(0..<goal.tier, id: \.self) { i in
                    Circle().fill(PerchPalette.ivory).frame(width: 2.5 * unit, height: 2.5 * unit)
                        .offset(y: 18 * unit)
                        .rotationEffect(.degrees((Double(i) - (Double(goal.tier) - 1) / 2) * 14))
                }
            }
            if unlock && !reduce { GildedSweep(lit: shown).clipShape(Circle())
                .animation(.easeInOut(duration: 0.65).delay(0.36), value: shown) }
        }
        .frame(width: side, height: side).opacity(goal.tier == 0 ? 0.62 : 1)
        .rotationEffect(.degrees(raised ? 0 : -32)).scaleEffect(raised ? 1 : 0.1)
        .onAppear { if unlock && !reduce { withAnimation(.spring(response: 0.49, dampingFraction: 0.64).delay(0.34)) { shown = true } } }
        .accessibilityHidden(true)
    }
}

private struct BadgeTile: View {
    let goal: BirdMissions.Goal
    let tap: () -> Void
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        Button {
            tap()
            withAnimation(reduce ? nil : .spring(response: 0.32, dampingFraction: 0.86)) { expanded.toggle() }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    FieldPin(goal: goal)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(goal.title).font(.headline)
                        Text(goal.tier == 0 ? "Locked" : "Level \(goal.tier) · \(goal.complete ? "Complete" : "\(goal.count)/\(goal.target)")")
                            .font(.caption).foregroundStyle(PerchPalette.cream)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.caption).rotationEffect(.degrees(expanded ? 180 : 0))
                }
                if expanded {
                    Text("\(goal.count) / \(goal.target) \(goal.unit)").font(.subheadline)
                    if let date = goal.earnedAt { Text("Earned \(date.formatted(date: .abbreviated, time: .omitted))").font(.caption) }
                    if goal.levels.count > 1 {
                        Text("Levels · " + goal.levels.map(String.init).joined(separator: " · ")).font(.caption)
                    }
                }
                ProgressView(value: goal.fraction).tint(PerchPalette.gold)
            }
            .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(PerchPalette.ivory.opacity(0.055), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.01, pressedScale: 0.98, lift: 2))
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
    }
}

private struct LessonTrack: View {
    let done, total: Int
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        let fraction = min(1, Double(done) / Double(max(1, total)))
        GeometryReader { g in
            Capsule().fill(PerchPalette.ivory.opacity(0.12)).overlay(alignment: .leading) {
                Capsule().fill(LinearGradient(colors: [PerchPalette.correct, PerchPalette.gold, PerchPalette.cream],
                                               startPoint: .leading, endPoint: .trailing))
                    .overlay(alignment: .trailing) {
                        if done > 0 { Circle().fill(.white.opacity(0.76)).padding(1).id(done)
                            .transition(reduce ? .identity : .scale.combined(with: .opacity)) }
                    }
                    .frame(width: g.size.width * fraction)
                    .animation(reduce ? nil : .spring(response: 0.4, dampingFraction: 0.69), value: done)
            }.clipShape(Capsule())
        }.frame(height: 7).accessibilityElement().accessibilityLabel("Lesson progress")
            .accessibilityValue("\(done) of \(total)")
    }
}

private struct SessionHonors {
    var promotion: String?
    var expedition: String?
    var pins: [BirdMissions.Goal] = []
    var perfect = false
    struct Discovery {
        let name: String
        let file: String
    }
    var discoveries: [String: Discovery] = [:]
    var mastery: [String: String] = [:]
    var firstDiscovery: Discovery? { discoveries.values.min { $0.name < $1.name } }
    var earned: Bool { promotion != nil || expedition != nil || !pins.isEmpty || !discoveries.isEmpty || !mastery.isEmpty }
    var headline: String {
        if let promotion { return promotion }
        if expedition != nil { return "Expedition complete" }
        if perfect { return "Perfect lesson" }
        if !pins.isEmpty { return pins.count == 1 ? "Badge unlocked" : "Badges unlocked" }
        if !mastery.isEmpty { return mastery.count == 1 ? "Species mastered" : "\(mastery.count) skills mastered" }
        return discoveries.count == 1 ? "New species unlocked" : "\(discoveries.count) species unlocked"
    }
}

private struct HonorDetails: View {
    let honors: SessionHonors
    var compact = false
    var body: some View {
        VStack(spacing: compact ? 4 : 10) {
            if let trip = honors.expedition { Label(trip, systemImage: "mountain.2.fill") }
            if let pin = honors.pins.first {
                HStack(spacing: 8) {
                    Text(pin.title).font(.system(size: compact ? 15 : 21, weight: .bold, design: .rounded))
                    Text("Level \(pin.tier)").font(.caption.bold())
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(PerchPalette.gold.opacity(0.16), in: Capsule())
                }
                if honors.pins.count > 1 {
                    Menu {
                        ForEach(honors.pins.dropFirst()) { other in
                            Label(other.title + " · Level \(other.tier)", systemImage: other.symbol)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text("\(honors.pins.count - 1) more " + (honors.pins.count == 2 ? "badge" : "badges"))
                            Image(systemName: "chevron.down").font(.caption2.bold())
                        }.font(.subheadline.bold())
                    }.tint(PerchPalette.cream)
                }
            }
            if let name = honors.mastery.values.sorted().first {
                Label(honors.mastery.count == 1 ? name : "\(honors.mastery.count) mastered", systemImage: "checkmark.seal.fill")
            }
            if let discovery = honors.firstDiscovery {
                Label(honors.discoveries.count == 1 ? discovery.name : "\(honors.discoveries.count) new in Field Guide", systemImage: "book.fill")
            }
        }.font(.system(size: compact ? 13 : 16, weight: .medium, design: .rounded))
            .foregroundStyle(PerchPalette.cream).multilineTextAlignment(.center)
    }
}

private struct MasteryFeather: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 8, y: 92))
        p.addLine(to: CGPoint(x: 76, y: 24))
        p.move(to: CGPoint(x: 25, y: 75))
        p.addCurve(to: CGPoint(x: 93, y: 7), control1: CGPoint(x: 15, y: 38), control2: CGPoint(x: 52, y: 4))
        p.addQuadCurve(to: CGPoint(x: 83, y: 48), control: CGPoint(x: 94, y: 33))
        p.addLine(to: CGPoint(x: 62, y: 53))
        p.addLine(to: CGPoint(x: 76, y: 57))
        p.addQuadCurve(to: CGPoint(x: 25, y: 75), control: CGPoint(x: 57, y: 81))
        return p.applying(CGAffineTransform(scaleX: rect.width / 100, y: rect.height / 100))
    }
}

private struct HonorPortrait: View {
    @State private var recovered: UIImage?
    let honors: SessionHonors
    let lit: Bool
    var body: some View {
        GeometryReader { proxy in
            let side = proxy.size.width
            ZStack {
                if honors.pins.isEmpty && honors.promotion == nil && honors.expedition == nil {
                    Image("BirdBrainMark").renderingMode(.template).resizable().scaledToFit()
                        .foregroundColor(PerchPalette.ivory).padding(side * 0.22)
                }
                if honors.promotion != nil || honors.expedition != nil {
                    Image(systemName: honors.promotion != nil ? "crown.fill" : "medal.fill")
                        .resizable().scaledToFit().foregroundStyle(PerchPalette.gold).padding(side * 0.19)
                        .scaleEffect(lit ? 1 : 0.32).rotationEffect(.degrees(lit ? 0 : -24))
                } else if let pin = honors.pins.first {
                    FieldPin(goal: pin, unlock: true, side: side)
                } else if !honors.mastery.isEmpty {
                    MasteryFeather().trim(from: 0, to: lit ? 1 : 0)
                        .stroke(PerchPalette.gold, style: StrokeStyle(lineWidth: side * 0.046, lineCap: .round, lineJoin: .round))
                        .shadow(color: PerchPalette.gold.opacity(0.65), radius: 6)
                        .frame(width: side * 0.48, height: side * 0.48)
                        .rotationEffect(.degrees(lit ? 0 : -28))
                        .offset(x: side * 0.29, y: -side * 0.32)
                } else if let bird = honors.firstDiscovery,
                          let image = recovered ?? PerchPhotos.shared.cached("photos/" + bird.file) {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: side, height: side).clipShape(Circle())
                        .saturation(lit ? 1 : 0).brightness(lit ? 0 : -0.67)
                }
            }.frame(width: side, height: side)
        }
        .aspectRatio(1, contentMode: .fit)
        .task(id: honors.firstDiscovery?.file) {
            guard honors.mastery.isEmpty, let bird = honors.firstDiscovery else { return }
            let file = "photos/" + bird.file
            if let image = await PerchPhotos.shared.image(file), !Task.isCancelled {
                recovered = image
            }
        }
    }
}

private struct MilestoneBurst: View {
    let lit: Bool
    var body: some View {
        GeometryReader { geo in
            let unit = geo.size.width
            ZStack {
                ForEach(0..<18, id: \.self) { i in
                    Image(systemName: i.isMultiple(of: 3) ? "sparkle" : "circle.fill")
                        .font(.system(size: unit * (i.isMultiple(of: 3) ? 0.09 : 0.024)))
                        .foregroundColor(i.isMultiple(of: 2) ? PerchPalette.cream : PerchPalette.gold)
                        .offset(y: -unit * (lit ? (i.isMultiple(of: 2) ? 0.59 : 0.49) : 0.22))
                        .rotationEffect(.degrees(Double(i) * 20 + (lit ? 0 : -38)))
                }
            }.frame(width: unit, height: unit).opacity(lit ? 1 : 0)
        }
    }
}

private struct LessonCelebration: View {
    let honors: SessionHonors
    let correct: Int
    let total: Int
    let challenge: Bool
    let dismiss: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var arrived = false
    @State private var filled = false
    @State private var stamped = false
    @State private var revealed = false
    @State private var dismissed = false

    private var title: String {
        if honors.promotion != nil { return honors.headline }
        if total > 0 && correct == total { return challenge ? "Perfect round" : "Perfect lesson" }
        if honors.earned { return honors.headline }
        return challenge ? "Challenge complete" : "Lesson complete"
    }

    private func finish() {
        guard !dismissed else { return }
        dismissed = true
        if reduced { dismiss() }
    }

    private var medal: some View {
        ZStack {
            Circle().fill(PerchPalette.gold.opacity(0.12))
            Circle().stroke(PerchPalette.gold.opacity(0.18), lineWidth: 5)
            Circle().trim(from: 0, to: filled || reduced ? 1 : 0)
                .stroke(PerchPalette.gold, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            HonorPortrait(honors: honors, lit: stamped || reduced)
                .frame(width: 168, height: 168)
                .rotationEffect(.degrees(stamped || reduced ? 0 : -12))
            ForEach(0..<12, id: \.self) { index in
                let large = index.isMultiple(of: 3)
                Group {
                    if large && total > 0 && correct == total {
                        MasteryFeather().stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                            .frame(width: 22, height: 22)
                    } else {
                        Image(systemName: large ? "sparkle" : "circle.fill").font(.system(size: large ? 16 : 5))
                    }
                }
                    .foregroundColor(large ? PerchPalette.cream : PerchPalette.gold)
                    .offset(y: stamped || reduced ? (large ? -126 : -114) : -74)
                    .rotationEffect(.degrees(Double(index) * 30 + 15))
                    .opacity(stamped || reduced ? 1 : 0)
            }
            Image(systemName: "checkmark").font(.system(size: 24, weight: .black))
                .foregroundColor(PerchPalette.charcoal).frame(width: 52, height: 52)
                .background(PerchPalette.gold, in: Circle())
                .overlay(Circle().stroke(PerchPalette.charcoal, lineWidth: 5))
                .scaleEffect(stamped || reduced ? 1 : 0.01).offset(x: 65, y: 65)
        }
        .frame(width: 180, height: 180)
        .shadow(color: PerchPalette.gold.opacity(0.22), radius: 16, y: 8)
        .scaleEffect(arrived || reduced ? 1 : 0.55)
    }

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let diameter = max(geo.size.width * 1.7, h * 2)
            let ready = revealed || reduced
            ZStack {
                PerchPalette.charcoal.ignoresSafeArea()
                RadialGradient(colors: [PerchPalette.clay.opacity(0.44), PerchPalette.clay.opacity(0.12)],
                               center: .top, startRadius: 0, endRadius: max(1, h * 0.6))
                    .ignoresSafeArea()
                Circle().fill(PerchPalette.charcoal)
                    .frame(width: diameter, height: diameter)
                    .offset(y: diameter / 2 - h * (ready ? 0.21 : 0.84))
                    .frame(width: geo.size.width, height: h)
                    .allowsHitTesting(false)
                VStack(spacing: 12) {
                    medal.padding(.bottom, 25)
                    Text(title).font(.system(size: 30, weight: .heavy, design: .rounded))
                        .frame(width: 326).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                        .foregroundColor(PerchPalette.ivory)
                        .opacity(ready ? 1 : 0)
                    if honors.earned {
                        HonorDetails(honors: honors).frame(width: 326)
                            .opacity(ready ? 1 : 0)
                    }
                    if total > 0 {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(String(ready ? correct : 0)).font(.system(size: 72, weight: .black, design: .rounded))
                                .monospacedDigit().contentTransition(.numericText())
                                .foregroundColor(PerchPalette.gold)
                            Text("of \(total) correct").font(.system(size: 22, weight: .bold, design: .rounded))
                                .foregroundColor(PerchPalette.cream)
                        }
                        .scaleEffect(ready ? 1 : 0.8).opacity(ready ? 1 : 0)
                    }
                }
                .fixedSize().scaleEffect(max(0.01, min(1, (h - 80) / (honors.earned ? 535 : 470), geo.size.width / 360)))
                .offset(y: (ready ? 0 : h * 0.09) - 38)
                .accessibilityElement(children: .contain)
                Button(action: finish) {
                    Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44)
                        .foregroundColor(PerchPalette.ivory)
                }
                .buttonStyle(MacInteractiveButtonStyle()).accessibilityLabel("Skip animation").keyboardShortcut(.cancelAction)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(8)
            }
            .frame(width: geo.size.width, height: h).clipped()
            .overlay(alignment: .bottom) {
                Button("Continue →", action: finish)
                    .buttonStyle(BrainContinueStyle(continuing: dismissed))
                    .keyboardShortcut(.defaultAction)
                    .task(id: dismissed) {
                        guard dismissed && !reduced else { return }
                        do { try await Task.sleep(for: .milliseconds(110)) } catch { return }
                        dismiss()
                    }
                    .frame(maxWidth: 376)
                    .padding(.horizontal, 20).padding(.bottom, 22)
            }
        }
        .task {
            do {
                if !reduced {
                    withAnimation(.interpolatingSpring(stiffness: 185, damping: 14)) { arrived = true }
                    withAnimation(.easeInOut(duration: 0.72)) { filled = true }
                    try await Task.sleep(nanoseconds: 530_000_000)
                    withAnimation(.interpolatingSpring(stiffness: 205, damping: 13)) { stamped = true }
                    try await Task.sleep(nanoseconds: 170_000_000)
                    withAnimation(.easeOut(duration: 0.46)) { revealed = true }
                }
            } catch { return }
        }
    }
}

private struct BrainStreakCelebration: View {
    let honors: SessionHonors
    let score: String?
    private var milestone: Bool { BirdPulse.isMilestone(report.streak) }
    private var combined: Bool { score != nil || honors.earned }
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
            let unit = min(210, h * (combined ? 0.23 : 0.29), geo.size.width * 0.52)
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
                    .frame(width: geo.size.width, height: h).allowsHitTesting(false)
                    .accessibilityHidden(true)
                VStack(spacing: min(14, h * 0.016)) {
                    ZStack {
                        if milestone {
                            MilestoneBurst(lit: lit)
                            Circle().stroke(PerchPalette.gold.opacity(0.38), lineWidth: 2)
                                .scaleEffect(lit ? 1.04 : 0.55).opacity(lit ? 1 : 0)
                        }
                        ForEach(0..<[7, 30, 100, 365].filter { report.streak >= $0 }.count, id: \.self) { i in
                            Circle().stroke(PerchPalette.gold.opacity(0.38 - Double(i)*0.06), lineWidth: 1.5)
                                .scaleEffect(lit ? 1.08 + CGFloat(i)*0.085 : 0.45)
                                .animation(reduced ? nil : .spring(response: 0.5).delay(Double(i)*0.09), value: lit)
                        }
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
                    Text(milestone ? "Day " + String(report.streak) + " milestone" : "Brain Streak")
                        .font(.system(size: min(32, unit * 0.19), weight: .heavy, design: .rounded))
                        .foregroundColor(PerchPalette.ivory).opacity(lit ? 1 : 0)
                    if combined {
                        HStack(spacing: 10) {
                            if honors.earned {
                                HonorPortrait(honors: honors, lit: raised)
                                    .frame(width: 42, height: 42).accessibilityHidden(true)
                            }
                            VStack(alignment: honors.earned ? .leading : .center, spacing: 2) {
                                if honors.earned {
                                    Text(honors.headline).font(.subheadline.bold())
                                }
                                if honors.earned { HonorDetails(honors: honors, compact: true) }
                                if let score { Text(score).font(.subheadline).foregroundColor(PerchPalette.cream) }
                            }
                        }
                        .opacity(lit ? 1 : 0)
                    }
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
                .scaleEffect(min(1, h / (combined ? 465 : 400))).offset(y: raised ? 0 : rise)
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44)
                        .foregroundColor(PerchPalette.ivory)
                }
                .accessibilityLabel("Close celebration").buttonStyle(MacInteractiveButtonStyle()).keyboardShortcut(.cancelAction)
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
    @State private var inView = true
    var celebration = false
    let streak: Int
    var banner = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var phase
    @State private var start = Date.now

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduce || phase != .active || !inView)) { clock in
            let age = reduce ? 2.0 : max(0, clock.date.timeIntervalSince(start))
            Canvas { context, size in
                if banner { wave(&context, size, age) }
                else if celebration {
                    context.scaleBy(x: size.width / 54, y: size.height / 54)
                    badge(&context, CGSize(width: 54, height: 54), age)
                } else { badge(&context, size, age) }
            }
        }
        .onGeometryChange(for: Bool.self) { proxy in
            let bounds = proxy.frame(in: .scrollView)
            return bounds.maxY > 0 && bounds.minY < (proxy.bounds(of: .scrollView)?.height ?? .infinity)
        } action: { inView = $0 }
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
        @Environment(\.horizontalSizeClass) private var widthClass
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
                .padding(.horizontal, widthClass == .compact ? 10 : 15).padding(.vertical, widthClass == .compact ? 7 : 12)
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
                .animation(reduce || pressed ? nil : .spring(response: 0.19, dampingFraction: 0.72), value: pressed)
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

private struct DailyLessonCard: View {
    @Binding var length: Int
    let begin: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @State private var hovering = false
    private let choices = [10, 15, 20]
    private let panel = RoundedRectangle(cornerRadius: 22, style: .continuous)

    private var sunrise: some View {
        Canvas { context, _ in
            var sun = Path()
            sun.addArc(center: CGPoint(x: 17, y: 23), radius: 12, startAngle: .degrees(180),
                       endAngle: .degrees(360), clockwise: false)
            context.fill(sun, with: .linearGradient(Gradient(colors: [PerchPalette.cream, PerchPalette.clay]),
                startPoint: CGPoint(x: 17, y: 11), endPoint: CGPoint(x: 17, y: 23)))
            var lines = Path()
            lines.move(to: CGPoint(x: 2, y: 25))
            lines.addLine(to: CGPoint(x: 32, y: 25))
            lines.move(to: CGPoint(x: 9, y: 29))
            lines.addLine(to: CGPoint(x: 25, y: 29))
            for (x, y, w) in [(23.0, 4.0, 6.0), (33.0, 11.0, 4.0)] {
                lines.move(to: CGPoint(x: x-w, y: y))
                lines.addQuadCurve(to: CGPoint(x: x, y: y+3), control: CGPoint(x: x-2, y: y))
                lines.addQuadCurve(to: CGPoint(x: x+w, y: y-1), control: CGPoint(x: x+1, y: y))
            }
            context.stroke(lines, with: .color(PerchPalette.cream), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        }
        .frame(width: 38, height: 32)
        .accessibilityHidden(true)
    }

    private var lengths: some View {
        HStack(spacing: 0) {
            ForEach(choices, id: \.self) { n in
                Button { if length != n { length = n } } label: {
                    Text(String(n)).font(.system(.subheadline, design: .rounded).weight(.bold))
                        .foregroundColor(length == n ? PerchPalette.cream : PerchPalette.ivory.opacity(0.77))
                        .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.05, pressedScale: 0.94, lift: 0))
                .accessibilityLabel("\(n) questions")
                .accessibilityAddTraits(length == n ? .isSelected : [])
            }
        }
        .background {
            GeometryReader { geo in
                let width = geo.size.width / 3
                Capsule().fill(PerchPalette.gold.opacity(0.19))
                    .overlay(Capsule().stroke(PerchPalette.gold.opacity(0.38)))
                    .padding(3).frame(width: width)
                    .offset(x: CGFloat(choices.firstIndex(of: length) ?? 0) * width)
                    .animation(reduced ? nil : .spring(response: 0.32, dampingFraction: 0.84), value: length)
            }
        }
        .background(.black.opacity(0.23), in: Capsule())
        .overlay(Capsule().stroke(PerchPalette.ivory.opacity(0.10)))
        .frame(minWidth: 132, maxWidth: 200)
    }

    private var launch: some View {
        Button(action: begin) {
            HStack(spacing: 7) {
                Text("Start lesson").font(.custom(CWorldFonts.poppins(.semibold), size: 13))
                Image(systemName: "arrow.right").font(.system(size: 13, weight: .bold))
                    .offset(x: hovering && !reduced ? 2 : 0)
            }
            .fixedSize().padding(.horizontal, 14).frame(minHeight: 44)
            .foregroundColor(PerchPalette.charcoal)
            .background(hovering ? PerchPalette.ivory : PerchPalette.cream, in: Capsule())
        }
        .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.015, pressedScale: 0.97, lift: 1))
        .onHover { active in withAnimation(reduced ? nil : .easeOut(duration: 0.16)) { hovering = active } }
        .accessibilityHint("New birds, familiar faces and birdsong when available.")
        .help("New birds, familiar faces and birdsong when available.")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                sunrise
                Text("Daily lesson").font(.custom(CWorldFonts.poppins(.semibold), size: 20))
                    .foregroundColor(PerchPalette.ivory).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Text("\(length) questions").font(.subheadline.weight(.medium))
                    .foregroundColor(PerchPalette.cream).monospacedDigit()
                    .contentTransition(.numericText(value: Double(length)))
                    .animation(reduced ? nil : .easeOut(duration: 0.2), value: length)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { lengths; Spacer(minLength: 0); launch }
                VStack(alignment: .center, spacing: 10) { lengths; launch }.frame(maxWidth: .infinity)
            }
        }
        .padding(16)
        .background {
            ZStack {
                if !opaque { panel.fill(.ultraThinMaterial) }
                panel.fill(PerchPalette.charcoal.opacity(opaque ? 1 : 0.66))
                panel.fill(LinearGradient(colors: [PerchPalette.gold.opacity(0.16), .clear],
                                          startPoint: .topLeading, endPoint: .bottom))
                panel.strokeBorder(LinearGradient(colors: [PerchPalette.cream.opacity(0.43), PerchPalette.ivory.opacity(0.09)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
        .shadow(color: .black.opacity(0.12), radius: 10, y: 5)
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
                .background {
                    if prominent { RoundedRectangle(cornerRadius: 14).fill(PerchPalette.gold.opacity(0.76))
                        .offset(y: pressed && !reduce ? 0 : 3) }
                }
                .scaleEffect(pressed && !reduce ? 0.99 : 1)
                .offset(y: reduce ? 0 : pressed ? (prominent ? 3 : 1) : active ? -1 : 0)
                .animation(reduce ? nil : .easeOut(duration: 0.14), value: active)
                .animation(reduce ? nil : pressed ? .easeOut(duration: 0.065) : .spring(response: 0.26, dampingFraction: 0.71), value: pressed)
                .contentShape(Rectangle())
                .onDisappear {
                    #if targetEnvironment(macCatalyst)
                    if hovering { NSCursor.arrow.set() }
                    #endif
                    hovering = false
                }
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

// Times are seconds from the answer tap or presentation of the reward.
// A combined screen plays one sequence, even when several goals landed.
private enum BirdPulse {
    struct Beat {
        let time: Double
        let intensity: Float
        let sharpness: Float
        init(_ time: Double, _ intensity: Float, _ sharpness: Float) {
            self.time = time
            self.intensity = intensity
            self.sharpness = sharpness
        }
    }
    case answer(Bool, Int)
    case finish, discovery, mastery, streak, milestone, pin, perfect

    static func isMilestone(_ days: Int) -> Bool {
        [7, 30, 50, 100, 365].contains(days)
    }

    static func reward(days: Int?, mastered: Bool, discovered: Bool) -> Self {
        if let days { return isMilestone(days) ? .milestone : .streak }
        if mastered { return .mastery }
        return discovered ? .discovery : .finish
    }

    var beats: [Beat] {
        switch self {
        case .answer(false, _):
            return [Beat(0, 0.46, 0.18), Beat(0.115, 0.27, 0.08)]
        case .answer(true, let run):
            let lift = Float(min(3, max(0, run - 2)))
            var result = [Beat(0, 0.34, 0.35), Beat(0.078, 0.59 + lift * 0.07, 0.73)]
            if lift > 0 { result.append(Beat(0.165, 0.18 + lift * 0.07, 0.92)) }
            return result
        case .pin:
            return [Beat(0, 0.22, 0.23), Beat(0.35, 0.36, 0.42), Beat(0.52, 0.76, 0.79), Beat(0.61, 0.29, 0.96)]
        case .perfect:
            return [Beat(0, 0.26, 0.23), Beat(0.28, 0.35, 0.47), Beat(0.4, 0.47, 0.68),
                    Beat(0.53, 0.88, 0.81), Beat(0.71, 0.35, 0.96)]
        case .finish:
            return [Beat(0, 0.32, 0.2), Beat(0.53, 0.68, 0.69), Beat(0.70, 0.29, 0.9)]
        case .discovery:
            return [Beat(0, 0.24, 0.18), Beat(0.36, 0.34, 0.46), Beat(0.53, 0.65, 0.74),
                    Beat(0.70, 0.30, 0.95)]
        case .mastery:
            return [Beat(0, 0.32, 0.25), Beat(0.34, 0.36, 0.4), Beat(0.45, 0.48, 0.54),
                    Beat(0.53, 0.82, 0.72), Beat(0.70, 0.38, 0.9)]
        case .streak:
            return [Beat(0, 0.28, 0.15), Beat(0.48, 0.68, 0.56),
                    Beat(1.22, 0.32, 0.22), Beat(1.86, 0.68, 0.83)]
        case .milestone:
            return [Beat(0, 0.30, 0.12), Beat(0.26, 0.36, 0.33), Beat(0.38, 0.49, 0.48),
                    Beat(0.48, 0.85, 0.72), Beat(1.22, 0.39, 0.26),
                    Beat(1.86, 0.78, 0.8), Beat(1.97, 0.34, 0.95)]
        }
    }
}

#if os(iOS) && !targetEnvironment(macCatalyst)
@MainActor
private final class BirdTouchEngine {
    private let supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    private var engine: CHHapticEngine?
    private var player: CHHapticPatternPlayer?
    private var ready = false
    private var generation = 0

    func warm() {
        guard supported, engine == nil, UIApplication.shared.applicationState == .active,
              let next = try? CHHapticEngine() else { return }
        generation += 1
        let ticket = generation
        engine = next
        next.playsHapticsOnly = true
        next.isAutoShutdownEnabled = true
        next.stoppedHandler = { [weak self] _ in
            Task { @MainActor [weak self] in self?.invalidate(ticket) }
        }
        next.resetHandler = { [weak self] in
            Task { @MainActor [weak self] in self?.invalidate(ticket) }
        }
        next.start { [weak self] error in
            let started = error == nil
            Task { @MainActor [weak self] in
                guard let self, self.generation == ticket else { return }
                if started { self.ready = true } else { self.invalidate(ticket) }
            }
        }
    }

    private func invalidate(_ ticket: Int) {
        guard ticket == generation else { return }
        generation += 1
        ready = false
        player = nil
        engine = nil
    }

    func cancel() {
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
    }

    func stop() {
        cancel()
        let previous = engine
        invalidate(generation)
        previous?.stop(completionHandler: nil)
    }

    func play(_ cue: BirdPulse) -> Bool {
        guard ready, let engine else { warm(); return false }
        do {
            let events = cue.beats.map { beat in
                CHHapticEvent(eventType: .hapticTransient, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: beat.intensity),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: beat.sharpness)
                ], relativeTime: beat.time)
            }
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let next = try engine.makePlayer(with: pattern)
            try next.start(atTime: CHHapticTimeImmediate)
            player = next
            return true
        } catch {
            stop()
            return false
        }
    }
}
#endif

@MainActor
private final class BirdBrainCues: ObservableObject {
    let selection = UISelectionFeedbackGenerator()
    let notification = UINotificationFeedbackGenerator()
    let soft = UIImpactFeedbackGenerator(style: .soft)
    let crisp = UIImpactFeedbackGenerator(style: .rigid)
    private var followUp: Task<Void, Never>?
    #if os(iOS) && !targetEnvironment(macCatalyst)
    private let touchEngine = BirdTouchEngine()
    #endif

    func stopTouch() {
        cancelPulse()
        #if os(iOS) && !targetEnvironment(macCatalyst)
        touchEngine.stop()
        #endif
    }

    func celebrate(_ pulse: BirdPulse, reduced: Bool) {
        cancelPulse()
        #if os(iOS) && !targetEnvironment(macCatalyst)
        guard UIApplication.shared.applicationState == .active else { return }
        if !reduced {
            if !touchEngine.play(pulse) { playImpacts(pulse) }
            return
        }
        #endif
        notification.notificationOccurred(.success)
    }

    #if os(iOS) && !targetEnvironment(macCatalyst)
    // Home-screen replay can start before the engine is warm. Keep the same
    // rhythm, skipping late beats instead of playing them together on resume.
    private func playImpacts(_ pulse: BirdPulse) {
        let start = ContinuousClock.now
        let beats = pulse.beats
        followUp = Task { @MainActor [weak self] in
            for beat in beats {
                let deadline = start.advanced(by: .seconds(beat.time))
                do { try await Task.sleep(until: deadline, clock: .continuous) }
                catch { return }
                guard !Task.isCancelled, let self, UIApplication.shared.applicationState == .active else { return }
                guard ContinuousClock.now < deadline.advanced(by: .milliseconds(55)) else { continue }
                let generator = beat.sharpness > 0.5 ? self.crisp : self.soft
                generator.impactOccurred(intensity: CGFloat(beat.intensity))
            }
        }
    }
    #endif

    func cancelPulse() {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        touchEngine.cancel()
        #endif
        followUp?.cancel()
        followUp = nil
    }

    func primeTouch() {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        touchEngine.warm()
        #endif
        soft.prepare()
        crisp.prepare()
    }

    func verdict(_ hit: Bool, run: Int, reduced: Bool) {
        cancelPulse()
        #if os(iOS) && !targetEnvironment(macCatalyst)
        guard UIApplication.shared.applicationState == .active else { return }
        if reduced {
            if hit { crisp.impactOccurred(intensity: 0.58) }
            else { soft.impactOccurred(intensity: 0.4) }
            return
        }
        let cue = BirdPulse.answer(hit, run)
        if !touchEngine.play(cue) { playImpacts(cue) }
        #else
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
        #endif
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

// The Atlas gets its own gutter without moving the cards or header.
private struct AtlasScrollStyle: ViewModifier {
    let enabled: Bool
    @ViewBuilder func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
        if enabled, #available(macCatalyst 18.0, *) {
            content.modifier(AtlasScrollRail())
        } else { content }
        #else
        content
        #endif
    }
}

#if targetEnvironment(macCatalyst)
@available(macCatalyst 18.0, *)
private struct AtlasScrollRail: ViewModifier {
    private struct Metrics: Equatable {
        var height: CGFloat = 0
        var range: CGFloat = 0
        var offset: CGFloat = 0
    }
    @State private var metrics = Metrics()
    @State private var position = ScrollPosition(edge: .top)
    @State private var hovering = false
    @GestureState private var dragging = false
    @State private var grabOffset: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduce

    func body(content: Content) -> some View {
        content.scrollIndicators(.hidden, axes: .vertical)
            .scrollPosition($position)
            .onScrollGeometryChange(for: Metrics.self) { geo in
                let height = geo.containerSize.height
                let range = max(0, geo.contentSize.height + geo.contentInsets.top + geo.contentInsets.bottom - height)
                return Metrics(height: height, range: range, offset: min(range, max(0, geo.contentOffset.y + geo.contentInsets.top)))
            } action: { _, next in metrics = next }
            .overlay(alignment: .trailing) {
                if metrics.range > 0, metrics.height > 0 {
                    GeometryReader { proxy in
                        let height = proxy.size.height
                        let thumb = min(height, max(36, height * metrics.height / (metrics.range + metrics.height)))
                        let travel = max(1, height - thumb)
                        let top = travel * metrics.offset / metrics.range
                        let active = hovering || dragging
                        ZStack(alignment: .top) {
                            Capsule().fill(PerchPalette.ivory.opacity(active ? 0.10 : 0.035)).frame(width: 4)
                            Capsule().fill(PerchPalette.cream.opacity(active ? 0.92 : 0.48))
                                .frame(width: active ? 6 : 4, height: thumb).offset(y: top)
                        }
                        .frame(width: 16, height: height, alignment: .top)
                        .animation(reduce ? nil : .easeOut(duration: 0.15), value: active)
                        .contentShape(Rectangle())
                        .onHover { over in
                            hovering = over
                            if over { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
                        }
                        .onDisappear { if hovering { hovering = false; NSCursor.arrow.set() } }
                        .gesture(DragGesture(minimumDistance: 0)
                            .updating($dragging) { _, state, _ in state = true }
                            .onChanged { drag in
                                let grab = drag.startLocation.y - top
                                let anchor = grabOffset ?? ((0...thumb).contains(grab) ? grab : thumb / 2)
                                if grabOffset == nil { grabOffset = anchor }
                                let fraction = min(1, max(0, (drag.location.y - anchor) / travel))
                                position.scrollTo(y: fraction * metrics.range)
                            })
                    }.frame(width: 16).padding(.vertical, 6).accessibilityHidden(true)
                }
            }
            .onChange(of: dragging) { _, active in if !active { grabOffset = nil } }
    }
}
#endif

private struct BirdBrainSegments: View {
    let titles: [String]
    @Binding var selection: Int
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Namespace private var track

    var body: some View {
        HStack(spacing: 2) {
            ForEach(titles.indices, id: \.self) { index in
                let selected = selection == index
                Button { selection = index } label: {
                    Text(titles[index]).font(.subheadline.weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.78)
                        .foregroundStyle(selected ? PerchPalette.charcoal : PerchPalette.ivory)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background {
                            if selected {
                                Capsule().fill(PerchPalette.cream).matchedGeometryEffect(id: "selection", in: track)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.025, pressedScale: 0.96, lift: 1))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3).background(.white.opacity(0.08), in: Capsule())
        .animation(reduce ? nil : .spring(response: 0.32, dampingFraction: 0.85), value: selection)
    }
}

struct MacPerchView: View {
    private enum Page: String { case trail = "Birding Trail", recap = "Lesson complete", home = "BirdBrain", explore = "Regional & Birdsong", guide = "Field Guide", practice = "Practice", settings = "Settings", progress = "Progress" }
    private enum Order: String, CaseIterable { case species = "Species", seen = "Seen", accuracy = "Accuracy" }
    private let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.scenePhase) private var birdScenePhase
    @Environment(\.horizontalSizeClass) private var widthClass
    @FocusState private var photoFocused: Bool
    private var phoneHome: Bool {
        #if targetEnvironment(macCatalyst)
        false
        #else
        UIDevice.current.userInterfaceIdiom == .phone
        #endif
    }
    private var compact: Bool { widthClass == .compact }
    @State private var lesson: PerchLesson?
    @State private var tracks: [String: Int] = [:]
    @State private var atlas: PerchAtlas?
    @State private var selectedDeck: PerchCatalog?
    @State private var listening = false
    @State private var reviewOnly = false
    @EnvironmentObject private var birdAccount: AppModel
    @StateObject private var birdStore: BirdBrainStore
    private var earProgress: PerchProgress {
        get { birdStore.value.audio }
        nonmutating set { birdStore.value.audio = newValue }
    }
    @State private var earStats = false
    @State private var showFriends = false
    @State private var onExpedition = false
    @State private var showStudyRows = false
    @State private var showStudyFocus = false
    @State private var showActivity = false
    @State private var showAccuracy = false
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
    @State private var atlasMemo = AtlasMemo()
    @State private var fromRegion = false
    @StateObject private var audio = PerchAudio()
    @State private var guideQuery = ""
    @State private var guideShelf = ""
    @State private var guideFiltersOpen = false
    @State private var guideAudioOnly = false
    @State private var atlasAnchor: String?
    @State private var guideAnchor: String?
    @State private var speciesTab = 0
    @FocusState private var searchingGuide: Bool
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
    @State private var showRegionalFilters = false
    @State private var showRegionalInsights = false
    @State private var showingPick = false
    @State private var guideRank = ""
    @State private var guideBird: PerchCatalog.Bird?
    @State private var guidePhoto = 0
    @State private var justUnlocked = false
    @State private var page: Page = .home
    @State private var returning = false
    @State private var photoStep = 1

    private var screenID: String {
        guideBird?.id ?? page.rawValue
    }

    private func openPage(_ destination: Page) {
        if destination != .practice { preparation?.cancel(); upcoming = nil }
        if destination != .recap { showingLessonFinish = false }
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
            let travel = max(-105, min(105, distance))
            return .asymmetric(insertion: .opacity.combined(with: .offset(x: travel)),
                               removal: .opacity.combined(with: .offset(x: -travel)))
        }
        return .asymmetric(insertion: .opacity.combined(with: .offset(x: distance)),
                           removal: .opacity.combined(with: .offset(x: -distance * 0.4)))
    }
    @State private var catalog: PerchCatalog?
    @State private var loadFailed = false
    private var progress: PerchProgress {
        get { birdStore.value.sight }
        nonmutating set { birdStore.value.sight = newValue }
    }
    @State private var card: PerchCatalog.Question?
    @State private var upcoming: PerchCatalog.Question?
    @State private var pendingTrack: Int?
    @State private var preparation: Task<Void, Never>?
    @State private var remainingReviews = 0
    @AppStorage("birdbrain.autoplay") private var autoplay = false
    @State private var photo = 0
    @State private var coachZoom = 1.0
    @State private var studyMode: PerchCatalog.Mode = .practice
    @State private var zoom = false
    @State private var showDetails = false
    @State private var comparingSecond = false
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
    @State private var sessionHonors = SessionHonors()
    @State private var showingTrailFlight = false
    @State private var showingLessonFinish = false
    private func endCelebration() {
        cues.cancelPulse()
        selectionTick()
        withAnimation(reducedMotion ? nil : .easeOut(duration: 0.2)) {
            streakDay = nil
            showingLessonFinish = false
            sessionHonors = SessionHonors()
        }
    }
    private var celebrating: Bool {
        page != .practice && (showingLessonFinish || streakDay != nil || sessionHonors.earned)
    }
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
        respond(correct, run: 0)
    }

    private func respond(_ correct: Bool, run: Int) {
        if touchEnabled { cues.verdict(correct, run: run, reduced: reducedMotion) }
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
        _birdStore = StateObject(wrappedValue: BirdBrainStore.shared(storage))
    }

    private func atlasGutter(_ width: CGFloat) -> CGFloat {
        guard page == .explore else { return 0 }
        return max(0, width - 1680) / 2 + min(76, max(16, width * 0.038)) - 8
    }

    private var studySurface: some View {
        GeometryReader { geometry in
            VStack(spacing: compact ? 10 : 18) {
                navigationBar(narrow: compact || geometry.size.width < 680)
                    .padding(.bottom, compact ? 8 : 12)
                .overlay(Rectangle().fill(PerchPalette.ivory.opacity(0.1)).frame(height: 1), alignment: .bottom)
                .modifier(MacRecentEntrance(delay: 0.04))

                Group {
                    if phoneHome, page == .home, let deck = catalog {
                        PhoneHomeTrack {
                            phoneCover(deck)
                        } tools: { viewport in
                            homeTools(deck, size: viewport)
                        }
                    } else if page == .guide, guideBird == nil, let deck = catalog {
                        guide(deck)
                    } else {
                        standardPages(size: geometry.size)
                    }
                }
                .id(screenID)
                .transition(slide((returning ? -1 : 1) * min(64, geometry.size.width * 0.09)))
                .animation(reducedMotion ? nil : (page == .practice ? .easeInOut(duration: 0.4) : .easeOut(duration: 0.26)), value: screenID)
                .clipped()
                .padding(.trailing, -atlasGutter(geometry.size.width))
                if phoneHome && catalog != nil && page != .practice && page != .recap && page != .trail && guideBird == nil {
                    phoneDock
                        .transition(reducedMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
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
        .disabled(celebrating || showingTrailFlight)
        .accessibilityHidden(celebrating || showingTrailFlight)
        .overlay {
            if showingTrailFlight, let step = lesson?.trail, let outcome = lesson?.trailDestination {
                TrailFlight(step: step, destination: outcome, landed: {
                    guard birdScenePhase == .active else { return }
                    if touchEnabled { cues.celebrate(outcome == .lesson ? .finish : .milestone, reduced: reducedMotion) }
                }, proceed: {
                    guard showingTrailFlight else { return }
                    showingTrailFlight = false
                    if let deck = catalog, let next = BirdingTrail.course.lesson(step.index + 1, deck: deck, record: progress) {
                        start(deck, daily: next)
                    } else { navigateBack() }
                }, exit: {
                    showingTrailFlight = false
                    navigateBack()
                }).transition(.opacity).onDisappear { cues.cancelPulse() }
            } else if celebrating {
                Group {
                    if let report = streakDay {
                        BrainStreakCelebration(honors: sessionHonors,
                            score: showingLessonFinish ? "Lesson · \(session.correct) of \(session.total) correct" : nil,
                            report: report, dismiss: endCelebration)
                    } else {
                        LessonCelebration(honors: sessionHonors, correct: session.correct,
                            total: showingLessonFinish ? session.total : 0,
                            challenge: lesson?.challenges.isEmpty == false, dismiss: endCelebration)
                    }
                }
                .transition(.opacity)
                .onAppear {
                    audio.stop()
                    if soundEnabled && !showingLessonFinish && !sessionHonors.pins.isEmpty { cues.play("finish") }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            PerchPhotos.shared.clearMemory()
            AtlasTextures.shared.removeAllObjects()
            atlasMemo = AtlasMemo()
        }
        .onAppear { syncProfile() }
        .task(id: [page.rawValue, habitatID, String(birdScenePhase == .active)]) {
            await refreshHabitats()
        }
        .foregroundStyle(PerchPalette.ivory)
        .environment(\.colorScheme, .dark)
        .accentColor(PerchPalette.cream)
        .buttonStyle(PerchButtonStyle())
    }

    var body: some View {
        studySurface
        .onDisappear { preparation?.cancel(); audio.stop(); cues.stop(); cues.stopTouch(); birdStore.flush() }
        .onChange(of: touchEnabled) { enabled in
            if enabled { cues.primeTouch() } else { cues.stopTouch() }
        }
        .onChange(of: birdScenePhase) { _, phase in
            if phase == .active { syncProfile() }
            if phase != .active {
                cues.stopTouch()
                audio.yieldPlayback()
                secondAudio.yieldPlayback()
                birdStore.flush()
            }
            else if touchEnabled && page == .practice { cues.primeTouch() }
        }
        .onChange(of: reducedMotion) { reduced in if reduced { cues.cancelPulse() } }
        .onChange(of: celebrating) { active in
            guard active, touchEnabled else { cues.cancelPulse(); return }
            let pulse = BirdPulse.reward(days: streakDay?.streak,
                mastered: !sessionHonors.mastery.isEmpty, discovered: !sessionHonors.discoveries.isEmpty)
            let lessonPulse: BirdPulse = sessionHonors.perfect ? .perfect : sessionHonors.pins.isEmpty ? pulse : .pin
            cues.celebrate(streakDay == nil ? lessonPulse : pulse, reduced: reducedMotion)
        }
        .onChange(of: page) { destination in
            if destination == .recap && soundEnabled { cues.play("finish") }
            if !celebrating {
                cues.cancelPulse()
                selectionTick()
            }
        }
        .onChange(of: soundEnabled) { enabled in
            if enabled { cues.prepare() } else { cues.stop() }
        }
        .onChange(of: previewPage) { selectionTick() }
        .onChange(of: previewSounds) { selectionTick() }
        .onChange(of: card?.id) {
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
        .onChange(of: locationFilter.region) { selectionTick() }
        .task(id: page == .home) { await loadHomeCatalog() }
    }

    private func refreshHabitats() async {
        guard birdScenePhase == .active, page == .home || page == .settings else { return }
        while !Task.isCancelled {
            let latest = await HabitatStore.shared.index()
            guard !Task.isCancelled else { return }
            if !latest.isEmpty && latest != habitats { habitats = latest }
            do { try await Task.sleep(for: .seconds(120)) } catch { return }
        }
    }

    private func loadHomeCatalog() async {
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

    @MainActor private func displayLibrary(_ library: BirdBrainLibrary) async {
        guard !Task.isCancelled, page == .home else { return }
        await PerchMedia.shared.register(library.media)
        guard !Task.isCancelled, page == .home else { return }
        atlasMemo = AtlasMemo()
        atlas = library.atlas.playableAtlas()
        catalog = library.catalog
        loadFailed = false
    }

    private func navigateBack() {
        returning = true
        audio.stop()
        if isTrailSession {
            openPage(.trail)
            returning = true
            lesson = nil
            return
        }
        if guideBird != nil {
            guideBird = nil
            speciesTab = 0
            if fromRegion { page = .explore }
        } else {
            page = onExpedition ? .progress : selectedDeck == nil || reviewOnly ? .home : .explore
            onExpedition = false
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
            if birdStore.offline {
                Button(action: syncProfile) { Image(systemName: "icloud.slash") }
                    .help("Saved locally · Retry profile sync")
                    .accessibilityLabel("Saved locally. Retry profile sync")
            }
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

    private var isTrailSession: Bool { (page == .practice || page == .recap) && lesson?.trail != nil }

    private var returnLabel: String {
        if isTrailSession { return Page.trail.rawValue }
        if guideBird != nil { return fromRegion ? "Regional study" : "Field Guide" }
        return onExpedition ? "Progress" : selectedDeck == nil || reviewOnly ? "BirdBrain Home" : "Regional study"
    }

    private func syncProfile() {
        birdStore.sync(birdAccount.birdBrainClient(for: key))
    }

    private func save() {
        birdStore.save()
        syncProfile()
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
            let (nearby, sounds) = atlasMemo.lists(atlas, deck, filter)
            VStack(alignment: .leading, spacing: 20) {
                let globe = PerchGlobe(memo: atlasMemo, byEar: previewSounds, atlas: atlas, progress: previewSounds ? earProgress : progress, filter: filter, region: localSetting(\.region), mapHeight: compact ? min(350, size.width - 64) : min(680, max(310, size.height * 0.54)))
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
                BirdBrainSegments(titles: ["Photos", "Recordings"], selection: Binding(
                    get: { previewSounds ? 1 : 0 }, set: { previewSounds = $0 == 1 }))
                    .frame(maxWidth: 300)
                if total > 0 {
                    Text("\(page.range.lowerBound + 1)–\(page.range.upperBound) of \(total)")
                        .font(.subheadline).foregroundColor(PerchPalette.cream)
                }
                Spacer()
                if page.count > 1 {
                    pageControls(page)
                }
            }
            .monospacedDigit().zIndex(1)
            if total == 0 {
                Text("No matching birds. Try a different habitat or choose the full catalog.")
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 185), spacing: 14)], spacing: 14) {
                    ForEach(page.range, id: \.self) { i in
                        birdTile(preview.birds[i]).id("atlas-" + preview.birds[i].id)
                            .modifier(MacRecentEntrance(delay: Double(i - page.range.lowerBound) * 0.032))
                    }
                }
                .id(preview.birds[page.range].map(\.id))
                .task(id: preview.birds[page.range].map(\.id), priority: .utility) {
                    try? await Task.sleep(for: .milliseconds(420))
                    guard !Task.isCancelled, birdScenePhase == .active else { return }
                    let files = [page.index + 1, page.index - 1].filter { (0..<page.count).contains($0) }
                        .flatMap { PerchResultsPage(total: total, requested: $0).range }
                        .compactMap { preview.birds[$0].photos.first.map { "photos/" + $0.file } }
                    await PerchPhotos.shared.prefetch(files)
                }
            }
        }
    }

    private func pageControls(_ page: PerchResultsPage) -> some View {
        let current = Binding<Int>(get: { page.index }, set: { previewPage = min(max(0, $0), page.count - 1) })
        return HStack(spacing: 8) {
            pageArrow(forward: false, page: page)
            Menu {
                Picker("Results page", selection: current) {
                    ForEach(0..<page.count, id: \.self) { index in
                        Text("Page \(index + 1)").tag(index)
                    }
                }.pickerStyle(.inline)
            } label: {
                HStack(spacing: 6) {
                    Text("Page \(page.index + 1) of \(page.count)").monospacedDigit()
                    Image(systemName: "chevron.down").font(.caption.bold())
                }
                .font(.subheadline.bold()).padding(.horizontal, 14).frame(minHeight: 44)
                .background(.white.opacity(0.09), in: Capsule()).contentShape(Capsule())
            }
            .menuIndicator(.hidden).buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.02, pressedScale: 0.97))
            .accessibilityIdentifier("atlas.page").help("Jump to page")
            pageArrow(forward: true, page: page)
        }.fixedSize(horizontal: true, vertical: false)
    }

    private func pageArrow(forward: Bool, page: PerchResultsPage) -> some View {
        let destination = page.index + (forward ? 1 : -1)
        let enabled = (0..<page.count).contains(destination)
        let title = forward ? "Next results" : "Previous results"
        return Button {
            guard enabled else { return }
            previewPage = destination
        } label: {
            Image(systemName: forward ? "chevron.right" : "chevron.left")
                .font(.subheadline.bold()).frame(width: 44, height: 44)
                .background(.white.opacity(0.09), in: Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(MacInteractiveButtonStyle(hoverScale: enabled ? 1.06 : 1, pressedScale: 0.92))
        .disabled(!enabled).opacity(enabled ? 1 : 0.38)
        .accessibilityLabel(title).help(title)
        .accessibilityIdentifier(forward ? "atlas.next" : "atlas.previous")
    }

    private func placeSearch(_ atlas: PerchAtlas) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundColor(PerchPalette.cream)
                TextField("Find a country or state", text: $locationQuery).textFieldStyle(.plain).autocorrectionDisabled()
                if !locationQuery.isEmpty {
                    Button { locationQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                    }.buttonStyle(MacInteractiveButtonStyle()).accessibilityLabel("Clear search")
                }
            }.padding(.horizontal, 12).frame(minHeight: 46).perchCard()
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
            HStack(spacing: 12) {
                ZStack {
                    Circle().stroke(PerchPalette.ivory.opacity(0.12), lineWidth: 4)
                    Circle().trim(from: 0, to: Double(mastered) / Double(max(total, 1)))
                        .stroke(PerchPalette.gold, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(reducedMotion ? nil : .easeOut(duration: 0.45), value: mastered)
                    Image(systemName: mastered >= 5 ? "medal.fill" : "globe")
                        .foregroundStyle(PerchPalette.cream)
                }.frame(width: 42, height: 42).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(mastered >= 50 ? "Gold" : mastered >= 25 ? "Silver" : mastered >= 5 ? "Bronze" : "Regional mastery").font(.caption.bold())
                    LessonTrack(done: mastered, total: max(1,total)).accessibilityLabel("Regional mastery")
                }
            }
            if total > 0 {
                let target = [5, 25, 50, total].filter { $0 <= total && $0 > mastered }.min()
                Label(target.map { "\($0 - mastered) more to " + ([5:"Bronze", 25:"Silver", 50:"Gold"][$0] ?? "master this region") } ?? "Region mastered",
                      systemImage: mastered == total ? "medal.fill" : "map").font(.footnote).foregroundStyle(PerchPalette.gold)
            }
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
            if !compact {
                Label("Regional practice", systemImage: "leaf.fill").perchHeading(25)
            }
            HStack(spacing: 10) {
                Button { startSelection(nearby, byEar: false) } label: {
                    Text("By sight · \(nearby.birds.count)").lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)
                }.buttonStyle(PerchButtonStyle(prominent: true, compact: true)).disabled(nearby.birds.count < 2)
                Button { startSelection(sounds, byEar: true) } label: {
                    Text("By ear · \(sounds.birds.count)").lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)
                }.buttonStyle(PerchButtonStyle(compact: true)).disabled(sounds.birds.count < 2)
            }
            placeSearch(atlas)
            foldButton("Study filters", detail: filter.habitat.isEmpty && filter.period == 0 ? "" : "Active", expanded: $showRegionalFilters)
            if showRegionalFilters {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    let countries = atlas.countries.filter {
                        continentName.isEmpty || atlas.continents?[continentName]?.contains($0.id) == true
                    }
                    atlasMenu("All countries", countries.map { ($0.id, $0.name) }, Binding(
                        get: { region?.country ?? "" },
                        set: { localSetting(\.region).wrappedValue = $0.isEmpty ? continentName : $0 }))
                    if let region {
                        let subdivisions = atlas.regions.filter { $0.country == region.country && $0.id != region.country }
                        if !subdivisions.isEmpty {
                            atlasMenu("All regions", subdivisions.map { ($0.id, $0.name) }, localSetting(\.region), reset: region.country)
                        }
                    }
                    let seasons = ["South America", "Africa", "Oceania"].contains(continentName)
                        ? ["Mar–May", "Jun–Aug", "Sep–Nov", "Dec–Feb"]
                        : ["Spring · Mar–May", "Summer · Jun–Aug", "Fall · Sep–Nov", "Winter · Dec–Feb"]
                    atlasMenu("Current season", Array(zip(["3","6","9","12"], seasons)), Binding(
                        get: { filter.period == 0 ? "" : String(filter.period) },
                        set: { localSetting(\.period).wrappedValue = Int($0) ?? 0 }))
                    let habitats = Set(atlas.habitats.values.flatMap { $0 }).sorted()
                    atlasMenu("All habitats", habitats.map { ($0, $0) }, localSetting(\.habitat))
                }
                Button("Reset filters") { previewPage = 0; progress.localFilter = nil; save() }
                    .buttonStyle(PerchButtonStyle(compact: true))
            }
            Button { selectionTick(); audio.stop(); studio = true } label: {
                Label("Birdsong Studio", systemImage: "waveform").frame(maxWidth: .infinity)
            }.buttonStyle(PerchButtonStyle(compact: true)).disabled(sounds.birds.count < 2)
            if nearby.birds.count < 2 {
                Text("Choose a wider area or habitat to find at least two birds.").foregroundColor(PerchPalette.cream)
            } else if sounds.birds.count < 2 {
                Text("Listening practice needs two recordings. Try all habitats or the full catalog.").foregroundColor(PerchPalette.cream)
            }
            foldButton("Study insights", detail: previewSounds ? "By ear" : "By sight", expanded: $showRegionalInsights)
            if showRegionalInsights {
                regionalMastery(atlas, filter: filter, deck: previewSounds ? sounds : nearby)
                Text("Practice starts with common birds and adapts as you learn. Historical iNaturalist sightings vary with observer activity. Habitat categories are approximate.")
                    .font(.footnote).foregroundColor(PerchPalette.ivory.opacity(0.75))
                if let region, let url = URL(string: "https://www.inaturalist.org/observations?place_id=\(region.place)&taxon_id=3&quality_grade=research") {
                    Link("View observations on iNaturalist", destination: url).foregroundColor(PerchPalette.cream)
                }
            }
        }.padding(compact ? 12 : 22).perchGlass()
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

    private func startSelection(_ deck: PerchCatalog, byEar: Bool, reviewing: Bool = false, expedition: Bool = false) {
        onExpedition = expedition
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
            RecordingMeter(audio: audio, clip: clip, large: blind, practice: page == .practice,
                           photo: !blind && page == .practice && answer != nil ? bird.photos.first?.file : nil, level: level,
                           focus: level == 0 && choices.indices.contains(index) ? choices[index].focus : nil)
                .animation(reducedMotion ? nil : .easeInOut(duration: 0.22), value: active && audio.spectrum != nil)
            if aid > 0 {
                Button(showSoundHints ? "Hide visual hints" : "Show visual hints") {
                    selectionTick()
                    withAnimation(reducedMotion ? nil : .easeInOut(duration: 0.22)) { showSoundHints.toggle() }
                }
            }
            HStack {
                Button { beforePlay(); audio.toggle(clip) } label: {
                    Label(audio.loading == clip ? "Loading…" : running ? "Pause" : active && audio.finished ? "Replay" : active && audio.position > 0 ? "Resume" : "Play recording",
                          systemImage: running ? "pause.fill" : "play.fill")
                }.buttonStyle(PerchButtonStyle(prominent: blind))
                    .modifier(PlaybackKey(enabled: page == .practice && listening))
                Button { beforePlay(); audio.toggle(clip, restart: true) } label: {
                    Image(systemName: "arrow.counterclockwise")
                }.accessibilityLabel("Replay from start")
            }.disabled(audio.loading == clip)
            if active {
                let controls = SongControls(player: audio, focus: level == 0 && choices.indices.contains(index) ? choices[index].focus : nil,
                                            beforePlay: beforePlay, tick: selectionTick)
                if page == .practice {
                    DisclosureGroup(audio.phrase == nil ? "Speed & loops" : "Loop active · Speed & loops") { controls }
                        .font(.subheadline).id(clip)
                } else { controls }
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
                let credits = VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Link(recording.artist + " · " + recording.title, destination: recording.source).lineLimit(2).help(recording.title)
                        Link(recording.license, destination: recording.terms)
                    }.font(.caption).foregroundColor(PerchPalette.cream)
                    Text((recording.source.host == "commons.wikimedia.org" ? "Wikimedia Commons" : "iNaturalist") +
                         " · Up to 20 seconds, volume adjusted and converted to mono AAC. Same license as the original.")
                        .font(.caption).foregroundColor(PerchPalette.ivory.opacity(0.7)).fixedSize(horizontal: false, vertical: true)
                }
                if page == .practice {
                    DisclosureGroup("Recording credits") { credits }.font(.caption)
                } else { credits }
            }
        }
    }

    private func listeningCard(_ question: PerchCatalog.Question) -> some View {
        let level = earProgress.reviews?[question.bird.id]?.level ?? 0
        return VStack(spacing: 8) {
            Text(level >= 4 ? "Listen for the shape of each phrase." : level >= 2 ? "Follow the rhythm." : "Listen for pitch and gaps.")
                .font(.subheadline.bold()).foregroundColor(PerchPalette.cream)
            soundButton(question.bird, blind: true).frame(maxWidth: 480)
                .task(id: question.id) {
                    let clip = clipID(question.bird.id)
                    if autoplay {
                        try? await Task.sleep(for: .milliseconds(250))
                        guard !Task.isCancelled, birdScenePhase == .active, page == .practice,
                              card?.id == question.id, answer == nil, audio.loading == nil, audio.current == nil else { return }
                        audio.toggle(clip)
                    } else if !ProcessInfo.processInfo.isLowPowerModeEnabled {
                        _ = try? await PerchMedia.shared.load("clips/" + clip + ".m4a", prefetch: true)
                    }
                }
            if let error = audio.error {
                Text(error)
                Button("Skip recording") {
                    upcoming = nil
                    lesson?.skipped.insert(question.bird.id)
                    if let deck = selectedDeck ?? catalog { next(deck) } }
            }
        }.padding(compact ? 10 : 18).frame(maxWidth: .infinity)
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
        DailyLessonCard(length: Binding(get: { progress.lessonLength ?? 10 }, set: {
            progress.lessonLength = $0
            selectionTick()
            save()
        })) { beginLesson(deck) }
    }

    @ViewBuilder private func recap(_ deck: PerchCatalog) -> some View {
        if let lesson {
            let lookup = Dictionary(uniqueKeysWithValues: deck.birds.map { ($0.id, $0.name) })
            let review = lesson.results.filter { !$0.hit || $0.unsure }
            let count = lesson.results.filter(\.hit).count
            let total = lesson.results.count
            let challenge = !lesson.challenges.isEmpty
            VStack(alignment: .leading, spacing: 16) {
                let step = lesson.trail
                let outcome = lesson.trailDestination
                let scenery = step?.habitat ?? BirdingTrail.course.habitats.first
                let headline = challenge ? "ID challenge" : step?.title ?? "Daily lesson"
                let caption = step?.habitat.name ?? (challenge ? "Field skills" : "BirdBrain")
                VStack(spacing: 0) {
                    HStack(spacing: compact ? 12 : 22) {
                        VStack(alignment: .leading, spacing: 7) {
                            Text(caption.uppercased()).tracking(1.4).font(.caption.bold()).foregroundStyle(PerchPalette.cream)
                            Text(headline).perchHeading(compact ? 25 : 36).minimumScaleFactor(0.75)
                            Text("\(count) of \(total) correct").font(.subheadline.bold())
                        }
                        Spacer(minLength: 0)
                        LessonAccuracy(correct: count, total: total, visible: !celebrating) {
                            if touchEnabled && birdScenePhase == .active {
                                cues.crisp.impactOccurred(intensity: count == total ? 0.62 : 0.35)
                            }
                        }
                        .frame(width: compact ? 88 : 110, height: compact ? 88 : 110)
                        .background(PerchPalette.charcoal.opacity(0.92), in: Circle())
                    }
                    .padding(compact ? 16 : 26)
                    .frame(maxWidth: .infinity, minHeight: compact ? 140 : 178, alignment: .leading)
                    .background {
                        if let scenery {
                            TrailLandscape(habitat: scenery)
                            LinearGradient(colors: [.black.opacity(0.82), .black.opacity(0.42), .clear],
                                           startPoint: .leading, endPoint: .trailing)
                        }
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            Text(review.isEmpty ? "All birds identified" : "\(review.count) to revisit").font(.headline)
                            Spacer()
                            if let step {
                                Text(outcome == .retry ? "Goal \(step.goal)/\(step.count)" :
                                     outcome == .replay ? "Best \(step.best(progress))/\(step.count)" : "Passed ✓")
                                    .font(.subheadline.bold()).foregroundStyle(PerchPalette.cream)
                            }
                        }
                        if !celebrating {
                            RecapFlock(results: lesson.results)
                        }
                        if let step, let outcome {
                            if outcome == .retry {
                                Text("Get \(step.goal) of \(step.count) to unlock the next lesson.")
                                    .font(.subheadline).foregroundStyle(PerchPalette.cream)
                            } else if outcome == .replay {
                                Text("Your previous progress is safe.").font(.subheadline)
                            } else {
                                Label(outcome == .unit ? "Next habitat" : outcome == .finish ? "Trail complete" : "Up next",
                                      systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                                    .font(.subheadline.bold()).foregroundStyle(PerchPalette.cream)
                                if outcome != .finish {
                                    let next = BirdingTrail.course.steps[step.index + 1]
                                    Text(outcome == .unit ? next.habitat.name : next.title).font(.title3.bold()).padding(.top, -10)
                                }
                            }
                            Button(outcome == .retry ? "Try again →" : outcome == .replay ? "Back to trail →" : "Continue →") {
                                switch outcome {
                                case .retry:
                                    if let run = BirdingTrail.course.lesson(step.index, deck: deck, record: progress) {
                                        start(deck, daily: run)
                                    }
                                case .replay: navigateBack()
                                default:
                                    selectionTick()
                                    withAnimation(reducedMotion ? nil : .easeInOut(duration: 0.26)) { showingTrailFlight = true }
                                }
                            }.buttonStyle(BrainContinueStyle(continuing: false))
                        }
                    }.padding(compact ? 16 : 24)
                }
                .background(PerchPalette.charcoal.opacity(0.96))
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(PerchPalette.cream.opacity(0.2)).allowsHitTesting(false))
                if !review.isEmpty {
                    Text("Worth revisiting").perchHeading(23)
                    ForEach(review.indices, id: \.self) { i in
                        let row = review[i]
                        let question = lesson.challenges.first { $0.bird.id == row.bird.id }
                        let clue = question?.challenge == .silhouette ? question?.photos.first?.outlineHint : question?.photos.first?.primaryMark?.note
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 12) {
                                if let photo = row.testedPhoto ?? row.bird.photos.first {
                                    PerchImage(file: "photos/" + photo.file, fill: true)
                                        .frame(width: 42, height: 42).clipShape(RoundedRectangle(cornerRadius: 11))
                                        .accessibilityHidden(true)
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(row.bird.name).font(.headline)
                                    Label(row.hit ? "Marked unsure" : "You chose " + (lookup[row.choice] ?? row.choice),
                                          systemImage: row.heard ? "waveform" : "eye").font(.subheadline)
                                        .foregroundStyle(PerchPalette.ivory.opacity(0.75))
                                }
                            }
                            Text(clue ?? row.bird.cueHeading).font(.callout).foregroundColor(PerchPalette.cream)
                            if row.heard { soundButton(row.bird) }
                        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).perchCard()
                    }
                }
                DisclosureGroup("Lesson details") {
                    VStack(alignment: .leading, spacing: 10) {
                        if challenge {
                            ForEach(ChallengeStage.allCases, id: \.self) { stage in
                                let hits = zip(lesson.challenges, lesson.results).filter { $0.0.challenge == stage && $0.1.hit }.count
                                Text(stage.rawValue + " · \(hits) / 3")
                            }
                            Text("Challenge scores are separate from your review schedule.").font(.footnote)
                        } else {
                            ForEach([false, true], id: \.self) { ear in
                                let rows = lesson.results.filter { $0.heard == ear }
                                if !rows.isEmpty {
                                    Text((ear ? "By ear" : "By sight") + " · \(rows.filter(\.hit).count) / \(rows.count)")
                                }
                            }
                            let gains = lesson.results.filter(\.improved).map { $0.bird.name }
                            if !gains.isEmpty { Text("Moved up · " + gains.joined(separator: ", ")) }
                        }
                    }.padding(.top, 12).frame(maxWidth: .infinity, alignment: .leading)
                }.padding(16).perchCard()
                if lesson.trail == nil {
                    Button(challenge ? "Another challenge" : "Another lesson") {
                        if challenge { beginChallenge(deck) } else { beginLesson(deck) }
                    }.buttonStyle(PerchButtonStyle(prominent: true))
                }
            }.frame(maxWidth: 710).frame(maxWidth: .infinity)
        }
    }

    private func beginChallenge(_ deck: PerchCatalog) {
        guard let round = PerchLesson.challenge(deck) else { return }
        start(deck, daily: round)
    }

    private var phoneDock: some View {
        let links: [(page: Page, name: String, icon: String)] = [
            (.home, "Home", "house.fill"), (.guide, "Guide", "leaf.fill"),
            (.explore, "Globe", "globe.americas.fill"), (.progress, "Progress", "chart.bar.fill"),
            (.settings, "Settings", "slider.horizontal.3")
        ]
        return Picker("BirdBrain navigation", selection: Binding(get: { page }, set: { destination in
            guard destination != page else { return }
            audio.stop()
            reviewOnly = false
            selectedDeck = nil
            listening = false
            openPage(destination)
        })) {
            ForEach(links, id: \.page) { link in
                Text(" ").tag(link.page).accessibilityLabel(link.name)
                    .accessibilityIdentifier(link.page == .explore ? "mac.perch.globe" : "birdbrain.dock." + link.name)
            }
        }
        .pickerStyle(.segmented).controlSize(.large).labelsHidden()
        .modifier(HomeNativeNavigationGlass())
        .overlay {
            HStack(spacing: 0) {
                ForEach(links, id: \.page) { link in
                    VStack(spacing: 2) {
                        Image(systemName: link.icon).font(.system(size: 16, weight: .medium))
                            .frame(height: 19)
                            .modifier(HomeNavigationIconBounce(selected: page == link.page, reduceMotion: reducedMotion))
                        Text(link.name).font(.system(size: 10, weight: .semibold))
                            .lineLimit(1).minimumScaleFactor(0.77)
                    }
                    .foregroundStyle(page == link.page ? PerchPalette.cream : PerchPalette.ivory)
                    .frame(maxWidth: .infinity)
                }
            }
            .allowsHitTesting(false).accessibilityHidden(true)
        }
        .frame(height: 48).frame(maxWidth: 540)
        .tint(.white).padding(.bottom, 5)
    }

    private func standardPages(size: CGSize) -> some View {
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
                            case .trail:
                                BirdingTrailView(deck: deck, record: progress, feedback: touchEnabled, width: size.width) { run in
                                    start(deck, daily: run)
                                }
                            case .recap: recap(deck)
                            case .home: home(deck, size: size)
                            case .explore: explore(deck, size: size)
                            case .practice: practice(selectedDeck ?? deck, size: size)
                            case .settings: settings(deck)
                            case .progress: statistics(deck)
                            case .guide:
                                if let bird = guideBird { species(bird, size: size) }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 6).padding(.vertical, 6).padding(.bottom, 28)
                        .padding(.trailing, atlasGutter(size.width))
                    } else if loadFailed {
                        Text("BirdBrain study files are unavailable in this build.")
                    } else {
                        ProgressView("Opening BirdBrain…")
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .modifier(AtlasScrollStyle(enabled: page == .explore))
            .onChange(of: card?.id) {
                if page == .practice { reader.scrollTo("practice-top", anchor: .top) }
            }
            .onChange(of: showingPick) { _, picking in
                if page == .practice && !picking && answer != nil {
                    reader.scrollTo("practice-top", anchor: .top)
                }
            }
            .onChange(of: answer) { _, value in
                if page == .practice && reducedMotion && value != nil { reader.scrollTo("practice-top", anchor: .top) }
            }
            .task(id: screenID) {
                guard page == .explore, let id = atlasAnchor else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                reader.scrollTo("atlas-" + id, anchor: .center)
                atlasAnchor = nil
            }
            .task(id: earStats) {
                guard page == .progress else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                reader.scrollTo("perch-progress-top", anchor: .top)
            }
        }
    }

    private var trailEntry: some View {
        let trail = BirdingTrail.course
        let done = trail.current(progress)
        return Button { openPage(.trail) } label: {
            HStack(spacing: 9) {
                Label("Birding Trail", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                Text("\(done)/\(trail.steps.count)").monospacedDigit().opacity(0.75)
                Image(systemName: "chevron.right").font(.caption.bold())
            }
        }.buttonStyle(PerchButtonStyle(prominent: true, compact: phoneHome))
    }

    private func phoneCover(_ deck: PerchCatalog) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("PUT THAT BIRDBRAIN\nTO GOOD USE")
                .font(.custom("BirdBrainDisplay-Black", size: 29))
                .lineLimit(2).minimumScaleFactor(0.78)
                .shadow(color: .black.opacity(0.4), radius: 6, y: 2)
            trailEntry
            HStack(spacing: 10) {
                Button { beginPractice(deck) } label: {
                    Label("Free practice", systemImage: "play.fill").lineLimit(1).minimumScaleFactor(0.8)
                }.accessibilityLabel("Start Practicing")
                practiceRegion(inSession: false)
            }
            .buttonStyle(PerchButtonStyle(compact: true))
            .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
            Spacer(minLength: 12)
            dailyLesson(deck)
        }
        .modifier(MacRecentEntrance(delay: 0.09))
    }

    private func home(_ deck: PerchCatalog, size: CGSize) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            // Keep the feeding surface clear in the initial scroll position.
            HStack(alignment: .top, spacing: 20) {
                cover(deck, size: size)
                if size.width >= 1080 {
                    dailyLesson(deck).frame(width: min(440, size.width * 0.36))
                        .modifier(MacRecentEntrance(delay: 0.16))
                }
            }
            .frame(minHeight: max(215, size.height * 0.80 - 116), alignment: .top)
            if size.width < 1080 { dailyLesson(deck) }
            homeTools(deck, size: size).padding(14).perchGlass()
        }
    }

    private func cover(_ deck: PerchCatalog, size: CGSize) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("PUT THAT BIRDBRAIN\nTO GOOD USE")
                .font(.custom("BirdBrainDisplay-Black", size: min(57, max(32, size.width * 0.037))))
                .tracking(0).lineLimit(2).minimumScaleFactor(0.72)
                .shadow(color: .black.opacity(0.36), radius: 8, y: 2)
            Text("\(deck.birds.count) species   ·   \(deck.groups.count) groups")
                .font(.subheadline.weight(.medium))
                .foregroundColor(PerchPalette.ivory.opacity(0.84))
            trailEntry
            BirdBrainStack(vertical: compact, spacing: 12) {
                Button { beginPractice(deck) } label: {
                    Label("Free practice", systemImage: "play.fill")
                }.accessibilityLabel("Start Practicing")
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

        return VStack(alignment: .leading, spacing: phoneHome && size.height < 600 ? 10 : 12) {
            TimelineView(.periodic(from: Date(), by: 60)) { time in
                missions(deck, now: time.date, showBadges: false, panelHeight: phoneHome ? size.height : 0)
            }
            TimelineView(.periodic(from: Date(), by: 60)) { time in
                let choices = deck.candidates(progress, mode: .practice)
                let count = progress.count
                let due = choices.filter { progress.isDue($0.id, now: time.date, count: count) }.count
                let sounds = earProgress.scores.isEmpty ? [] : deck.birds.filter { atlas?.recordings[$0.id] != nil }
                let audioCount = earProgress.count
                let byEar = sounds.filter { earProgress.isDue($0.id, now: time.date, count: audioCount) }.count
                BirdBrainStack(vertical: compact && (!phoneHome || size.width < 330), spacing: 8) {
                    if due > 0 && choices.count > 1 {
                        Button {
                            startSelection(PerchCatalog(birds: choices, groups: deck.groups), byEar: false, reviewing: true)
                        } label: {
                            Text("Review \(due) by sight")
                                .minimumScaleFactor(0.85).frame(maxWidth: phoneHome ? .infinity : nil)
                        }
                    }
                    if byEar > 0 && sounds.count > 1 {
                        Button {
                            startSelection(PerchCatalog(birds: sounds, groups: deck.groups), byEar: true, reviewing: true)
                        } label: {
                            Text("Review \(byEar) by ear")
                                .minimumScaleFactor(0.85).frame(maxWidth: phoneHome ? .infinity : nil)
                        }
                    }
                }.buttonStyle(PerchButtonStyle(compact: true))
            }
            foldButton("More practice", detail: "", expanded: $expandPractice)
            if expandPractice {
                shortcuts
                milestones(deck)
            }
            if phoneHome {
                Spacer(minLength: 0)
                Divider()
                Text("\(deck.birds.count) species · \(deck.groups.count) groups")
                    .font(.subheadline).foregroundColor(PerchPalette.cream)
            } else {
                Divider()
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: size.width >= 760 ? 3 : 1), spacing: 10) {
                    tile(.guide, icon: "leaf.fill", subtitle: "\(deck.birds.filter { progress.unlocked($0.id) }.count) of \(deck.birds.count) in color", delay: 0.43)
                    tile(.progress, icon: "chart.bar.fill", subtitle: "\(progress.scores.count) of \(deck.birds.count) studied", delay: 0.45)
                    tile(.settings, icon: "slider.horizontal.3", subtitle: progress.groups.isEmpty ? "All groups" : "\(progress.groups.count) selected", delay: 0.51)
                }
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
                Text(bird.name).perchHeading(compact ? 26 : 34).fixedSize(horizontal: false, vertical: true)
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
                        if !compact { Text(favorite ? "Saved" : "Favorite") }
                    }
                }.buttonStyle(PerchButtonStyle(prominent: favorite))
                .animation(reducedMotion ? nil : .easeOut(duration: 0.16), value: favorite)
                .accessibilityLabel(favorite ? "Remove from favorites" : "Add to favorites")
            }
            if let taxon = atlas?.taxonomy?[bird.id] {
                Text((taxon.related == true ? "Related taxa · " : "") + taxon.name + " · " + taxon.family).font(.subheadline).italic().foregroundStyle(PerchPalette.ivory.opacity(0.72))
            }
        }
    }

    private func birdTile(_ bird: PerchCatalog.Bird) -> some View {
        let unlocked = progress.unlocked(bird.id)
        return Button {
            if page == .guide {
                guideAnchor = bird.id
                searchingGuide = false
            }
            if page == .explore { atlasAnchor = bird.id }
            fromRegion = page == .explore
            guideFeature = nil
            guideHighlights = true
            guidePhoto = 0
            guideBird = bird
            openPage(.guide)
        } label: {
            if page == .guide {
                guideCard(bird, unlocked: unlocked)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Color.black.opacity(0.16).frame(height: 132)
                        .overlay {
                            if let image = bird.photos.first {
                                PerchImage(file: "photos/" + image.file, fill: true).allowsHitTesting(false)
                                    .saturation(unlocked ? 1 : 0)
                            }
                        }.clipped().contentShape(Rectangle())
                        .overlay(alignment: .topTrailing) { collectionBadge(bird.id) }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(bird.name).font(.custom(CWorldFonts.poppins(.semibold), size: 14))
                            .lineLimit(1).minimumScaleFactor(0.72)
                        HStack {
                            let byEar = page == .explore && previewSounds
                            let record = byEar ? earProgress : progress
                            Label(record.mastery(bird.id).rawValue, systemImage: record.unlocked(bird.id) ? "checkmark.circle.fill" : "circle")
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
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.015, pressedScale: 0.98, lift: 2))
        .help(bird.name + " · " + bird.group)
    }

    private func guideCard(_ bird: PerchCatalog.Bird, unlocked: Bool) -> some View {
        let favorite = progress.favorites?.contains(bird.id) == true
        let recording = atlas?.recordings[bird.id] != nil
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Rectangle().fill(PerchPalette.charcoal)
            .aspectRatio(compact ? 1.02 : 1.23, contentMode: .fit)
            .overlay {
                if let image = bird.photos.first {
                    PerchImage(file: "photos/" + image.file, fill: true).allowsHitTesting(false)
                        .saturation(unlocked ? 1 : 0)
                }
            }
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.38),
                                       .init(color: .black.opacity(0.82), location: 1)],
                               startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
            }
            .overlay(alignment: .topTrailing) {
                if favorite || recording {
                    HStack(spacing: 6) {
                        if favorite { Image(systemName: "star.fill").foregroundColor(PerchPalette.gold) }
                        if recording { Image(systemName: "waveform") }
                    }.font(.caption2.bold()).padding(7).background(.black.opacity(0.55), in: Capsule()).padding(8)
                }
            }
            .overlay(alignment: .bottomLeading) {
                Text(bird.name).font(.custom(CWorldFonts.poppins(.semibold), size: compact ? 14 : 16))
                    .lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
                    .shadow(radius: 3).padding(12)
            }
            .clipShape(shape).contentShape(shape)
            .overlay(shape.strokeBorder(PerchPalette.ivory.opacity(0.13)).allowsHitTesting(false))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(bird.name + ", " + progress.collectionRank(bird.id)
                + (favorite ? ", favorite" : "") + (recording ? ", has recording" : ""))
    }

    // Catalyst's native popup picker uses the longest option as its intrinsic width.
    // Only the selected label participates in layout. Menu items keep their full titles.
    private func guideMenu(_ label: String, _ choices: [(String, String)], _ value: Binding<String>) -> some View {
        selectionMenu(label, choices, value, reset: "")
            .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.012, pressedScale: 0.97, lift: 1))
    }

    private func atlasMenu(_ label: String, _ choices: [(String, String)], _ value: Binding<String>, reset: String = "") -> some View {
        selectionMenu(label, choices, value, reset: reset)
            .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.015, pressedScale: 0.97, lift: 1))
    }

    private func selectionMenu(_ label: String, _ choices: [(String, String)], _ value: Binding<String>, reset: String) -> some View {
        let title = choices.first { $0.0 == value.wrappedValue }?.1 ?? label
        return Menu {
            Picker(label, selection: value) {
                Text(label).tag(reset)
                ForEach(choices, id: \.0) { item in Text(item.1).tag(item.0) }
            }.pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                Text(title).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.caption.bold())
            }
            .padding(.horizontal, 12).frame(minWidth: 0, maxWidth: .infinity, minHeight: 44)
            .foregroundColor(value.wrappedValue == reset ? PerchPalette.ivory : PerchPalette.cream)
            .background(PerchPalette.ivory.opacity(0.075), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .menuIndicator(.hidden)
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
            if guideAudioOnly && atlas?.recordings[id] == nil { return false }
            if !guideRank.isEmpty && guideRank != progress.collectionRank(id) { return false }
            switch guideShelf {
            case "Favorites": if progress.favorites?.contains(id) != true { return false }
            case "Recent discoveries": if dates[id] == nil { return false }
            default: break
            }
            return query.isEmpty || [bird.name, bird.group, taxon?.name ?? "", taxon?.family ?? ""]
                .contains { $0.localizedCaseInsensitiveContains(query) }
        }.sorted {
            if guideShelf == "Recent discoveries" { return (dates[$0.id] ?? .distantPast) > (dates[$1.id] ?? .distantPast) }
            return $0.name < $1.name
        }
    }

    private var guideFilterCount: Int {
        [guideGroup, guideRank, guideContinent, guideCountry, guideFamily, guideHabitat].filter { !$0.isEmpty }.count
            + (guideAudioOnly ? 1 : 0)
    }

    private func clearGuideFilters() {
        guideGroup = ""; guideRank = ""; guideContinent = ""
        guideCountry = ""; guideFamily = ""; guideHabitat = ""; guideAudioOnly = false
        selectionTick()
    }

    private var guideSearch: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundColor(PerchPalette.cream)
                TextField(compact ? "Search birds" : "Search birds, scientific names or groups", text: $guideQuery)
                    .textFieldStyle(.plain).focused($searchingGuide)
                    .autocorrectionDisabled().submitLabel(.search)
                    .accessibilityLabel("Search birds, scientific names or groups")
                if !guideQuery.isEmpty {
                    Button { guideQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                    }.buttonStyle(MacInteractiveButtonStyle()).accessibilityLabel("Clear search")
                }
            }
            .padding(.leading, 14).frame(minHeight: 46).perchGlass()
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(PerchPalette.cream.opacity(searchingGuide ? 0.6 : 0)).allowsHitTesting(false))
            Button {
                searchingGuide = false
                selectionTick()
                withAnimation(reducedMotion ? nil : .easeInOut(duration: 0.23)) { guideFiltersOpen.toggle() }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "line.3.horizontal.decrease")
                    if !compact { Text("Filters") }
                    if guideFilterCount > 0 { Text(String(guideFilterCount)).monospacedDigit() }
                }.frame(minWidth: 20, minHeight: 28)
            }
            .buttonStyle(PerchButtonStyle(prominent: guideFiltersOpen || guideFilterCount > 0, compact: true))
            .accessibilityLabel(guideFiltersOpen ? "Close filters" : "Show filters")
            .accessibilityValue("\(guideFilterCount) active")
        }
    }

    private func guideFilters(_ deck: PerchCatalog) -> some View {
        VStack(spacing: 12) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: compact ? 124 : 180), spacing: 10)], spacing: 10) {
                guideOptions("All levels", ["Undiscovered", "Discovered", "Familiar", "Mastered"], $guideRank)
                guideMenu("All groups", deck.groups.map { ($0.id, $0.name) }, $guideGroup)
                if let atlas {
                    guideOptions("All continents", (atlas.continents ?? [:]).filter { !$0.value.isEmpty }.keys.sorted(), $guideContinent)
                        .onChange(of: guideContinent) { _, _ in guideCountry = "" }
                    let countries = atlas.countries.filter {
                        guideContinent.isEmpty || atlas.continents?[guideContinent]?.contains($0.id) == true
                    }
                    guideMenu("All countries", countries.map { ($0.id, $0.name) }, $guideCountry)
                    guideOptions("All families", Set(atlas.taxonomy?.values.map(\.family) ?? []).sorted(), $guideFamily)
                    guideOptions("All habitats", Set(atlas.habitats.values.flatMap { $0 }).sorted(), $guideHabitat)
                }
            }
            HStack {
                Toggle("Has audio", isOn: $guideAudioOnly).toggleStyle(.switch).fixedSize().tint(PerchPalette.clay)
                Spacer()
                Button("Reset", action: clearGuideFilters).disabled(guideFilterCount == 0)
                    .buttonStyle(PerchButtonStyle(compact: true))
            }
        }.padding(12).perchGlass()
    }

    private func guide(_ deck: PerchCatalog) -> some View {
        let matches = guideMatches(deck)
        let columns = compact ? Array(repeating: GridItem(.flexible(), spacing: 10), count: 2)
                              : [GridItem(.adaptive(minimum: 210), spacing: 16)]
        return VStack(spacing: 10) {
            guideSearch
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if guideFiltersOpen {
                            guideFilters(deck).transition(reducedMotion ? .identity : .opacity.combined(with: .move(edge: .top)))
                        }
                        HStack {
                            let shelves = ["", "Favorites", "Recent discoveries"]
                            BirdBrainSegments(titles: ["All", "Favorites", "Recent"], selection: Binding(
                                get: { shelves.firstIndex(of: guideShelf) ?? 0 }, set: { guideShelf = shelves[$0] }))
                                .frame(maxWidth: 360)
                            Spacer(minLength: 0)
                            Text(matches.count.formatted()).font(.subheadline.monospacedDigit())
                                .foregroundColor(PerchPalette.cream).contentTransition(.numericText())
                                .accessibilityLabel("\(matches.count) species")
                        }
                        if matches.isEmpty {
                            VStack(spacing: 14) {
                                Image(systemName: guideShelf == "Favorites" ? "star" : "magnifyingglass").font(.title)
                                Text("No matching birds").font(.headline)
                                Text(guideShelf == "Favorites" ? "Tap the star on a bird to save it here, or check your filters." :
                                     guideShelf == "Recent discoveries" ? "New discoveries appear here after practice." : "Try another name or clear your filters.")
                                    .foregroundColor(PerchPalette.ivory.opacity(0.75)).multilineTextAlignment(.center)
                                Button("Show all birds") {
                                    guideQuery = ""; guideShelf = ""; clearGuideFilters()
                                }
                            }.frame(maxWidth: .infinity).padding(24).perchGlass()
                        } else {
                            LazyVGrid(columns: columns, spacing: compact ? 10 : 16) {
                                ForEach(matches) { bird in birdTile(bird).id(bird.id) }
                            }
                        }
                    }.padding(.vertical, 5).id("guide-top")
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: guideFiltersOpen) { _, open in
                    if open { reader.scrollTo("guide-top", anchor: .top) }
                }
                .onChange(of: guideQuery) { reader.scrollTo("guide-top", anchor: .top) }
                .onChange(of: guideShelf) { selectionTick() }
                .task {
                    guard let anchor = guideAnchor else { return }
                    guideAnchor = nil
                    await Task.yield()
                    if matches.contains(where: { $0.id == anchor }) { reader.scrollTo(anchor, anchor: .center) }
                }
            }
        }.padding(.horizontal, 5)
    }

    private func species(_ bird: PerchCatalog.Bird, size: CGSize) -> some View {
        let wide = !compact && size.width >= 950
        return VStack(alignment: .leading, spacing: 16) {
            speciesHeader(bird)
            if wide {
                HStack(alignment: .top, spacing: 24) {
                    speciesGallery(bird, size: size, wide: true)
                    speciesDetails(bird).frame(width: min(440, size.width * 0.36))
                }
            } else {
                speciesGallery(bird, size: size, wide: false)
                speciesDetails(bird)
            }
        }
        .padding(compact ? 12 : 22).perchGlass()
        .frame(maxWidth: wide ? 1280 : 740)
        .frame(maxWidth: .infinity)
    }

    private func speciesGallery(_ bird: PerchCatalog.Bird, size: CGSize, wide: Bool) -> some View {
        let score = progress.scores[bird.id, default: .init()]
        return VStack(alignment: .leading, spacing: 10) {
            if bird.photos.indices.contains(guidePhoto) {
                let image = bird.photos[guidePhoto]
                let clue = image.guideMarks?.first { $0.feature == guideFeature } ?? image.primaryMark
                let step = photoStepper($guidePhoto, count: bird.photos.count)
                VStack(spacing: 8) {
                    ZStack {
                        StudyPhoto(photo: image, mark: speciesTab == 0 && guideHighlights && !findingMark ? clue : nil,
                                   challenge: speciesTab == 0 && findingMark ? clue : nil, onGuess: { hit in
                            respond(hit)
                            markHit = hit
                            findingMark = false
                            guideHighlights = true
                        })
                            .id(image.file).transition(slide(CGFloat(photoStep) * (compact ? 64 : 104)))
                    }
                        .frame(height: wide ? min(580, max(300, size.height * 0.57)) : min(360, max(200, size.height * 0.34)))
                        .saturation(score.correct > 0 ? 1 : 0)
                        .background(.black.opacity(0.22))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            credit(image).font(.caption).lineLimit(1)
                            Spacer(minLength: 6)
                            photoControls(guidePhoto, count: bird.photos.count, step: step)
                        }
                        VStack(spacing: 4) {
                            photoControls(guidePhoto, count: bird.photos.count, step: step)
                            credit(image).font(.caption).lineLimit(2)
                        }
                    }
                }
                .modifier(PhotoKeys(step: step, count: bird.photos.count, focused: $photoFocused))
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func speciesMarks(_ bird: PerchCatalog.Bird) -> some View {
        if bird.photos.indices.contains(guidePhoto) {
            let image = bird.photos[guidePhoto]
            if let clue = image.guideMarks?.first(where: { $0.feature == guideFeature }) ?? image.primaryMark {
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
    }

    private func speciesDetails(_ bird: PerchCatalog.Bird) -> some View {
        let hasAudio = atlas?.recordings[bird.id] != nil
        return VStack(alignment: .leading, spacing: 16) {
            Picker("Bird details", selection: $speciesTab) {
                Text("Identify").tag(0)
                if hasAudio { Text("Listen").tag(1) }
                Text("Progress").tag(2)
            }
            .pickerStyle(.segmented).labelsHidden()
            .onChange(of: speciesTab) { _, tab in
                selectionTick()
                if tab != 1 { audio.stop() }
                findingMark = false
                markHit = nil
            }
            VStack(alignment: .leading, spacing: 14) {
                switch speciesTab {
                case 1:
                    soundButton(bird)
                    if let error = audio.error { Text(error).font(.caption) }
                case 2:
                    speciesProgress(bird, record: progress, title: "By sight")
                    if hasAudio {
                        Divider()
                        speciesProgress(bird, record: earProgress, title: "By ear")
                    }
                default:
                    speciesMarks(bird)
                    Text(bird.group).font(.subheadline.weight(.semibold)).foregroundColor(PerchPalette.cream)
                    Text(bird.cueHeading).font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                    if let tips = bird.identificationTips { Text(tips).fixedSize(horizontal: false, vertical: true) }
                    if let pair = FieldGuide.pair(for: bird.id) {
                        Label(pair.takeaway, systemImage: "rectangle.split.2x1")
                            .font(.callout).foregroundColor(PerchPalette.cream)
                            .padding(12).perchCard()
                    }
                    if let description = bird.description {
                        DisclosureGroup("About this bird") {
                            Text(description).font(.callout).padding(.top, 8).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let atlas {
                        DisclosureGroup("Where to study") {
                            StudyCoverage(areas: atlas.coverage(bird.id), continents: atlas.continents ?? [:]).padding(.top, 8)
                        }
                    }
                    if !progress.unlocked(bird.id) {
                        Label("Identify this bird in practice to unlock color.", systemImage: "lock")
                            .font(.caption).foregroundStyle(PerchPalette.ivory.opacity(0.7))
                    }
                }
            }
            .id(speciesTab).transition(reducedMotion ? .identity : .opacity)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .animation(reducedMotion ? nil : .easeInOut(duration: 0.2), value: speciesTab)
    }

    private func speciesProgress(_ bird: PerchCatalog.Bird, record: PerchProgress, title: String) -> some View {
        let score = record.scores[bird.id, default: .init()]
        return VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.headline)
            MasteryMeter(level: record.mastery(bird.id))
            if score.total > 0 {
                Text("\(score.correct) of \(score.total) correct · \(score.percentage) accuracy")
            } else {
                Text("No attempts yet").foregroundStyle(PerchPalette.ivory.opacity(0.7))
            }
            if let review = record.reviews?[bird.id] {
                if let estimate = review.recall(at: Date()) {
                    Text("Estimated recall · " + estimate.formatted(.percent.precision(.fractionLength(0))))
                }
                Text(record.isDue(bird.id, now: Date()) ? "Ready for review" :
                     "Next review by " + review.due.formatted(date: .abbreviated, time: .shortened))
                    .foregroundColor(PerchPalette.cream)
            }
        }.font(.subheadline)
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
            withAnimation(reducedMotion ? nil : .spring(response: 0.35, dampingFraction: 0.89)) { expanded.wrappedValue.toggle() }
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

    private func missions(_ deck: PerchCatalog, now: Date, showBadges: Bool, panelHeight: CGFloat = 0) -> some View {
        let report = BirdMissions(deck.birds, sight: progress, ear: earProgress, now: now)
        return VStack(alignment: .leading, spacing: 10) {
            StreakRibbon(replay: { streakDay = report }, report: report, compact: compact || panelHeight > 0, panelHeight: panelHeight)
                .id(report.weekday)
            let items = showBadges ? report.badges : report.quests
            let earned = items.filter { $0.tier > 0 }.count
            foldButton(showBadges ? "Field badges" : "Daily quests",
                       detail: "\(earned)/\(items.count) " + (showBadges ? "earned" : "done"),
                       expanded: showBadges ? $expandBadges : $expandQuests)
            if showBadges ? expandBadges : expandQuests {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                    ForEach(items) { goal in
                        if showBadges {
                            BadgeTile(goal: goal) { if touchEnabled { cues.selection.selectionChanged() } }
                        } else if goal.complete {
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

    private func activityDay(_ date: Date, today: Date, progress: PerchProgress) -> some View {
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

    private func analytics(now: Date, progress: PerchProgress) -> some View {
        let calendar = Calendar.current
        let week = progress.week(ending: now)
        let previous = progress.week(ending: calendar.date(byAdding: .day, value: -7, to: now)!)
        let dates = (0..<28).map { calendar.date(byAdding: .day, value: $0 - 27, to: now)! }
        return VStack(alignment: .leading, spacing: 12) {
            Text("Activity · 28 days").perchHeading(22)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(dates, id: \.self) { date in
                    activityDay(date, today: now, progress: progress)
                }
            }
            Text("Brighter days have more answers.").font(.caption)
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
        if !selection { onExpedition = false; listening = false; reviewOnly = false; selectedDeck = nil }
        card = nil
        upcoming = nil
        session = .init()
        streak = 0
        studyMode = mode
        openPage(.practice)
        next(deck)
    }

    private func advance(_ deck: PerchCatalog, from question: PerchCatalog.Question, retry: Bool = false) {
        guard card?.id == question.id, answer != nil, !showingPick else { return }
        cues.cancelPulse()
        if touchEnabled && lesson?.complete != true { cues.crisp.impactOccurred(intensity: 0.42) }
        next(deck, retry: retry)
    }

    private func next(_ deck: PerchCatalog, retry: Bool = false) {
        audio.stop()
        preparation?.cancel()
        let prepared = retry ? nil : upcoming
        let preparedTrack = prepared == nil ? nil : pendingTrack
        pendingTrack = nil
        upcoming = nil
        if lesson?.complete == true {
            showingLessonFinish = true
            openPage(.recap)
            return
        }
        if let lesson = lesson { listening = lesson.nextIsAudio }
        let current = card
        let avoid = retry ? current?.photos[photo].file : nil
        var record = activeRecord
        if selectedDeck != nil { record.groups.removeAll(); record.localFilter = onExpedition ? .init() : locationFilter }
        if reviewOnly && !retry {
            let count = record.count
            let now = Date()
            remainingReviews = deck.birds.lazy.filter { record.isDue($0.id, now: now, count: count) }.count
            if remainingReviews == 0 {
                reviewOnly = false
                selectedDeck = nil
                listening = false
                openPage(.home)
                return
            }
        }
        let newCard = prepared ?? lesson?.next(visual: progress, hearing: earProgress, atlas: atlas) ?? deck.question(record, previous: current?.bird.id, mode: studyMode,
                                    retry: retry ? current : nil, avoid: avoid, regional: !onExpedition && !reviewOnly && selectedDeck != nil && !locationFilter.region.isEmpty, hearing: listening, reviewOnly: reviewOnly, atlas: atlas)
        if listening, let id = newCard?.bird.id {
            let choices = atlas?.tracks(id) ?? []
            let last = earProgress.reviews?[id]?.file
            let fresh = choices.indices.filter { (choices[$0].file ?? id) != last }
            tracks[id] = preparedTrack ?? fresh.randomElement() ?? 0
        }
        withAnimation(reducedMotion ? nil : .timingCurve(0.2, 0.78, 0.22, 1, duration: 0.31)) {
            showSoundHints = false
            coachZoom = 1
            card = newCard
            showingPick = false
            answer = nil
            photo = 0
            showDetails = false
            comparingSecond = false
            hintStep = 0
            confidence = 3
            zoom = false
            highlights = true
            feature = nil
        }
        if lesson == nil, !reviewOnly, studyMode != .personal, studyMode != .mistakes, let current = newCard {
            prepareNext(deck, after: current, anticipating: true)
        }
    }

    private func prepareNext(_ deck: PerchCatalog, after current: PerchCatalog.Question, anticipating: Bool) {
        guard lesson?.complete != true else { return }
        preparation?.cancel()
        let daily = lesson, hearing = daily?.nextIsAudio ?? listening
        let visual = progress, ear = earProgress, map = atlas, mode = studyMode
        let review = reviewOnly, selected = selectedDeck != nil, filter = onExpedition ? PerchAtlas.Filter() : locationFilter
        preparation = Task {
            let job = Task.detached(priority: .userInitiated) {
                if let daily { return daily.next(visual: visual, hearing: ear, atlas: map) }
                var record = hearing ? ear : visual
                if selected { record.groups.removeAll(); record.localFilter = filter }
                return deck.question(record, previous: current.bird.id, mode: mode,
                    anticipatingAnswer: anticipating, regional: selected && !review && !filter.region.isEmpty,
                    hearing: hearing, reviewOnly: review, atlas: map)
            }
            guard let candidate = await job.value, !Task.isCancelled, card?.id == current.id else { return }
            if hearing {
                let id = candidate.bird.id, choices = map?.tracks(candidate.bird.id) ?? []
                let last = ear.reviews?[id]?.file
                let index = choices.indices.filter { (choices[$0].file ?? id) != last }.randomElement() ?? 0
                pendingTrack = index
                upcoming = candidate
                guard !ProcessInfo.processInfo.isLowPowerModeEnabled, choices.indices.contains(index) else { return }
                let file = choices[index].file ?? id
                _ = try? await PerchMedia.shared.load("clips/" + file + ".m4a", prefetch: true)
            } else { upcoming = candidate }
        }
    }

    private func choose(_ option: PerchCatalog.Bird, on question: PerchCatalog.Question) {
        guard question.id == card?.id, answer == nil, lesson?.complete != true else { return }
        let hit = option.id == question.bird.id
        if listening, audio.current == clipID(question.bird.id) {
            // Keep the analyzed clip available on the answer screen without replaying it.
            audio.yieldPlayback()
            audio.clearPhrase()
            audio.seek(to: 0)
        } else { audio.stop() }
        respond(hit, run: hit ? streak + 1 : 0)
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
        if question.challenge == nil {
            let finished = lesson?.length == session.total ? lesson?.length : nil
            sessionHonors.perfect = finished != nil && session.correct == session.total
            var history = activeRecord
            history.trackFieldFacts(id: question.bird.id, hit: hit, run: streak, length: finished,
                                    correct: session.correct, area: selectedDeck != nil && !reviewOnly && !onExpedition ? continentName : "",
                                    choices: question.options.map(\.id), now: now, group: question.bird.groupId)
            if listening { earProgress = history } else { progress = history }
        }
        let report = BirdMissions(birds, sight: progress, ear: earProgress, now: now)
        if report.tier > before.tier { sessionHonors.promotion = report.title }
        if report.expeditionCount >= 5 && before.expeditionCount < 5 { sessionHonors.expedition = report.expedition.name }
        for (pin, old) in zip(report.badges, before.badges) where pin.tier > old.tier {
            let key = "at:\(pin.id):\(pin.tier)"
            if listening { earProgress.badgeFacts?[key] = Int(now.timeIntervalSince1970) }
            else { progress.badgeFacts?[key] = Int(now.timeIntervalSince1970) }
            sessionHonors.pins.removeAll { $0.id == pin.id }
            sessionHonors.pins.insert(pin, at: 0)
        }
        rewards = question.challenge == nil ? report.rewards(since: before) : []
        let after = activeRecord.mastery(question.bird.id)
        if justUnlocked {
            sessionHonors.discoveries[question.bird.id] = .init(name: question.bird.name, file: question.photos[photo].file)
        }
        if question.challenge == nil {
            let skill = (listening ? "ear:" : "sight:") + question.bird.id
            if prior != .mastered && after == .mastered {
                sessionHonors.mastery[skill] = question.bird.name + (listening ? " by ear" : " by sight")
            } else if after != .mastered {
                sessionHonors.mastery[skill] = nil
            }
        }
        let ranks = PerchProgress.Mastery.allCases
        let improved = prior != .unseen && ranks.firstIndex(of: after)! > ranks.firstIndex(of: prior)!
        promoted = improved
        lesson?.results.append(.init(bird: question.bird, heard: listening, choice: option.id, improved: improved, unsure: unsure,
                                     testedPhoto: listening ? nil : question.photos[photo]))
        if let lesson, lesson.complete, let step = lesson.trail {
            step.finish(&progress, correct: lesson.results.filter(\.hit).count, total: lesson.results.count)
        }
        if lesson != nil || reviewOnly || upcoming == nil, let deck = selectedDeck ?? catalog {
            prepareNext(deck, after: question, anticipating: false)
        }
        save()
        withAnimation(reducedMotion ? nil : .easeInOut(duration: 0.28)) {
            zoom = false
            showingPick = !reducedMotion
            if report.streak > before.streak { streakDay = report }
            answer = option.id
        }
        if showingPick {
            DispatchQueue.main.asyncAfter(deadline: .now() + (hit ? 0.43 : 0.63)) {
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
            return (lesson.trail?.title ?? (listening ? "Listen" : "Identify")) + " · \(min(session.total + (answer == nil ? 1 : 0), lesson.length)) of \(lesson.length)"
        }
        if reviewOnly { return (listening ? "Birdsong" : "Review") + " · \(max(0, remainingReviews - (answer == nil ? 0 : 1))) left" }
        if listening {
            if selectedDeck != nil && !locationFilter.region.isEmpty {
                let region = locationFilter.region
                let place = atlas?.regions.first { $0.id == region }?.name ?? region
                return "Birdsong · " + place
            }
            return "Birdsong"
        }
        if onExpedition { return "Expedition" }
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
            VStack(alignment: .leading, spacing: compact ? 9 : 16) {
                HStack(spacing: compact ? 6 : 14) {
                    Text(sessionName).bold().lineLimit(1).minimumScaleFactor(0.8)
                    if studyMode == .practice && lesson == nil && !listening && !reviewOnly && !onExpedition {
                        practiceRegion(inSession: true)
                    }
                    if card.review && !compact && !reviewOnly { Text("Review").foregroundColor(PerchPalette.gold) }
                    Spacer()
                    if lesson == nil && !reviewOnly {
                        Text("\(session.correct) / \(session.total)" + (compact ? "" : " correct"))
                        .contentTransition(reducedMotion ? .identity : .numericText())
                        .animation(reducedMotion ? nil : .easeOut(duration: 0.2), value: session.total)
                        .fixedSize().accessibilityLabel("\(session.correct) of \(session.total) correct")
                    }
                    if streak >= 2 && (answer == nil || showingPick || streak == 2) {
                        HStack(spacing: 2) {
                            StreakFlame(celebration: true, streak: max(3, streak)).frame(width: 34, height: 34)
                            Text(compact ? "\(streak)" : "\(streak) in a row").bold()
                                .foregroundColor(PerchPalette.cream).fixedSize()
                        }.accessibilityElement(children: .ignore).accessibilityLabel("\(streak) correct in a row")
                        .transition(reducedMotion ? .identity : .scale.combined(with: .opacity))
                    }
                }.font(compact ? .subheadline : .body).monospacedDigit()
                if let lesson {
                    LessonTrack(done: session.total, total: lesson.length)
                }
                Group {
                    if !showingPick, let selected = card.options.first(where: { $0.id == answer }) {
                        feedback(deck, card, selected, size)
                            .transition(reducedMotion ? .identity : .opacity.combined(with: .offset(y: compact ? 38 : 52)))
                    } else if listening {
                        BirdBrainStack(vertical: size.width < 780, spacing: compact ? 10 : 22) {
                            listeningCard(card)
                            answers(card).frame(maxWidth: .infinity)
                                .disabled(audio.current != clipID(card.bird.id) || audio.error != nil)
                        }.transition(.opacity)
                    } else if size.width >= 830 && !zoom {
                        HStack(alignment: .center, spacing: 26) {
                            gallery(card, height: max(285, min(780, size.height - 230)))
                                .frame(width: min(875, size.width * 0.54))
                            answers(card)
                        }.transition(.opacity)
                    } else {
                        gallery(card, height: zoom ? max(320, size.height - 190) : compact ? max(150, min(310, size.height - CGFloat(card.options.count) * 57 - 258)) : min(340, size.height * 0.43))
                        answers(card)
                    }
                }
                .id(card.id)
                .transition(slide(card.challenge != nil ? 98 : 55))
            }
            .task(id: upcoming?.id, priority: .utility) {
                // Prioritize the visible photo, then the next bird's first frame.
                if !listening, answer == nil, let first = card.photos.first {
                    _ = await PerchPhotos.shared.image("photos/" + first.file)
                }
                guard !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
                let currentExtras = listening ? [] : Array(card.photos.dropFirst())
                let nextPhotos = (lesson?.nextIsAudio ?? listening) ? [] : (upcoming?.photos ?? [])
                for item in Array(nextPhotos.prefix(1)) + currentExtras + Array(nextPhotos.dropFirst()) {
                    guard !Task.isCancelled else { return }
                    _ = await PerchPhotos.shared.image("photos/" + item.file, prefetch: true)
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
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard answer == nil else { return }
                        selectionTick()
                        withAnimation(reducedMotion ? nil : .easeOut(duration: 0.23)) { zoom.toggle() }
                    }
                HStack {
                    credit(image, reveal: false).font(.footnote).lineLimit(2)
                    Spacer()
                    photoControls(photo, count: card.photos.count, step: step)
                    Button {
                        selectionTick()
                        withAnimation(reducedMotion ? nil : .easeOut(duration: 0.23)) { zoom.toggle() }
                    } label: {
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
                    .font(.caption.bold())
                    .foregroundStyle(difficulty == .beginner ? PerchPalette.correct : difficulty == .intermediate ? PerchPalette.cream : difficulty == .advanced ? PerchPalette.gold : PerchPalette.retry)
            }
            if let answer {
                let hit = answer == card.bird.id
                Label(hit ? "Correct!" : "Not quite", systemImage: hit ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.title2.bold()).foregroundStyle(hit ? PerchPalette.correct : PerchPalette.retry)
                    .transition(reducedMotion ? .identity : .scale(scale: 0.8, anchor: .leading).combined(with: .opacity))
            } else {
                Text(listening ? "Which bird do you hear?" : "What bird is this?").perchHeading(compact ? 23 : 29)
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
                        withAnimation(reducedMotion ? nil : .easeOut(duration: 0.18)) { hintStep = (hintStep + 1) % 3 }
                    }.buttonStyle(PerchButtonStyle(compact: true)).disabled(answer != nil)
                }
                confidencePicker
                if !listening && !compact {
                    Text(zoom ? "Drag the photo to explore it. Space to fit." : "Number keys to answer · Space to zoom")
                        .font(.footnote).foregroundColor(PerchPalette.ivory.opacity(0.7))
                }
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
        // Prefer a tailored takeaway, avoiding a repetition of the two captions.
        let takeaway = lesson?.next
        let distinction = (takeaway?.isEmpty == false && takeaway?.contains(bird.fieldCue) == false) ? takeaway : prompt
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
        let columns = alternative != nil && size.width >= 370 ? 2 : 1
        let height = compact ? min(185, size.height * 0.215) : min(320, max(170, size.height * 0.33))
        return VStack(alignment: .leading, spacing: 14) {
            BirdBrainStack(vertical: compact, spacing: 10) {
                BirdVerdict(streak: streak, hit: hit, name: bird.name)
                if !compact { Spacer(minLength: 6) }
                HStack(spacing: 14) {
                    if !listening && !reviewOnly && self.lesson == nil {
                        Button("Try another photo") { advance(deck, from: card, retry: true) }
                            .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.02)).font(.subheadline.bold()).foregroundStyle(hot ? PerchPalette.ivory : PerchPalette.charcoal)
                    }
                    if compact { Spacer(minLength: 0) }
                    Button(self.lesson?.complete == true ? "See results →" : "Next Bird →") { advance(deck, from: card) }
                        .buttonStyle(PracticeAdvanceStyle()).keyboardShortcut(.defaultAction)
                }
            }
            .padding(compact ? 10 : 15)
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
            if justUnlocked { DiscoveryBadge().transition(.opacity) }
            if hit && (studyMode == .mistakes || studyMode == .personal) {
                Label("You recognized a bird you mixed up before", systemImage: "checkmark.circle")
                    .font(.subheadline.bold()).foregroundStyle(PerchPalette.correct)
            }
            if card.prompt == .silhouette, let hint = image.outlineHint {
                Label(hint, systemImage: "viewfinder").foregroundColor(PerchPalette.cream)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !listening, alternative == nil {
                fieldClue(bird, correct: hit)
            }
            if listening {
                if let error = audio.error { Text(error) }
                if let other = alternative,
                   let first = atlas?.tracks(bird.id).first(where: { ($0.file ?? bird.id) == clipID(bird.id) })?.focus,
                   let second = atlas?.tracks(other.id).first(where: { ($0.file ?? other.id) == clipID(other.id) })?.focus {
                    Text(first.compare(second)).foregroundColor(PerchPalette.cream)
                } else {
                    Text(alternative == nil ? "Listen again for the rhythm and spacing." : "Compare the pitch, spacing and length of each note.")
                    .foregroundColor(PerchPalette.cream)
                }
            }
            if !listening, let distinction {
                BirdBrainStack(vertical: compact, spacing: 10) {
                    Label(distinction, systemImage: "eye.fill")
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
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(PerchPalette.cream.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
            }
            if !listening && (!features.isEmpty || alternative != nil) {
                DisclosureGroup("Field marks & zoom") {
                    VStack(alignment: .leading, spacing: 8) {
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
                    }
                }.font(.subheadline)
            }
            if listening, let other = alternative, let reference {
                HStack(spacing: 8) {
                    recordingChoice(bird, second: false, label: "A · Correct")
                    recordingChoice(other, second: true, label: hit ? "B · Similar" : "B · Your choice")
                }
                let current = comparingSecond ? other : bird
                evidence(current, photo: comparingSecond ? reference : image, mark: nil,
                         title: "Recording", height: height)
                    .id(current.id).transition(.opacity)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .top), count: columns), spacing: 12) {
                    evidence(bird, photo: comparison?.actual ?? image, mark: actualMark,
                             title: "Correct answer", height: height, paired: alternative != nil)
                        .modifier(DiscoveryReveal(enabled: justUnlocked && !reducedMotion))
                    if let other = alternative, let reference {
                        evidence(other, photo: reference, mark: otherMark,
                                 title: hit ? "Similar species" : "Your choice", height: height, paired: true)
                    }
                }
            }
            DisclosureGroup("More details & progress", isExpanded: $showDetails) {
                VStack(alignment: .leading, spacing: 10) {
                    if !listening, let lesson {
                        Text(lesson.context)
                        if distinction != lesson.next { Text(lesson.next).foregroundColor(PerchPalette.cream) }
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
                    if let tips = bird.identificationTips, !tips.contains(bird.fieldCue) {
                        Text(tips).fixedSize(horizontal: false, vertical: true)
                    }
                    if let description = bird.description {
                        DisclosureGroup("More about " + bird.name) { Text(description).padding(.top, 8) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
            }
            .animation(reducedMotion ? nil : .easeInOut(duration: 0.23), value: showDetails)
        }
    }

    private func recordingChoice(_ bird: PerchCatalog.Bird, second: Bool, label: String) -> some View {
        Button {
            selectionTick()
            audio.toggle(clipID(bird.id), restart: true)
            withAnimation(reducedMotion ? nil : .easeInOut(duration: 0.2)) { comparingSecond = second }
        } label: {
            VStack(spacing: 3) {
                Text(label).font(.caption)
                Text(bird.name).font(.subheadline.bold()).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(PerchButtonStyle(prominent: comparingSecond == second, compact: true))
        .accessibilityAddTraits(comparingSecond == second ? .isSelected : [])
        .keyboardShortcut(second ? "b" : "a", modifiers: [])
        .accessibilityHint("Play this recording")
        .task(id: clipID(bird.id)) {
            guard !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
            _ = try? await PerchMedia.shared.load("clips/" + clipID(bird.id) + ".m4a", prefetch: true)
        }
    }

    private func evidence(_ bird: PerchCatalog.Bird, photo: PerchCatalog.Bird.Photo,
                          mark: FieldGuide.Mark?, title: String, height: CGFloat, paired: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if paired {
                let prefix = listening ? (title == "Correct answer" ? "A · " : "B · ") : ""
                Text(prefix + title.uppercased())
                    .font(.caption.bold()).foregroundColor(title == "Your choice" ? PerchPalette.retry : PerchPalette.correct)
                Text(bird.name).perchHeading(compact ? 17 : 20)
            }
            if listening { soundButton(bird) }
            let visual = VStack(alignment: .leading, spacing: 6) {
                StudyPhoto(photo: photo, mark: highlights ? mark : nil)
                    .scaleEffect(coachZoom, anchor: UnitPoint(x: mark?.x ?? 0.5, y: mark?.y ?? 0.5))
                    .clipped().id(photo.file)
                    .animation(reducedMotion ? nil : .easeInOut(duration: 0.26), value: mark?.feature)
                    .frame(height: height).background(Color.black.opacity(0.22))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                if let mark, highlights {
                    Text(mark.feature + " · " + mark.note).fixedSize(horizontal: false, vertical: true)
                } else if paired || listening {
                    Text(bird.cueHeading).foregroundColor(PerchPalette.cream).fixedSize(horizontal: false, vertical: true)
                }
                credit(photo).font(.caption).foregroundColor(PerchPalette.ivory.opacity(0.68))
            }
            if listening {
                DisclosureGroup("Reference photo") { visual }.font(.subheadline)
            } else { visual }
        }
        .padding(compact ? 9 : 12).perchGlass()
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
                    Toggle("Auto-play listening questions", isOn: $autoplay).tint(PerchPalette.gold)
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
                    BirdBrainStack(vertical: compact, spacing: 8) {
                        Text("Most common mix-ups").bold()
                        if !compact { Spacer() }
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

    private func progressSummary(_ deck: PerchCatalog, history: PerchProgress, studied: Int, now: Date) -> some View {
        let total = history.scores.values.reduce(into: PerchProgress.Score()) {
            $0.correct += $1.correct
            $0.total += $1.total
        }
        let available = earStats ? deck.birds.filter { atlas?.recordings[$0.id] != nil } : deck.birds
        let due = available.filter { history.isDue($0.id, now: now) }.count
        let review = due > 0 && available.count > 1
        let diameter: CGFloat = compact ? 98 : 126
        return HStack(spacing: compact ? 16 : 30) {
            ZStack {
                Circle().stroke(PerchPalette.ivory.opacity(0.1), lineWidth: 7)
                Circle().trim(from: 0, to: showAccuracy || reducedMotion ? total.accuracy : 0)
                    .stroke(PerchPalette.cream, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 1) {
                    Text(total.total > 0 ? total.percentage : "—")
                        .font(.system(size: compact ? 24 : 32, weight: .bold, design: .rounded))
                        .monospacedDigit().contentTransition(.numericText())
                    Text("Accuracy").font(.caption)
                }
            }
            .frame(width: diameter, height: diameter)
            .foregroundColor(PerchPalette.cream)
            .accessibilityElement(children: .combine)
            .animation(reducedMotion ? nil : .easeOut(duration: 0.55), value: showAccuracy)
            .animation(reducedMotion ? nil : .easeOut(duration: 0.35), value: total.accuracy)
            .onAppear { showAccuracy = true }
            .onDisappear { showAccuracy = false }
            VStack(alignment: .leading, spacing: 6) {
                Text(studied == 0 ? "Start learning" : "\(studied.formatted()) \(studied == 1 ? "bird" : "birds") studied")
                    .perchHeading(compact ? 21 : 29)
                    .contentTransition(.numericText()).animation(reducedMotion ? nil : .easeOut(duration: 0.28), value: studied)
                Text(total.total == 0 ? (earStats ? "Practice with recordings" : "Identify your first bird") :
                        "\(total.correct.formatted()) of \(total.total.formatted()) correct")
                    .font(.subheadline).foregroundColor(PerchPalette.ivory.opacity(0.78))
                    .contentTransition(.numericText()).animation(reducedMotion ? nil : .easeOut(duration: 0.28), value: total.total)
                if compact { summaryAction(deck, available: available, review: review, due: due) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if !compact { summaryAction(deck, available: available, review: review, due: due) }
        }
        .padding(compact ? 16 : 24).perchGlass()
    }

    private func summaryAction(_ deck: PerchCatalog, available: [PerchCatalog.Bird], review: Bool, due: Int) -> some View {
        Button {
            if review || (earStats && available.count > 1) {
                startSelection(PerchCatalog(birds: available, groups: deck.groups), byEar: earStats, reviewing: review)
            } else if earStats { openPage(.explore) }
            else { beginPractice(deck) }
        } label: {
            HStack(spacing: 6) {
                Text(review ? "Review \(due)" : "Practice")
                Image(systemName: "arrow.right")
            }
        }.buttonStyle(PerchButtonStyle(prominent: true, compact: compact))
    }

    private func statistics(_ deck: PerchCatalog) -> some View {
        let history = earStats ? earProgress : progress
        let rows = deck.birds.filter { history.scores[$0.id] != nil }
        return VStack(spacing: 12) {
            TimelineView(.periodic(from: Date(), by: 60)) { time in
                VStack(spacing: 12) {
                    let report = BirdMissions(deck.birds, sight: progress, ear: earProgress, now: time.date)
                    ExpeditionCard(feedback: touchEnabled, report: report) {
                        let pool = deck.birds.filter { $0.groupId == report.expedition.group }
                        startSelection(PerchCatalog(birds: pool, groups: deck.groups), byEar: false, expedition: true)
                    }
            BirdBrainSegments(titles: ["By sight", "By ear"], selection: Binding(
                get: { earStats ? 1 : 0 }, set: { earStats = $0 == 1 }))
                .frame(maxWidth: 340)
                .onChange(of: earStats) { _, _ in statsSearch = ""; statsLimit = 30; selectionTick() }
                    progressSummary(deck, history: history, studied: rows.count, now: time.date)
                    foldButton("Friends", detail: "Weekly leaderboard", expanded: $showFriends)
                    if showFriends {
                        BirdCirclePanel(client: birdAccount.birdBrainClient(for: key), pins: report.badges).id(key).padding(16).perchCard()
                    }
                    missions(deck, now: time.date, showBadges: true)
                }
            }
            if !rows.isEmpty {
                foldButton("Review plan", detail: "", expanded: $showStudyFocus)
                if showStudyFocus {
                    studyFocus(deck, progress: history, rows: rows)
                }
                foldButton("Activity", detail: "28 days", expanded: $showActivity)
                if showActivity {
                    analytics(now: Date(), progress: history).frame(maxWidth: 620)
                }
                foldButton("Studied birds", detail: rows.count.formatted(), expanded: $showStudyRows)
                if showStudyRows {
                    studiedBirds(rows, progress: history)
                }
            }
            Label(birdStore.writing ? "Syncing profile…" : birdStore.offline ? "Saved on this device" : birdStore.waitingForFacts ? "Milestones saved on this device" : "Synced to profile",
                  systemImage: birdStore.writing ? "arrow.triangle.2.circlepath" : birdStore.offline ? "icloud.slash" : birdStore.waitingForFacts ? "icloud.and.arrow.up" : "checkmark.icloud")
                .font(.caption).foregroundStyle(PerchPalette.ivory.opacity(0.75)).padding(.top, 4)
        }
        .frame(maxWidth: 920).frame(maxWidth: .infinity)
    }

    private func studyFocus(_ deck: PerchCatalog, progress: PerchProgress, rows: [PerchCatalog.Bird]) -> some View {
        VStack(spacing: 10) {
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
            if !earStats { mixups(deck) }
        }
    }

    private func studiedBirds(_ birds: [PerchCatalog.Bird], progress: PerchProgress) -> some View {
        let numberWidth: CGFloat = compact ? 60 : 110
        let rows = birds.sorted { lhs, rhs in
            let a = ascending ? lhs : rhs
            let b = ascending ? rhs : lhs
            let x = progress.scores[a.id, default: .init()]
            let y = progress.scores[b.id, default: .init()]
            if order == .accuracy && x.accuracy != y.accuracy { return x.accuracy < y.accuracy }
            if order == .seen && x.total != y.total { return x.total < y.total }
            return a.name < b.name
        }
        return VStack(spacing: 8) {
            let filtered = statsSearch.isEmpty ? rows : rows.filter { $0.name.localizedCaseInsensitiveContains(statsSearch) }
            HStack {
                Image(systemName: "magnifyingglass").accessibilityHidden(true)
                TextField("Find a studied bird", text: $statsSearch)
                    .accessibilityLabel("Find a studied bird")
                    .textFieldStyle(.plain).autocorrectionDisabled()
                    .onChange(of: statsSearch) { _, _ in statsLimit = 30 }
                if !statsSearch.isEmpty {
                    Button { statsSearch = "" } label: { Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44) }
                        .accessibilityLabel("Clear search")
                }
            }.padding(.horizontal).frame(minHeight: 46).perchCard()
            if filtered.isEmpty { Text("No matching birds") } else {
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
            }
            Button(earStats ? "Clear listening progress" : "Clear visual progress", role: .destructive) { clearing = true }
                .alert("Clear \(earStats ? "listening" : "visual") progress for this profile across all devices?", isPresented: $clearing) {
                    Button("Cancel", role: .cancel) {}
                    Button("Clear", role: .destructive) {
                        if earStats { earProgress.clearHistory() } else { self.progress.clearHistory() }
                        save()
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
        VStack(alignment: .leading, spacing: 12) {
            if !areas.isEmpty {
                let values = Dictionary(uniqueKeysWithValues: areas.map { ($0.id, GlobeStat(label: $0.name, level: 1)) })
                GlobeSurface(values: values, selected: "", layer: 0, target: nil, focus: arrived ? center : "",
                             revision: arrived ? 1 : 0, reduce: reduce, spin: false, hover: .constant(nil),
                             spinning: .constant(false), select: { _ in })
                    .frame(maxWidth: .infinity).frame(height: 200).allowsHitTesting(false)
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

// Scoped to the current catalog. Paging, rotating and switching regions reuse the same map totals.
@MainActor private final class AtlasMemo {
    private var key: [String] = []
    private var cached: (PerchCatalog, PerchCatalog)?
    func lists(_ atlas: PerchAtlas, _ deck: PerchCatalog, _ filter: PerchAtlas.Filter) -> (PerchCatalog, PerchCatalog) {
        let now = Date()
        let next = [filter.region, filter.habitat, String(filter.month(at: now))]
        if key == next, let cached { return cached }
        let photos = atlas.selection(deck, filter: filter, byEar: false, now: now)
        let audio = PerchCatalog(birds: photos.birds.filter { atlas.recordings[$0.id] != nil }, groups: deck.groups)
        key = next
        cached = (photos, audio)
        return (photos, audio)
    }

    struct LayerKey: Hashable {
        let layer, month: Int
        let habitat: String
        let ear: Bool
        let mastered: Set<String>
        let studied: Set<String>
    }
    var layers: [LayerKey: [String: GlobeStat]] = [:]
}

private struct PerchGlobe: View {
    @AppStorage("perch.touchFeedback") private var feedback = true
    let memo: AtlasMemo
    @Environment(\.scenePhase) private var phase
    @State private var inView = true
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    let byEar: Bool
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
        let mastered = layer == 2 ? Set(progress.scores.keys.filter { progress.mastery($0) == .mastered }) : Set<String>()
        let studied = layer == 2 ? Set(progress.scores.keys.filter { (progress.scores[$0]?.total ?? 0) > 0 }) : Set<String>()
        let key = AtlasMemo.LayerKey(layer: layer, month: month, habitat: filter.habitat, ear: layer == 2 && byEar, mastered: mastered, studied: studied)
        if let hit = memo.layers[key] { return hit }
        var values = [String: GlobeStat]()
        var peak: CGFloat = 1
        var familiar: [(String, Int)] = []
        for place in atlas.regions {
            let ids = (place.periods[String(month)] ?? []).filter {
                filter.habitat.isEmpty || atlas.habitats[$0]?.contains(filter.habitat) == true
            }
            let amount: CGFloat
            let detail: String
            switch layer {
            case 1:
                let previous = Set(place.periods[String(month == 3 ? 12 : month - 3)] ?? [])
                let added = ids.filter { !previous.contains($0) }.count
                amount = CGFloat(added)
                detail = "\(added) seasonal additions"
            case 2:
                let pool = byEar ? ids.filter { atlas.recordings[$0] != nil } : ids
                let learned = pool.filter { mastered.contains($0) }.count
                amount = CGFloat(learned) / CGFloat(max(1, pool.count))
                let seen = pool.filter { studied.contains($0) }.count
                if seen > 0 { familiar.append((place.id, seen)) }
                detail = "\(seen) studied · \(learned) of \(pool.count) mastered"
            default:
                amount = CGFloat(ids.count)
                detail = "\(ids.count) species · \(ids.filter { atlas.recordings[$0] != nil }.count) with audio"
            }
            peak = max(peak, amount)
            values[place.id] = GlobeStat(label: place.name + " · " + detail, level: amount)
        }
        let result = values.mapValues { GlobeStat(label: $0.label, level: $0.level / peak) }
        var marked = result
        for (id, _) in familiar.sorted(by: { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }).prefix(3) {
            marked[id]?.highlight = true
        }
        if memo.layers.count >= 6 { memo.layers.removeAll(keepingCapacity: true) }
        memo.layers[key] = marked
        return marked
    }

    private var location: String {
        atlas.regions.first { $0.id == region }?.name ?? (region.isEmpty ? "World" : region)
    }

    private func choose(_ id: String) {
        if region != id { region = id }
        fly(id)
    }

    var body: some View {
        let values = stats
        let target = atlas.regions.first { $0.id == (revision == 0 ? region : focus) }
        let rotating = spinning && region.isEmpty
        let season = [3:"Mar–May", 6:"Jun–Aug", 9:"Sep–Nov", 12:"Dec–Feb"][filter.month(at: Date())] ?? ""
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Menu {
                    Button("World") { choose("") }
                    ForEach((atlas.continentalLists ?? [:]).keys.sorted(), id: \.self) { name in
                        Button(name) { choose(name) }
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "globe.americas.fill").foregroundColor(PerchPalette.cream)
                        Text(location).perchHeading(mapHeight < 360 ? 21 : 25).lineLimit(1).minimumScaleFactor(0.65)
                        Image(systemName: "chevron.down").font(.caption.bold())
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.menuIndicator(.hidden)
                .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.02, pressedScale: 0.965, lift: 1))
                .help("Choose a continent").accessibilityHint("Choose a continent")
                Spacer(minLength: 0)
                Button { choose("") } label: {
                    Image(systemName: "viewfinder").frame(width: 44, height: 44).background(.white.opacity(0.08), in: Circle())
                }.help("Reset to world").accessibilityLabel("Reset to world")
                if !reduce {
                    Button {
                        if rotating { spinning = false }
                        else { choose(""); spinning = true }
                    } label: {
                        Image(systemName: rotating ? "pause.fill" : "rotate.3d")
                            .frame(width: 44, height: 44).background(.white.opacity(0.08), in: Circle())
                    }.help(rotating ? "Pause rotation" : "Rotate world")
                    .accessibilityLabel(rotating ? "Pause rotation" : "Rotate world")
                }
            }.buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.07, pressedScale: 0.93, lift: 1))
            BirdBrainSegments(titles: ["Discover", "Seasonal", "Mastery"], selection: $layer)
            GlobeSurface(values: values, selected: region, layer: layer, target: target,
                         focus: revision == 0 ? region : focus, revision: revision, reduce: reduce, spin: rotating, visible: phase == .active && inView, lowPower: lowPower,
                         hover: $hover, spinning: $spinning, select: choose)
                .frame(maxWidth: .infinity).frame(height: mapHeight)
                .onGeometryChange(for: Bool.self) { proxy in
                    let bounds = proxy.frame(in: .scrollView)
                    return bounds.maxY > 0 && bounds.minY < (proxy.bounds(of: .scrollView)?.height ?? .infinity)
                } action: { inView = $0 }
                .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
                    lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
                }
                .background(RadialGradient(stops: [
                    .init(color: .cyan.opacity(0.07), location: 0),
                    .init(color: .cyan.opacity(0.23), location: 0.69),
                    .init(color: .teal.opacity(0.08), location: 0.78),
                    .init(color: .clear, location: 1)
                ], center: .center, startRadius: 0, endRadius: mapHeight * 0.67))
                .help("Drag to rotate. Double-click land to zoom or water to return to the world.")
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .accessibilityLabel("Interactive atlas. Drag to turn, pinch to zoom or select a region below.")
            GlobeReadout(values: values, region: region, hover: $hover)
            HStack(spacing: 10) {
                LinearGradient(colors: [CGFloat(0), 0.5, 1].map { Color(uiColor: PerchPalette.terrain($0, layer: layer)) },
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: 68, height: 7).clipShape(Capsule())
                Text(["More species", "More additions since last season", byEar ? "Higher mastery by ear" : "Higher mastery by sight"][layer])
                Spacer(minLength: 0)
                Text(season).fixedSize()
            }.font(.caption).foregroundStyle(PerchPalette.ivory.opacity(0.82))
            if layer == 2, values.values.contains(where: { $0.highlight }) {
                Label("Gold outlines show regions with the most birds you’ve studied.", systemImage: "sparkle")
                    .font(.caption).foregroundStyle(PerchPalette.cream)
            }
        }
        .padding(mapHeight < 360 ? 12 : 18).perchGlass()
        .sensoryFeedback(.selection, trigger: layer) { _, _ in feedback }

        .onChange(of: region) { _, id in
            if revision == 0 || focus != id { fly(id) }
        }
    }
}

// Isolate pointer updates from the seasonal counts across all regions.
private struct GlobeReadout: View {
    let values: [String: GlobeStat]
    let region: String
    @Binding var hover: String?
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
            Text(values[hover ?? region]?.label ?? "Drag to turn · Pinch to zoom · Tap a region")
                .font(.subheadline.weight(.medium)).monospacedDigit().lineLimit(2).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 32).multilineTextAlignment(.center)
                .contentTransition(.opacity).animation(reduce ? nil : .easeOut(duration: 0.16), value: hover)
    }
}

private struct GlobeStat: Equatable {
    let label: String
    let level: CGFloat
    var highlight = false
}

// Workers receive immutable path snapshots only. SceneKit stays on the main actor.
private nonisolated struct AtlasRaster: Sendable {
    // CGPath lacks a Sendable declaration. Never share a mutable path with the worker.
    struct Shape: @unchecked Sendable {
        let path: CGPath
        let color: CGColor
        init?(path: CGPath, color: CGColor) {
            guard let immutable = path.copy() else { return nil }
            self.path = immutable
            self.color = color
        }
    }
    let rect: CGRect
    let pixels, texture: CGSize
    let line: CGFloat
    let shapes: [Shape]
    let highlights: [Shape]
    let selectedBorder: Shape?

    func draw() -> UIImage? {
        guard !Task.isCancelled else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        format.opaque = true
        return UIGraphicsImageRenderer(size: pixels, format: format).image { renderer in
            let ctx = renderer.cgContext
            ctx.scaleBy(x: pixels.width / rect.width, y: pixels.height / rect.height)
            ctx.translateBy(x: -rect.minX, y: -rect.minY)
            let polar = UIColor(red: 0.10, green: 0.24, blue: 0.39, alpha: 1).cgColor
            let tropical = UIColor(red: 0.09, green: 0.46, blue: 0.57, alpha: 1).cgColor
            if let water = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: [polar, tropical, polar] as CFArray, locations: nil) {
                ctx.drawLinearGradient(water, start: .zero, end: CGPoint(x: 0, y: texture.height),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            ctx.setLineJoin(.round)
            ctx.setLineWidth(4)
            ctx.setStrokeColor(red: 0.45, green: 0.92, blue: 0.86, alpha: 0.24)
            for shape in shapes {
                guard !Task.isCancelled else { return }
                ctx.addPath(shape.path)
                ctx.strokePath()
            }
            ctx.setLineWidth(line)
            ctx.setStrokeColor(red: 0.03, green: 0.21, blue: 0.19, alpha: 0.56)
            for shape in shapes {
                guard !Task.isCancelled else { return }
                ctx.setFillColor(shape.color)
                ctx.addPath(shape.path)
                ctx.drawPath(using: .fillStroke)
            }
            ctx.setLineWidth(line * 2)
            for mark in highlights {
                ctx.setStrokeColor(mark.color)
                ctx.addPath(mark.path)
                ctx.strokePath()
            }
            if let selectedBorder {
                ctx.setStrokeColor(selectedBorder.color)
                ctx.setLineWidth(line * 2.5)
                ctx.addPath(selectedBorder.path)
                ctx.strokePath()
            }
        }
    }
}

@MainActor private enum AtlasTextures {
    static let shared: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 2
        cache.totalCostLimit = 38 * 1024 * 1024
        return cache
    }()
    static func key(_ layer: Int, _ values: [String: GlobeStat]) -> NSString {
        let parts = values.keys.sorted().compactMap { id -> String? in
            guard let value = values[id] else { return nil }
            return id + (value.highlight ? "*" : "=") + String(Double(value.level).bitPattern)
        }
        return (String(layer) + "/" + parts.joined(separator: ",")) as NSString
    }
}

private struct GlobeSurface: UIViewRepresentable {
    let values: [String: GlobeStat]
    let selected: String
    let layer: Int
    let target: PerchAtlas.Region?
    let focus: String
    let revision: Int
    let reduce, spin: Bool
    var visible = true
    var lowPower = false
    @Binding var hover: String?
    @Binding var spinning: Bool
    let select: (String) -> Void

    func makeUIView(context: Context) -> EarthView { EarthView(frame: .zero, options: nil) }
    func updateUIView(_ view: EarthView, context: Context) { view.update(self) }

    static func dismantleUIView(_ view: EarthView, coordinator: ()) { view.stopRendering() }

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
                frame = .init(longitude: -60 * .pi / 180, latitude: -19 * .pi / 180, distance: 3.1)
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
            let startZ = lens.presentation.position.z
            let from = earth.presentation.simdWorldOrientation.inverse.act(SIMD3<Float>(0,0,1))
            let lat = Float(frame.latitude), lon = Float(frame.longitude)
            let to = SIMD3<Float>(cos(lat)*sin(lon), sin(lat), cos(lat)*cos(lon))
            let far = simd_dot(from, to) < 0.52
            let duration = animated && !config.reduce ? (far ? 0.88 : 0.60) : 0
            lens.removeAnimation(forKey: "atlasTravel")
            SCNTransaction.begin()
            SCNTransaction.animationDuration = duration
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            // Absolute orientations avoid Euler angle ambiguity after the idle spin.
            earth.simdOrientation = simd_quatf(angle: -Float(frame.longitude), axis: [0, 1, 0])
            tilt.simdOrientation = simd_quatf(angle: Float(frame.latitude), axis: [1, 0, 0])
            if far && duration > 0 {
                SCNTransaction.disableActions = true
                lens.position.z = Float(frame.distance)
                let travel = CAKeyframeAnimation(keyPath: "position.z")
                travel.values = [startZ, max(3.48, startZ), Float(frame.distance)]
                travel.keyTimes = [0, 0.42, 1]
                travel.calculationMode = .cubic
                travel.duration = duration
                travel.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                lens.addAnimation(travel, forKey: "atlasTravel")
            } else { lens.position.z = Float(frame.distance) }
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
            points.reserveCapacity((x.count + 1) * (y.count + 1))
            uv.reserveCapacity((x.count + 1) * (y.count + 1))
            indices.reserveCapacity(x.count * y.count * 6)
            let longitudes = (x.lowerBound...x.upperBound).map { i in
                let angle = Float.pi * (2 * Float(i % columns) / Float(columns) - 1)
                return (sin(angle), cos(angle))
            }
            for j in y.lowerBound...y.upperBound {
                let lat = Float.pi * (0.5 - Float(j) / Float(rows))
                let radius: Float = j == 0 || j == rows ? 0 : cos(lat)
                for i in x.lowerBound...x.upperBound {
                    // Identical vertices on both sides of the longitude seam.
                    let lon = longitudes[i - x.lowerBound]
                    points.append(SCNVector3(radius * lon.0, sin(lat), radius * lon.1))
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
            surface.diffuse.contents = UIColor(red: 0.09, green: 0.38, blue: 0.49, alpha: 1)
            earth.geometry = mesh
            earth.categoryBitMask = 1
            detail.categoryBitMask = 2
            detail.renderingOrder = 2
            earth.addChildNode(detail)
            outline.categoryBitMask = 2
            outline.renderingOrder = 3
            outline.scale = SCNVector3(1.0002, 1.0002, 1.0002)
            earth.addChildNode(outline)
            selection.categoryBitMask = 2
            selection.renderingOrder = 3
            selection.scale = outline.scale
            earth.addChildNode(selection)
            let sky = SCNNode()
            sky.light = SCNLight()
            sky.light?.type = .ambient
            sky.light?.intensity = 520
            sky.light?.color = UIColor(red: 0.86, green: 0.94, blue: 1, alpha: 1)
            world.rootNode.addChildNode(sky)
            let sun = SCNNode()
            sun.light = SCNLight()
            sun.light?.type = .directional
            sun.light?.intensity = 630
            sun.light?.color = UIColor(red: 1, green: 0.97, blue: 0.90, alpha: 1)
            sun.eulerAngles = SCNVector3(-0.38, -0.36, 0)
            world.rootNode.addChildNode(sun)
            addSubview(tooltip)
            antialiasingMode = .multisampling2X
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
            // A new focus only needs a small boundary mesh, never a new world bitmap.
            if old?.selected != config.selected {
                discardDetail()
                selection.geometry = lands.first { $0.id == config.selected }.map { border($0) }
                selection.geometry?.firstMaterial?.diffuse.contents = UIColor(PerchPalette.ivory)
                lastHover = nil
                tooltip.isHidden = true
                hoverWash?.removeFromParentNode()
                hoverWash = nil
                outline.geometry = nil
            }
            let repaint = needsWorld || old?.values != config.values || old?.layer != config.layer
            let reframe = needsFocus || old?.revision != config.revision || old?.target?.id != config.target?.id
            scene?.isPaused = !config.visible
            guard config.visible else {
                // Remember changes made from the filters while the map is scrolled away.
                needsWorld = repaint || worldJob != nil
                needsFocus = reframe
                worldJob?.cancel()
                worldJob = nil
                freeze()
                discardDetail()
                tooltip.isHidden = true
                return
            }
            needsFocus = false
            needsWorld = false
            if repaint { paint(config) }
            let rotate = config.spin && !config.reduce && config.hover == nil
            let rate = config.lowPower ? 24 : (rotate ? 30 : 60)
            if preferredFramesPerSecond != rate { preferredFramesPerSecond = rate }
            if !rotate && (!manual || reframe) { freeze() }
            if reframe {
                manual = false
                frameSelection(config, animated: old?.visible == true)
            } else if repaint || old?.visible == false || old?.spin != config.spin || old?.selected != config.selected {
                refreshDetail()
            }
            if rotate && !earth.hasActions {
                discardDetail()
                earth.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 180)))
            }
        }

        private let detail = SCNNode()
        private var patches: [PerchMapPatch] = []
        private var patchSize = CGSize.zero
        private var detailJobs: [Task<Void, Never>] = []
        private var needsWorld = true
        private var needsFocus = true
        private var worldJob: Task<Void, Never>?

        private func discardDetail() {
            detailJobs.forEach { $0.cancel() }
            detailJobs.removeAll()
            detail.childNodes.forEach { $0.removeFromParentNode() }
            patches = []
        }

        func stopRendering() {
            worldJob?.cancel()
            discardDetail()
            NSObject.cancelPreviousPerformRequests(withTarget: self)
            earth.removeAllActions()
        }

        // Only these cells sample the detailed map. Off-patch cells keep the
        // base texture, including when the camera is travelling or spinning.
        private func scheduleDetail() {
            NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(refreshDetail), object: nil)
            perform(#selector(refreshDetail), with: nil, afterDelay: 0.10)
        }

        @objc private func refreshDetail() {
            NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(refreshDetail), object: nil)
            guard let config = settings, config.visible, bounds.height > 0, bounds.width > 0,
                  lens.position.z < 2.55, !earth.hasActions else { discardDetail(); return }
            let center = earth.simdWorldOrientation.inverse.act(SIMD3<Float>(0, 0, 1))
            let half = Double(lens.position.z - 1) * PerchGlobeFrame.slope
            let regions = PerchMapPatch.visible(
                longitude: atan2(Double(center.x), Double(center.z)),
                latitude: asin(Double(max(-1, min(1, center.y)))),
                halfHeight: half * 1.4, aspect: Double(bounds.width / bounds.height))
            if patchSize == bounds.size && patches.elementsEqual(regions, by: { $0.x == $1.x && $0.y == $1.y }) { return }
            discardDetail()
            patches = regions
            patchSize = bounds.size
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
            let raster = rasterPlan(config, rect: rect, pixels: pixels, detailed: true)
            material.diffuse.mipFilter = .linear
            material.diffuse.maxAnisotropy = 8
            material.readsFromDepthBuffer = false
            material.writesToDepthBuffer = false
            let node = SCNNode(geometry: globeMesh(x: region.x, y: region.y))
            node.geometry?.materials = [material]
            node.categoryBitMask = 2
            node.renderingOrder = 2
            detailJobs.append(render(raster) { [weak self] image in
                material.diffuse.contents = image
                if self?.settings?.reduce == false {
                    node.opacity = 0
                    node.runAction(.fadeIn(duration: 0.16))
                }
                self?.detail.addChildNode(node)
            })
        }

        private func paint(_ config: GlobeSurface) {
            worldJob?.cancel()
            worldJob = nil
            discardDetail()
            let key = AtlasTextures.key(config.layer, config.values)
            if let hit = AtlasTextures.shared.object(forKey: key) {
                applyWorld(hit)
                return
            }
            let raster = rasterPlan(config, rect: CGRect(origin: .zero, size: texture), pixels: texture)
            worldJob = render(raster) { [weak self] image in
                guard let self else { return }
                worldJob = nil
                AtlasTextures.shared.setObject(image, forKey: key, cost: Int(texture.width * texture.height) * 4)
                applyWorld(image)
            }
        }

        private weak var fadingMap: SCNNode?
        private func applyWorld(_ image: UIImage) {
            fadingMap?.removeFromParentNode()
            if let config = settings, config.visible, !config.reduce, !config.lowPower,
               let old = earth.geometry?.firstMaterial, old.diffuse.contents is UIImage,
               let mesh = earth.geometry?.copy() as? SCNGeometry,
               let material = old.copy() as? SCNMaterial {
                material.writesToDepthBuffer = false
                material.transparencyMode = .aOne
                mesh.materials = [material]
                let veil = SCNNode(geometry: mesh)
                veil.categoryBitMask = 2
                veil.renderingOrder = 1
                veil.scale = SCNVector3(1.00005,1.00005,1.00005)
                earth.addChildNode(veil)
                fadingMap = veil
                veil.runAction(.sequence([.fadeOut(duration: 0.34), .removeFromParentNode()]))
            }
            earth.geometry?.firstMaterial?.diffuse.contents = image
        }

        private func render(_ raster: AtlasRaster, apply: @escaping @MainActor (UIImage) -> Void) -> Task<Void, Never> {
            let worker = Task.detached(priority: .userInitiated) { raster.draw() }
            return Task {
                await withTaskCancellationHandler {
                    if let image = await worker.value, !Task.isCancelled { apply(image) }
                } onCancel: { worker.cancel() }
            }
        }

        private func rasterPlan(_ config: GlobeSurface, rect: CGRect, pixels: CGSize, detailed: Bool = false) -> AtlasRaster {
            let visible = rect.insetBy(dx: -10, dy: -10)
            let sx = pixels.width / rect.width, sy = pixels.height / rect.height
            let line = pixels == texture ? 1 : max(1, contentScaleFactor * 0.85) / sqrt(sx * sy)
            let shapes = paths.compactMap { id, path -> AtlasRaster.Shape? in
                guard path.bounds.intersects(visible) else { return nil }
                let color = config.values[id].map { PerchPalette.terrain($0.level, layer: config.layer) }
                    ?? UIColor(red: 0.39, green: 0.52, blue: 0.48, alpha: 1)
                return AtlasRaster.Shape(path: path.cgPath, color: color.cgColor)
            }
            let highlights = paths.compactMap { id, path -> AtlasRaster.Shape? in
                guard config.values[id]?.highlight == true, path.bounds.intersects(visible) else { return nil }
                return AtlasRaster.Shape(path: path.cgPath, color: UIColor(PerchPalette.cream).cgColor)
            }
            let border = detailed ? paths.first { $0.0 == config.selected }.flatMap {
                AtlasRaster.Shape(path: $0.1.cgPath, color: UIColor(PerchPalette.ivory).cgColor)
            } : nil
            return AtlasRaster(rect: rect, pixels: pixels, texture: texture, line: line, shapes: shapes, highlights: highlights, selectedBorder: border)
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
        private let outline = SCNNode(), selection = SCNNode()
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

        private let tooltip: UILabel = {
            let label = UILabel()
            label.font = .systemFont(ofSize: 13, weight: .semibold)
            label.textColor = UIColor(PerchPalette.ivory)
            label.textAlignment = .center
            label.numberOfLines = 2
            label.backgroundColor = UIColor(PerchPalette.charcoal).withAlphaComponent(0.94)
            label.layer.cornerRadius = 12
            label.clipsToBounds = true
            label.isUserInteractionEnabled = false
            label.isHidden = true
            return label
        }()
        private var hoverWash: SCNNode?
        private func illuminate(_ path: UIBezierPath) {
            guard let geometry = earth.geometry?.copy() as? SCNGeometry else { return }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(size: CGSize(width: 1024, height: 512), format: format).image { renderer in
                renderer.cgContext.scaleBy(x: 1/3, y: 1/3)
                UIColor(PerchPalette.cream).withAlphaComponent(0.24).setFill()
                path.fill()
            }
            let material = SCNMaterial()
            material.lightingModel = .constant
            material.diffuse.contents = image
            material.blendMode = .alpha
            material.writesToDepthBuffer = false
            geometry.materials = [material]
            let node = SCNNode(geometry: geometry)
            node.categoryBitMask = 2
            node.renderingOrder = 3
            node.scale = SCNVector3(1.0001,1.0001,1.0001)
            earth.addChildNode(node)
            hoverWash = node
            if settings?.reduce == false { node.opacity = 0; node.runAction(.fadeIn(duration: 0.12)) }
        }

        @objc private func inspect(_ sender: UIHoverGestureRecognizer) {
            let id = !draggingGlobe && (sender.state == .began || sender.state == .changed) ? identify(sender) : nil
            #if targetEnvironment(macCatalyst)
            if sender.state == .ended || sender.state == .cancelled || sender.state == .failed {
                NSCursor.arrow.set()
            } else if !draggingGlobe {
                if id != nil { NSCursor.pointingHand.set() } else { NSCursor.openHand.set() }
            }
            #endif
            updateHover(id)
            guard let id, let info = settings?.values[id]?.label else { return }
            if tooltip.text != info {
                tooltip.text = info
                let size = tooltip.sizeThatFits(CGSize(width: max(1, min(bounds.width - 40, 218)), height: 54))
                tooltip.bounds.size = CGSize(width: size.width + 22, height: size.height + 16)
            }
            let point = sender.location(in: self)
            let w = tooltip.bounds.width, h = tooltip.bounds.height
            tooltip.frame.origin = CGPoint(x: max(6, min(point.x + 15, bounds.width - w - 6)),
                                           y: point.y > h + 20 ? point.y - h - 12 : point.y + 18)
            tooltip.isHidden = false
        }
        private var draggingGlobe = false
        private func updateHover(_ id: String?) {
            if id != lastHover {
                tooltip.isHidden = true
                hoverWash?.removeFromParentNode()
                hoverWash = nil
                lastHover = id
                settings?.hover = id
                outline.geometry = nil
                if let id = id, let shape = lands.first(where: { $0.id == id }) {
                    outline.geometry = border(shape)
                    if settings?.lowPower != true, let path = paths.first(where: { $0.0 == id })?.1 { illuminate(path) }
                }
            }
        }
        // Keep single clicks immediate and remember the first hit while the camera is moving.
        private var lastTap: (at: CFTimeInterval, point: CGPoint, land: Bool)?
        @objc private func pick(_ sender: UITapGestureRecognizer) {
            let now = CACurrentMediaTime()
            let point = sender.location(in: self)
            updateHover(nil)
            if let previous = lastTap, now - previous.at < 0.36,
               hypot(previous.point.x - point.x, previous.point.y - point.y) < 20 {
                lastTap = nil
                guard previous.land else { settings?.select(""); return }
                manual = true
                settings?.spinning = false
                lens.removeAnimation(forKey: "atlasTravel")
                SCNTransaction.begin()
                SCNTransaction.animationDuration = settings?.reduce == true ? 0 : 0.32
                lens.position.z = max(1.014, 1 + (lens.position.z - 1) * 0.74)
                SCNTransaction.commit()
                refreshDetail()
                return
            }
            let id = identify(sender)
            lastTap = (now, point, id != nil)
            if let id { settings?.select(id) }
        }
        @objc private func turn(_ sender: UIPanGestureRecognizer) {
            draggingGlobe = sender.state == .began || sender.state == .changed
            if sender.state == .began { lastTap = nil; updateHover(nil) }
            #if targetEnvironment(macCatalyst)
            if draggingGlobe { NSCursor.closedHand.set() }
            else if bounds.contains(sender.location(in: self)) { NSCursor.openHand.set() }
            else { NSCursor.arrow.set() }
            #endif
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
            lastTap = nil
            updateHover(nil)
            freeze()
            manual = true
            settings?.spinning = false
            lens.position.z = min(4, max(1.014, 1 + (lens.position.z - 1) / Float(sender.scale)))
            sender.scale = 1
            scheduleDetail()
        }
    }
}

nonisolated struct BirdBrainSnapshot: Codable {
    var sight: PerchProgress
    var audio: PerchProgress
}

nonisolated struct BirdBrainChange: Codable {
    let id: UUID
    let current: BirdBrainSnapshot
    let base: BirdBrainSnapshot
    let importCatalyst: Bool
}

@MainActor
private final class BirdBrainStore: ObservableObject {
    // Share a writer across rapid closes/reopens, without keeping signed-out profiles alive.
    private static let stores = NSMapTable<NSString, BirdBrainStore>.strongToWeakObjects()
    static func shared(_ key: String) -> BirdBrainStore {
        if let existing = stores.object(forKey: key as NSString) { return existing }
        let store = BirdBrainStore(key)
        stores.setObject(store, forKey: key as NSString)
        return store
    }

    @Published var value: BirdBrainSnapshot
    @Published var offline = false
    @Published private(set) var waitingForFacts = false
    private let key: String
    @Published private(set) var writing = false
    private var generation = 0
    private let defaults = UserDefaults.standard

    private static let writes = DispatchQueue(label: "birdbrain.progress", qos: .userInitiated)
    func flush() { Self.writes.sync {} }

    private init(_ key: String) {
        Self.writes.sync {}
        self.key = key
        func read(_ suffix: String) -> PerchProgress {
            UserDefaults.standard.data(forKey: key + suffix).flatMap {
                try? JSONDecoder().decode(PerchProgress.self, from: $0)
            } ?? PerchProgress()
        }
        value = BirdBrainSnapshot(sight: read(""), audio: read(".audio"))
        if defaults.data(forKey: key + ".beforeSync") == nil {
            defaults.set(try? JSONEncoder().encode(value), forKey: key + ".beforeSync")
        }
    }

    func save() {
        generation += 1
        let snapshot = value
        Self.writes.async { [key] in
            let encoder = JSONEncoder()
            guard let sight = try? encoder.encode(snapshot.sight),
                  let ear = try? encoder.encode(snapshot.audio) else { return }
            UserDefaults.standard.set(sight, forKey: key)
            UserDefaults.standard.set(ear, forKey: key + ".audio")
        }
    }

    func sync(_ client: CWorldAPIClient?) {
        guard !writing else { return }
        guard let client else { offline = true; return }
        writing = true
        Task {
            defer { writing = false }
            do {
                while true {
                    let start = generation
                    let pending = key + ".pending"
                    let baseline = key + ".baseline"
                    let retry = defaults.data(forKey: pending)
                    let change: BirdBrainChange
                    if let retry {
                        change = try JSONDecoder().decode(BirdBrainChange.self, from: retry)
                    } else {
                        let previous = defaults.data(forKey: baseline)
                        let data = previous ?? defaults.data(forKey: key + ".beforeSync")
                        let base = try data.map { try JSONDecoder().decode(BirdBrainSnapshot.self, from: $0) }
                        #if targetEnvironment(macCatalyst)
                        let migrate = previous == nil
                        #else
                        let migrate = false
                        #endif
                        change = BirdBrainChange(id: UUID(), current: value, base: base ?? value, importCatalyst: migrate)
                        let bytes = try await Task.detached(priority: .utility) { try JSONEncoder().encode(change) }.value
                        defaults.set(bytes, forKey: pending)
                    }
                    let result = try await client.syncBirdBrain(change)
                    // Keep the server receipt as the baseline. A missing unlock stays local and
                    // is retried on the next normal sync without resending answer counts.
                    let merged = try await Task.detached(priority: .utility) {
                        var local = result
                        var sent = change.current
                        for path in [\BirdBrainSnapshot.sight, \BirdBrainSnapshot.audio] {
                            let delta = change.current[keyPath: path].unacknowledgedFacts(
                                base: change.base[keyPath: path], response: result[keyPath: path])
                            guard !delta.isEmpty else { continue }
                            var facts = result[keyPath: path].badgeFacts ?? [:]
                            for (name, score) in delta {
                                facts[name] = score
                                sent[keyPath: path].badgeFacts?[name] = result[keyPath: path].badgeFacts?[name]
                            }
                            local[keyPath: path].badgeFacts = facts
                        }
                        return (local, try JSONEncoder().encode(sent), try JSONEncoder().encode(result),
                                local.sight.badgeFacts != result.sight.badgeFacts || local.audio.badgeFacts != result.audio.badgeFacts)
                    }.value
                    let again = retry != nil || start != generation
                    if !again { value = merged.0; waitingForFacts = merged.3; save() }
                    defaults.set(again ? merged.1 : merged.2, forKey: baseline)
                    defaults.removeObject(forKey: pending)
                    offline = false
                    if !again { break }
                }
            } catch { offline = true }
        }
    }
}

private struct RecapFlock: View {
    let results: [PerchLesson.Result]
    @State private var selected: Int?
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(results.indices, id: \.self) { i in
                        let result = results[i]
                        let photo = result.testedPhoto ?? result.bird.photos.first
                        Button {
                            withAnimation(reduce ? nil : .easeInOut(duration: 0.2)) { selected = selected == i ? nil : i }
                        } label: {
                            ZStack(alignment: .bottomTrailing) {
                                Color.clear.frame(width: 60, height: 60)
                                    .overlay {
                                        if let photo { PerchImage(file: "photos/" + photo.file, fill: true) }
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 16))
                                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(PerchPalette.gold.opacity(i == selected ? 1 : 0.18), lineWidth: 2))
                                Image(systemName: !result.hit ? "xmark" : result.unsure ? "questionmark" : "checkmark")
                                    .font(.system(size: 10, weight: .heavy)).foregroundStyle(PerchPalette.charcoal)
                                    .frame(width: 20, height: 20)
                                    .background(!result.hit ? PerchPalette.retry : result.unsure ? PerchPalette.cream : PerchPalette.correct, in: Circle())
                                    .overlay(Circle().stroke(PerchPalette.charcoal, lineWidth: 2)).offset(x: 3, y: 3)
                            }.padding(.vertical, 4)
                        }.buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.04))
                            .accessibilityLabel(result.bird.name + (!result.hit ? ", incorrect" : result.unsure ? ", unsure" : ", correct"))
                            .help(result.bird.name)
                            .modifier(MacRecentEntrance(delay: Double(min(i, 6)) * 0.05))
                    }
                }.padding(.trailing, 5)
            }
            if let selected {
                let row = results[selected]
                Text(row.bird.name + " · " + row.bird.cueHeading).font(.subheadline).foregroundStyle(PerchPalette.cream)
            }
        }
    }
}

private struct TrailLandscape: View {
    let habitat: BirdingTrail.Habitat
    @State private var art: UIImage?
    var body: some View {
        Color.clear.overlay {
            if let art { Image(uiImage: art).resizable().scaledToFill() }
        }.clipped().accessibilityHidden(true)
        .task(id: habitat.id) {
            art = Bundle.main.url(forResource: habitat.id, withExtension: "webp", subdirectory: "perch/trail")
                .flatMap { UIImage(contentsOfFile: $0.path) }
        }
    }
}

private struct TrailFlight: View {
    let step: BirdingTrail.Step
    let destination: BirdingTrail.Destination
    let landed: () -> Void
    let proceed: () -> Void
    let exit: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var flying = false
    @State private var arrived = false

    private var next: BirdingTrail.Step? {
        let steps = BirdingTrail.course.steps
        return steps.indices.contains(step.index + 1) ? steps[step.index + 1] : nil
    }
    private var title: String {
        if destination == .finish { return "Trail complete" }
        return destination == .unit ? "New unit unlocked" : "Lesson unlocked"
    }
    private var target: String {
        guard let next else { return "North America" }
        return destination == .unit ? next.habitat.name : next.title
    }

    var body: some View {
        GeometryReader { bounds in
            let short = bounds.size.height < 620
            ScrollView(showsIndicators: false) {
                VStack(spacing: short ? 12 : 22) {
                    Spacer(minLength: 28)
                    Text(title.uppercased()).font(.subheadline.bold()).tracking(2.8)
                        .foregroundStyle(PerchPalette.cream)
                    ZStack {
                        TrailLandscape(habitat: step.habitat)
                        if destination == .unit, let next {
                            TrailLandscape(habitat: next.habitat)
                                .opacity(flying ? 1 : 0)
                                .animation(reduced ? nil : .easeInOut(duration: 0.85).delay(0.35), value: flying)
                        }
                        LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.46)], startPoint: .top, endPoint: .bottom)
                        TrailArc(complete: next == nil, unit: destination == .unit, arrived: arrived)
                    }
                    .frame(height: min(short ? 136 : 240, bounds.size.width * 0.52))
                    .clipShape(RoundedRectangle(cornerRadius: 32))
                    .overlay(RoundedRectangle(cornerRadius: 32).strokeBorder(PerchPalette.cream.opacity(0.24)))
                    .shadow(color: PerchPalette.gold.opacity(arrived ? 0.18 : 0), radius: 26)
                    VStack(spacing: 10) {
                        Text(target).font(.system(size: short ? 29 : 38, weight: .heavy, design: .rounded))
                            .minimumScaleFactor(0.7).lineLimit(2)
                        if let next {
                            Text((destination == .unit ? next.title : next.habitat.name) + " · \(next.count) birds")
                                .foregroundStyle(PerchPalette.cream)
                        }
                        Text("\(step.index+1) of \(BirdingTrail.course.steps.count) lessons passed")
                            .font(.subheadline.bold()).foregroundStyle(PerchPalette.ivory.opacity(0.76))
                    }
                    .multilineTextAlignment(.center)
                    .opacity(arrived ? 1 : 0)
                    .offset(y: arrived ? 0 : 12)
                    Spacer(minLength: 0)
                    Button(next == nil ? "See completed trail →" : "Start next lesson →", action: proceed)
                        .buttonStyle(BrainContinueStyle(continuing: false))
                        .keyboardShortcut(.defaultAction)
                        .frame(maxWidth: 376)
                    if next != nil {
                        Button("View trail", action: exit).buttonStyle(MacInteractiveButtonStyle())
                            .foregroundStyle(PerchPalette.cream).frame(minHeight: 36)
                    }
                }
                .padding(.horizontal, 18).padding(.bottom, short ? 10 : 22)
                .frame(maxWidth: 680).frame(maxWidth: .infinity, minHeight: bounds.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .overlay(alignment: .topTrailing) {
                Button(action: exit) { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .buttonStyle(MacInteractiveButtonStyle()).accessibilityLabel("Return to trail")
                    .keyboardShortcut(.cancelAction).padding(6)
            }
        }
        .foregroundStyle(PerchPalette.ivory)
        .background(RadialGradient(colors: [PerchPalette.clay.opacity(0.24), .clear], center: .top,
                                   startRadius: 0, endRadius: 740).background(PerchPalette.charcoal).ignoresSafeArea())
        .task(id: reduced) {
            flying = true
            if !reduced {
                do { try await Task.sleep(for: .milliseconds(1110)) } catch { return }
            }
            guard !arrived else { return }
            withAnimation(reduced ? nil : .spring(response: 0.48, dampingFraction: 0.72)) { arrived = true }
            landed()
        }
    }
}

private struct TrailArc: View {
    let complete: Bool
    let unit: Bool
    let arrived: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var began = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0/60, paused: reduced || arrived)) { clock in
            GeometryReader { geo in
                let width = geo.size.width, height = geo.size.height
                let from = CGPoint(x: width * 0.14, y: height * 0.69)
                let to = CGPoint(x: width * 0.86, y: height * 0.69)
                let control = CGPoint(x: width * 0.5, y: -height * 0.24)
                let path = Path { p in
                    p.move(to: from)
                    p.addQuadCurve(to: to, control: control)
                }
                let time = CGFloat(min(1, max(0, (clock.date.timeIntervalSince(began) - 0.1) / 1.0)))
                let t: CGFloat = reduced || arrived ? 1 : time * time * (3 - 2 * time)
                let x = from.x + (to.x - from.x) * t
                let y = from.y + 2 * (control.y - from.y) * t * (1 - t)
                ZStack {
                    path.stroke(.white.opacity(0.7), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 9]))
                    path.trimmedPath(from: 0, to: t).stroke(PerchPalette.cream, lineWidth: 4)
                    Image(systemName: "checkmark").font(.headline.bold()).foregroundStyle(PerchPalette.charcoal)
                        .frame(width: 38, height: 38).background(PerchPalette.cream, in: Circle()).position(from)
                    Circle().stroke(PerchPalette.cream, lineWidth: 2).frame(width: 58, height: 58)
                        .scaleEffect(arrived ? 1.8 : 0.7).opacity(arrived ? 0 : 0.6).position(to)
                    Image(systemName: arrived ? (complete ? "star.fill" : unit ? "mountain.2.fill" : "lock.open.fill") : "lock.fill")
                        .font(.title2.bold()).foregroundStyle(arrived ? PerchPalette.charcoal : PerchPalette.cream)
                        .frame(width: 52, height: 52)
                        .background(arrived ? PerchPalette.cream : PerchPalette.charcoal, in: Circle())
                        .overlay(Circle().stroke(PerchPalette.cream, lineWidth: 2))
                        .scaleEffect(arrived ? 1.12 : 0.9).position(to)
                    if !arrived && !reduced {
                        Image(systemName: "bird.fill").font(.title.bold()).foregroundStyle(PerchPalette.ivory)
                            .shadow(color: .black.opacity(0.6), radius: 4)
                            .rotationEffect(.degrees(Double(t) * 44 - 22)).position(x: x, y: y-22)
                    }
                }
            }
        }.accessibilityHidden(true)
    }
}

private struct LessonAccuracy: View {
    let correct: Int
    let total: Int
    let visible: Bool
    let settled: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var start: Date?
    private var ratio: Double { Double(correct) / Double(max(1, total)) }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: start == nil)) { clock in
            let t = start.map { min(1, max(0, clock.date.timeIntervalSince($0) / 0.88)) } ?? 1
            let fraction = ratio * (1 - pow(1 - t, 3))
            ZStack {
                Circle().stroke(PerchPalette.gold.opacity(0.14), lineWidth: 7)
                Circle().trim(from: 0, to: fraction)
                    .stroke(PerchPalette.gold, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int((fraction * 100).rounded()))%")
                    .font(.system(size: 33, weight: .heavy, design: .rounded)).monospacedDigit()
                    .minimumScaleFactor(0.5).lineLimit(1).padding(10)
            }.padding(4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Accuracy \(Int((ratio * 100).rounded())) percent")
        .task(id: visible && !reduced) {
            start = nil
            guard visible, !reduced else { return }
            start = Date()
            do { try await Task.sleep(nanoseconds: 880_000_000) } catch { return }
            start = nil
            settled()
        }
    }
}
