import SwiftUI
import UIKit
#if targetEnvironment(macCatalyst)
import AppKit.NSCursor
#endif

struct RootView: View {
    @EnvironmentObject private var appModel: AppModel

    var body: some View {
        ZStack {
            CWorldTheme.background.ignoresSafeArea()
            Group {
                if appModel.isRestoringSession && !appModel.canBrowseCachedCatalog {
                    ProgressView("Restoring CWorld session…")
                        .tint(.white)
                        .foregroundStyle(.white)
                } else if appModel.isAuthenticated && appModel.needsProfileSelection {
                    #if targetEnvironment(macCatalyst)
                    MacProfilePicker()
                    #else
                    ProfilePickerView()
                    #endif
                } else if appModel.isAuthenticated && appModel.activeProfile != nil && appModel.isShowingHomeIntro {
                    CWorldIntroView {
                        appModel.finishHomeIntro()
                    }
                } else if appModel.isAuthenticated {
                    #if targetEnvironment(macCatalyst)
                    MacDesktopView()
                    #else
                    CWorldHomeView()
                    #endif
                } else {
                    ConnectionView()
                }
            }
            .animation(.easeInOut(duration: 1.2), value: appModel.isShowingHomeIntro)
            .ignoresSafeArea()
        }
        .safeAreaInset(edge: .bottom) {
            if appModel.canBrowseCachedCatalog && !appModel.isShowingHomeIntro {
                if appModel.isRestoringSession {
                    HStack(spacing: 8) {
                        ProgressView().tint(.white)
                        Text("Reconnecting… You can browse saved titles.")
                    }
                    .font(.caption)
                    .foregroundStyle(.white)
                    .padding(10)
                    .frame(maxWidth: .infinity)
                    .background(.black.opacity(0.85))
                } else if let error = appModel.errorMessage {
                    HStack {
                        Text(error).font(.caption)
                        Spacer()
                        Button("Retry") { Task { await appModel.retryConnection() } }
                        Button { appModel.dismissError() } label: {
                            Image(systemName: "xmark")
                        }
                        .accessibilityLabel("Dismiss connection message")
                    }
                    .padding(10)
                    .background(.black.opacity(0.85))
                    .foregroundStyle(.white)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            Task { await ImageCache.shared.clearMemory() }
        }
        .preferredColorScheme(.dark)
        .overlay { CWorldPlaybackOverlay() }
        .modifier(DesktopRemoteCoordinator(appModel: appModel))
        .onOpenURL { url in
            guard url.scheme == "cearaworld", url.host == "remote", CWorldPlaybackHost.shared.surface != nil else { return }
            CWorldPlaybackHost.shared.remotePresented = true
        }
        .onChange(of: appModel.activeProfile?.id) { _, _ in CWorldPlaybackHost.shared.stop(); DesktopRemote.shared.stop() }
        .onChange(of: appModel.isAuthenticated) { _, authenticated in
            if !authenticated { CWorldPlaybackHost.shared.stop(); DesktopRemote.shared.stop() }
        }
    }
}

struct ConnectionView: View {
    @EnvironmentObject private var appModel: AppModel
    @State private var username = ""
    @State private var email = ""
    @State private var password = ""
    @State private var isRegistering = false

    #if DEBUG && targetEnvironment(macCatalyst)
    var previewCearaWorldLogin = false
    #endif

    private var worldEdition: Bool {
        #if DEBUG && targetEnvironment(macCatalyst)
        if previewCearaWorldLogin || Bundle.main.bundleIdentifier == "com.cearaworld.catalyst.personal.debug" { return true }
        #endif
        #if targetEnvironment(macCatalyst)
        return Bundle.main.bundleIdentifier == "com.cearaworld.catalyst.personal"
        #else
        return false
        #endif
    }

    var body: some View {
        if worldEdition {
            NavigationView {
                WorldLoginLayout(isRegistering: isRegistering) { accountControls }
            }
            .navigationViewStyle(.stack)
        } else {
            standardLogin
        }
    }

    private var apiField: some View {
        TextField("API URL", text: $appModel.apiBaseURL)
            .textInputAutocapitalization(.never)
            .keyboardType(.URL)
            .autocorrectionDisabled()
            .textContentType(.URL)
            .modifier(LoginFieldStyle(world: worldEdition))
    }

    private var canSubmit: Bool {
        !appModel.isLoading && !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !password.isEmpty && (!isRegistering || password.count >= 12)
    }

    private func submitCredentials() {
        guard canSubmit else { return }
        Task {
            if isRegistering {
                await appModel.requestAccount(username: username, email: email, password: password)
            } else {
                await appModel.login(username: username, password: password)
            }
        }
    }

    @ViewBuilder private var accountControls: some View {
        VStack(spacing: worldEdition ? 16 : 12) {
            if !worldEdition { apiField }

            TextField("Username", text: $username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.username)
                .modifier(LoginFieldStyle(world: worldEdition))
                .modifier(WorldLoginMotion(enabled: worldEdition, delay: 0.08))

            if isRegistering {
                TextField("Email (optional)", text: $email)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .modifier(LoginFieldStyle(world: worldEdition))
                    .modifier(WorldLoginMotion(enabled: worldEdition, delay: 0.11))
            }

            SecureField("Password", text: $password)
                .textContentType(.password)
                .onSubmit { if worldEdition && !isRegistering { submitCredentials() } }
                .modifier(LoginFieldStyle(world: worldEdition))
                .modifier(WorldLoginMotion(enabled: worldEdition, delay: 0.14))

            if isRegistering {
                Text("Password must be at least 12 characters.")
                    .font(.caption)
                    .foregroundStyle(password.count >= 12 ? CWorldTheme.secondaryText : .orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }

        Button(action: submitCredentials) {
            HStack(spacing: 8) {
                if appModel.isLoading {
                    ProgressView()
                        .tint(worldEdition ? WorldLoginPalette.ocean : .white)
                        .controlSize(.small)
                }
                Text(appModel.isLoading ? (isRegistering ? "Submitting…" : "Logging in…") : (isRegistering ? "Request Account" : (worldEdition ? "Sign in" : "Log In")))
            }
            .cworldRoundedFont(16, weight: .bold)
            .foregroundStyle(worldEdition ? WorldLoginPalette.ocean : Color.white)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background {
                if worldEdition {
                    Capsule().fill(LinearGradient(colors: [WorldLoginPalette.sky, WorldLoginPalette.mint],
                                                  startPoint: .leading, endPoint: .trailing))
                } else {
                    Capsule().fill(.black)
                }
            }
        }
        .modifier(WorldSubmitStyle(enabled: worldEdition))
        .disabled(!canSubmit)
        .modifier(WorldLoginMotion(enabled: worldEdition, delay: 0.18, highlights: true))

        if !isRegistering, let base = URL(string: appModel.apiBaseURL),
           let scheme = base.scheme?.lowercased(), ["https", "http"].contains(scheme) {
            Link("Forgot password?", destination: base.appendingPathComponent("api/auth/forgot-password/"))
                .font(.callout)
                .foregroundStyle(worldEdition ? Color.white : CWorldTheme.secondaryText)
                .buttonStyle(.plain)
        }

        Button {
            isRegistering.toggle()
            appModel.dismissError()
        } label: {
            Text(isRegistering ? "Already approved? Sign in" : "Request an account")
                .foregroundStyle(worldEdition ? Color.white : CWorldTheme.secondaryText)
        }
        .buttonStyle(.plain)
        .modifier(WorldLoginMotion(enabled: worldEdition, delay: 0.21, highlights: true))

        if let message = appModel.accountRequestMessage {
            Label(message, systemImage: "checkmark.circle")
                .foregroundStyle(.green)
                .font(.caption)
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .cworldGlass(cornerRadius: 14, fill: Color.green.opacity(0.12))
        }

        NavigationLink {
            DeviceLoginView()
        } label: {
            Text("Use device code instead")
                .foregroundStyle(worldEdition ? Color.white : CWorldTheme.secondaryText)
        }

        .modifier(WorldLoginMotion(enabled: worldEdition, delay: 0.24, highlights: true))

        if let errorMessage = appModel.errorMessage {
            HStack(alignment: .top, spacing: 10) {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                Spacer()
                Button {
                    appModel.dismissError()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Dismiss error")
                .modifier(WorldLoginMotion(enabled: worldEdition, delay: 0, highlights: true))
            }
            .font(.caption)
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .cworldGlass(cornerRadius: 14, fill: Color.red.opacity(0.12))
        }
    }

    private var standardLogin: some View {
        NavigationStack {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.10, green: 0.18, blue: 0.20), .black],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 22) {
                        CWorldLogo(size: 32)

                        Text(isRegistering ? "Request Access" : "Log In")
                            .cworldRoundedFont(32, weight: .bold)
                            .foregroundStyle(.white)

                        accountControls

                    }
                    .padding(24)
                    .frame(maxWidth: 430)
                    .cworldGlass(cornerRadius: 28, fill: Color.white.opacity(0.16))
                    .padding(24)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}

private enum WorldLoginPalette {
    static let ocean = Color(red: 0.034, green: 0.145, blue: 0.215)
    static let sky = Color(red: 0.31, green: 0.76, blue: 0.91)
    static let mint = Color(red: 0.55, green: 0.84, blue: 0.64)
}

private struct WorldLoginMotion: ViewModifier {
    var enabled = true
    let delay: Double
    var highlights = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @State private var appeared = false
    @State private var hovered = false

    @ViewBuilder func body(content: Content) -> some View {
        if enabled {
            content
                .brightness(hovered && isEnabled ? 0.08 : 0)
                .shadow(color: WorldLoginPalette.sky.opacity(hovered && isEnabled ? 0.35 : 0), radius: 5)
                .animation(.easeOut(duration: 0.14), value: hovered)
                .modifier(WorldLoginActionHover(active: highlights && isEnabled, hovered: $hovered))
                .opacity(appeared || reduceMotion ? 1 : 0)
                .offset(y: appeared || reduceMotion ? 0 : 8)
                .onAppear {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.32).delay(delay)) {
                        appeared = true
                    }
                }
        } else {
            content
        }
    }
}

private struct WorldSubmitStyle: ViewModifier {
    let enabled: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if enabled {
            content.buttonStyle(.plain).clipShape(Capsule())
        } else {
            content
        }
    }
}

private struct WorldLoginActionHover: ViewModifier {
    let active: Bool
    @Binding var hovered: Bool

    @ViewBuilder func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
        if active {
            content.background(WorldLoginPointerRegion())
                .onHover { hovered = $0 }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

#if targetEnvironment(macCatalyst)
private struct WorldLoginPointerRegion: UIViewRepresentable {
    func makeUIView(context: Context) -> Region { Region() }
    func updateUIView(_ view: Region, context: Context) {}

    final class Region: UIView, UIGestureRecognizerDelegate {
        private lazy var tracking = UIHoverGestureRecognizer(target: self, action: #selector(track(_:)))
        private var inside = false

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            window?.removeGestureRecognizer(tracking)
            if inside { NSCursor.arrow.set() }
            inside = false
            tracking.delegate = self
            tracking.cancelsTouchesInView = false
            newWindow?.addGestureRecognizer(tracking)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }

        @objc private func track(_ gesture: UIHoverGestureRecognizer) {
            let isInside = (gesture.state == .began || gesture.state == .changed)
                && bounds.contains(gesture.location(in: self))
            if isInside {
                inside = true
                DispatchQueue.main.async { [weak self] in
                    guard self?.inside == true else { return }
                    NSCursor.pointingHand.set()
                }
            } else if inside {
                inside = false
                NSCursor.arrow.set()
            }
        }
    }
}
#endif

private struct LoginFieldStyle: ViewModifier {
    @State private var hovered = false
    let world: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if world {
            content
                .textFieldStyle(.plain)
                .padding(.horizontal, 24)
                .frame(height: 54)
                .foregroundStyle(.white)
                .tint(.white)
                .background(.thinMaterial, in: Capsule())
                .background(WorldLoginPalette.sky.opacity(0.34), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(hovered ? 0.62 : 0.22), lineWidth: 1).allowsHitTesting(false))
                .animation(.easeOut(duration: 0.14), value: hovered)
                .onHover { hovered = $0 }
        } else {
            content
                .padding(.horizontal, 14)
                .frame(height: 44)
                .foregroundStyle(.white)
                .tint(.white)
                .cworldGlass(cornerRadius: 10, fill: Color.white.opacity(0.12))
        }
    }
}

private struct WorldLoginLayout<Controls: View>: View {
    let isRegistering: Bool
    @ViewBuilder let controls: () -> Controls

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                WorldLoginWaves().ignoresSafeArea().accessibilityHidden(true)
                ScrollView {
                    VStack(spacing: 0) {
                        HStack(alignment: .firstTextBaseline, spacing: 1) {
                            Image("CearaWorldLoginC")
                                .renderingMode(.original)
                                .interpolation(.high)
                                .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
                            Text("earaWorld")
                                .cworldRoundedFont(18, weight: .bold)
                                .foregroundStyle(.white)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("CearaWorld")
                        .modifier(WorldLoginMotion(delay: 0))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Spacer(minLength: 24)
                        VStack(spacing: 16) {
                            Text(isRegistering ? "Request access" : "Sign in")
                                .cworldRoundedFont(proxy.size.width > 700 ? 46 : 36, weight: .bold)
                                .foregroundStyle(.white)
                                .accessibilityAddTraits(.isHeader)
                                .modifier(WorldLoginMotion(delay: 0.04))
                                .padding(.bottom, 16)
                            controls()
                        }
                        .frame(maxWidth: 390)
                        Spacer(minLength: 40)
                    }
                    .padding(.horizontal, proxy.size.width > 700 ? 48 : 24)
                    .padding(.vertical, 32)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
            }
        }
        .tint(WorldLoginPalette.mint)
        .navigationBarHidden(true)
    }
}

private struct WorldLoginWaves: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: x * w, y: y * h)
            }
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(WorldLoginPalette.ocean))
            func upperWave(_ offset: CGFloat) -> Path {
                Path { wave in
                    wave.move(to: .zero)
                    wave.addLine(to: point(0, 0.66 + offset))
                    wave.addCurve(to: point(0.49, 0.47 + offset),
                                  control1: point(0.24, 0.85 + offset), control2: point(0.32, 0.58 + offset))
                    wave.addCurve(to: point(1, 0.30 + offset),
                                  control1: point(0.67, 0.35 + offset), control2: point(0.81, 0.17 + offset))
                    wave.addLine(to: point(1, 0))
                    wave.closeSubpath()
                }
            }
            context.fill(upperWave(0.052), with: .linearGradient(
                Gradient(colors: [.teal, WorldLoginPalette.mint, .blue]),
                startPoint: point(0, 0.85), endPoint: point(1, 0.18)))
            context.fill(upperWave(0), with: .linearGradient(
                Gradient(colors: [Color(red: 0.07, green: 0.20, blue: 0.44),
                                  Color(red: 0.13, green: 0.47, blue: 0.61),
                                  WorldLoginPalette.mint]),
                startPoint: point(0.47, -0.08), endPoint: point(0.53, 0.67)))
            let shore = Path { wave in
                wave.move(to: point(0, 1))
                wave.addCurve(to: point(0.52, 0.95), control1: point(0.18, 0.78), control2: point(0.28, 0.93))
                wave.addCurve(to: point(1, 0.77), control1: point(0.79, 1.01), control2: point(0.85, 0.81))
                wave.addLine(to: point(1, 1))
                wave.closeSubpath()
            }
            context.fill(shore, with: .linearGradient(
                Gradient(colors: [WorldLoginPalette.sky, .teal, Color.blue.opacity(0.55)]),
                startPoint: point(0.12, 0.86), endPoint: point(0.92, 1.03)))
        }
        .allowsHitTesting(false)
    }
}

#if DEBUG && targetEnvironment(macCatalyst)
private struct CearaWorldLoginPreviews: PreviewProvider {
    static var previews: some View {
        ConnectionView(previewCearaWorldLogin: true)
            .environmentObject(AppModel(
                defaults: UserDefaults(suiteName: "CearaWorldLoginPreview")!,
                keychain: KeychainStore(service: "com.cearaworld.login-preview")
            ))
            .preferredColorScheme(.dark)
            .previewDisplayName("CearaWorld Login")
    }
}
#endif
