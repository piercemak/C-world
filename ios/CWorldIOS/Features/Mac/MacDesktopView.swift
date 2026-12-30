#if targetEnvironment(macCatalyst)
import SwiftUI
import UIKit

enum MacSection: String, CaseIterable, Identifiable {
    case library = "Library", archive = "Archive", history = "Recently Watched", reviews = "Reviews"
    var id: String { rawValue }
    var icon: String {
        switch self { case .library: "square.grid.2x2"; case .archive: "archivebox"; case .history: "clock.arrow.circlepath"; case .reviews: "star" }
    }
}

struct MacDesktopView: View {
    @EnvironmentObject private var appModel: AppModel
    @StateObject private var preferences = MacDesktopPreferences()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var section: MacSection = .library
    @State private var catalog: [CWorldMedia] = []
    @State private var searchIndex = CatalogSearchIndex()
    @State private var searchResults: [CatalogSearchResult] = []
    @State private var resolvedSearch = ""
    @State private var query = ""
    @State private var scope: CatalogSearchScope = .titles
    @State private var searchOpen = false
    @FocusState private var searchFocused: Bool
    @FocusState private var desktopFocused: Bool
    @AppStorage("mac.library.mobileLogoView") private var mobileLogoView = false
    @State private var displayedMobileLogoView = UserDefaults.standard.bool(forKey: "mac.library.mobileLogoView")
    @State private var browseFilter: MacBrowseFilter = .all
    @State private var browseSort: MacBrowseSort = .newest
    @State private var browseAnchor: String?
    @State private var artworkSwitchRequest = 0
    @State private var switchingArtwork = false
    @State private var artworkOffscreen = false
    @State private var page = 0
    @State private var expandedID: String?
    @State private var detail: CWorldMedia?
    @State private var initialSeason: Int?
    @State private var initialEpisode: Int?
    @State private var playback: MacPlaybackSelection?
    @State private var sheet: DesktopSheet?
    @State private var type: ArchiveTypeFilter = .all
    @State private var sort: ArchiveSortMode = .newest
    @State private var archive = ArchiveCatalogSnapshot()
    @State private var hoveredContinueID: String?
    @State private var hoveredNewID: String?
    @State private var hoveredRecentArtwork: URL?
    @State private var showResume = false
    @State private var showPerch = false
    private var libraryExpanded: Bool { showResume || showPerch }

    private func presentPerch(_ visible: Bool) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.55)) {
            expandedID = nil
            showPerch = visible
        }
        desktopFocused = true
    }
    @State private var resumeSnapshotIDs: [String] = []
    @State private var resumeSnapshotInitialized = false
    @State private var showingUsers = false
    @State private var showingColors = false
    @State private var showingRequest = false
    @State private var sidebarHover: String?
    @State private var editingName = false
    @State private var editingBio = false
    @State private var nameDraft = ""
    @State private var bioDraft = ""
    @State private var windowWidth: CGFloat = 1440
    @State private var pagePicker: ClosedRange<Int>?
    @Namespace private var pageUnderline
    @Namespace private var searchSelection
    private enum DesktopSheet: String, Identifiable {
        case profiles, editProfile
        var id: String { rawValue }
    }

    private var compactLibrarySidebar: Bool { mobileLogoView && section == .library && !searchOpen }
    private var libraryContentInset: CGFloat { compactLibrarySidebar ? 30 : 304 }

    private var searching: Bool { searchOpen && !query.trimmingCharacters(in: .whitespaces).isEmpty }
    private var searchRequest: String { "\(query)|\(scope.rawValue)|\(appModel.catalogRevision)" }
    private var searchPending: Bool { resolvedSearch != searchRequest }
    private var identity: String { "\(appModel.apiBaseURL)|\(appModel.user?.id ?? 0)|\(appModel.activeProfile?.id ?? 0)" }
    private var items: [CWorldMedia] { section == .archive ? archive.items : catalog }
    private var artworkPageSize: Int { 6 }
    private var searchPageSize: Int { scope == .episodes ? 9 : 6 }
    private var totalPages: Int { max(1, Int(ceil(Double(searching ? searchResults.count : items.count) / Double(searching ? searchPageSize : artworkPageSize)))) }
    private var resumeItems: [ContinueWatchingItem] { ContinueWatchingItem.make(catalog: catalog, records: Array(appModel.watchProgress.values)) }
    private var newShelfItems: [MacDesktopCatalog.NewMedia] {
        // The reference lists additions newest first; count unique available titles.
        let availableIDs = Set(catalog.map { MacDesktopCatalog.normalizedID($0.id) })
        var seen = Set<String>()
        return Array(MacDesktopCatalog.newMedia.filter { item in
            let id = MacDesktopCatalog.normalizedID(item.id)
            return availableIDs.contains(id) && seen.insert(id).inserted
        }.prefix(10))
    }
    private var browseWatchedIDs: Set<String> {
        let watched = Set(appModel.watchHistory.map(\.showID)).union(appModel.watchProgress.values.filter { $0.currentTime > 5 }.map(\.showID))
        return Set(catalog.filter { media in
            var keys = [media.id, media.assetId]
            if let key = media.movieAsset?.mediaId { keys.append(key) }
            keys += (media.seasons ?? []).flatMap { $0.episodes.map { $0.playbackRef.mediaId } }
            return keys.contains { watched.contains($0) }
        }.map(\.id))
    }
    private var displayedResumeItems: [ContinueWatchingItem] {
        resumeSnapshotIDs.compactMap { id in resumeItems.first(where: { $0.id == id }) }
    }
    private let initialExpandedID: String?
    init(initialSection: MacSection = .library, initialExpandedID: String? = nil, presentsColorPicker: Bool = false, presentsRecent: Bool = false) {
        _section = State(initialValue: initialSection); self.initialExpandedID = initialExpandedID
        _showingColors = State(initialValue: presentsColorPicker); _showResume = State(initialValue: presentsRecent)
    }

    var body: some View {
        ZStack {
            MacBackgroundFill(value: preferences.settings.visualBackground).ignoresSafeArea()
            MacArtworkHoverBackground(url: showResume && detail == nil && playback == nil && !showingUsers && !showingColors && section == .library ? hoveredRecentArtwork : nil)
            if showingUsers {
                MacProfilePicker(isSwitching: true, onContinue: {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.38)) {
                        showingUsers = false
                    }
                }).environmentObject(appModel)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.97)),
                        removal: .opacity.combined(with: .move(edge: .trailing)).combined(with: .scale(scale: 1.02))
                    ))
            } else if let playback {
                NativeVideoPlayerView(mediaID: playback.playbackID, season: playback.season,
                                      episode: playback.episode?.number, title: playback.title,
                                      subtitleURL: playback.subtitleURL, skipIntroStart: playback.episode?.skipIntroStart, skipIntroEnd: playback.episode?.skipIntroEnd,
                                      skipOutroStart: playback.episode?.skipOutroStart,
                                      onClose: {
                                          resumeSnapshotInitialized = false
                                          withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.32)) { self.playback = nil }
                                      })
                    .id(playback.id)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            } else if let detail {
                MacTitleView(media: detail, initialSeason: initialSeason, initialEpisode: initialEpisode,
                             onBack: { withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.32)) { self.detail = nil } }, onPlay: { selection in
                                 withAnimation(reduceMotion ? nil : .spring(response: 0.48, dampingFraction: 0.92)) { playback = selection }
                             })
                    .id("\(detail.id):\(initialSeason ?? 0):\(initialEpisode ?? 0)")
            } else if showPerch {
                MacPerchView(identity: identity, close: { presentPerch(false) }).id(identity)
                    .zIndex(1)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.965, anchor: .top)),
                        removal: .opacity.combined(with: .scale(scale: 1.025))))
            } else if section == .archive {
                MacArchiveView(onBack: { section = .library }, onOpen: { open($0) }, onPlay: { playback = $0 })
            } else if section == .reviews {
                MacReviewsView(catalog: catalog, preferences: preferences, onOpen: { open($0) }, onBack: { section = .library })
            } else {
                GeometryReader { geometry in
                    let panelHeight = min(900, max(620, geometry.size.height * 0.92))
                    ZStack(alignment: .topLeading) {
                        sidebar
                            .frame(width: compactLibrarySidebar ? 220 : 284, height: panelHeight)
                            .offset(x: libraryExpanded || compactLibrarySidebar ? -340 : 0)
                            .opacity(libraryExpanded || compactLibrarySidebar ? 0 : 1)
                            .allowsHitTesting(!libraryExpanded && !compactLibrarySidebar)
                            .accessibilityHidden(libraryExpanded || compactLibrarySidebar)
                        VStack(spacing: 0) {
                            header
                                .padding(.leading, libraryExpanded ? 30 : libraryContentInset)
                            // Keep the toolbar anchored while the secondary row expands below it.
                            logoProfileRow
                                .padding(.leading, 30)
                                .frame(height: compactLibrarySidebar && !libraryExpanded ? 64 : 0)
                                .opacity(compactLibrarySidebar && !libraryExpanded ? 1 : 0)
                                .clipped()
                                .allowsHitTesting(compactLibrarySidebar && !libraryExpanded)
                                .accessibilityHidden(!compactLibrarySidebar || libraryExpanded)
                            ZStack(alignment: .topLeading) {
                                VStack(spacing: 0) {
                                    if searchOpen { searchToolbar; if searching { searchGrid } else { searchPrompt } }
                                    else if section == .history { historyContent }
                                    else if displayedMobileLogoView && section == .library {
                                        MacLogoBrowseView(catalog: catalog, resume: resumeItems, watchedIDs: browseWatchedIDs, revealed: !artworkOffscreen,
                                                          filter: $browseFilter, sort: $browseSort, anchor: $browseAnchor,
                                                          onOpen: { open($0) })
                                        .opacity(libraryExpanded ? 0 : 1)
                                    }
                                    else {
                                        pageNavigation
                                            .offset(y: libraryExpanded ? -100 : 0)
                                            .opacity(libraryExpanded ? 0 : 1)
                                        cardGrid
                                            .offset(x: libraryExpanded ? geometry.size.width : 0)
                                            .opacity(libraryExpanded ? 0 : 1)
                                    }
                                }
                                .padding(.leading, libraryContentInset)
                                .offset(x: artworkOffscreen && !reduceMotion ? geometry.size.width : 0)
                                .opacity(artworkOffscreen ? 0 : 1)
                                .allowsHitTesting(!libraryExpanded && !switchingArtwork)
                                .accessibilityHidden(libraryExpanded || switchingArtwork)
                                .task(id: artworkSwitchRequest) {
                                    guard switchingArtwork else { return }
                                    await performArtworkSwitch()
                                }
                                if showResume {
                                    continueContent
                                        .padding(.leading, 30)
                                        .transition(.opacity)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        }
                        .padding(.trailing, 50).padding(.top, 50)
                    }
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.55), value: compactLibrarySidebar)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.55), value: libraryExpanded)
                    .frame(maxWidth: 1400).frame(height: panelHeight)
                    .background(.black.opacity(0.20), in: RoundedRectangle(cornerRadius: 20))
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 32)
                    .onAppear { windowWidth = geometry.size.width }
                    .onChange(of: geometry.size.width) { _, value in windowWidth = value }
                }
            }
        }
        .foregroundStyle(.white)
        .font(.custom(CWorldFonts.poppins(), size: 14))
        .buttonStyle(MacInteractiveButtonStyle())
        .background(MacWindowConfiguration())
        .focusable().focused($desktopFocused)
        .focusEffectDisabled()
        .onAppear {
            rebuild(); loadPreferences(); expandedID = initialExpandedID; desktopFocused = true
            if showResume { captureResumeSnapshot() }
        }
        .onChange(of: appModel.catalogRevision) { _, _ in rebuild() }
        .onChange(of: appModel.catalog.count) { _, _ in rebuild() }
        .onChange(of: identity) { _, _ in
            showPerch = false
            browseAnchor = nil; browseFilter = .all
            playback = nil; detail = nil; sheet = nil; query = ""; page = 0
            resumeSnapshotIDs = []; resumeSnapshotInitialized = false
            showingColors = false; showingRequest = false; editingName = false; editingBio = false
            loadPreferences()
        }
        .onChange(of: type) { _, _ in rebuildArchive() }
        .onChange(of: sort) { _, _ in rebuildArchive() }
        .task(id: searchRequest) {
            do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24)) {
                searchResults = searchIndex.search(query, scope: scope)
                resolvedSearch = searchRequest
                page = 0
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .cworldMacSearch)) { _ in
            guard playback == nil else { return }
            detail = nil; openSearch()
        }
        .onReceive(NotificationCenter.default.publisher(for: .cworldMacPlayerBack)) { notification in
            guard let selection = notification.object as? PlayerSelection,
                  let media = appModel.media(for: selection.mediaID) else { return }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                playback = nil
                showingUsers = false; showingColors = false
                initialSeason = selection.season; initialEpisode = selection.episode
                detail = media
                resumeSnapshotInitialized = false
            }
        }
        .onKeyPress("/") {
            guard !showPerch, !searchFocused, !editingName, !editingBio, playback == nil, !showingColors, !showingUsers else { return .ignored }
            openSearch(); return .handled
        }
        .onKeyPress(.escape) {
            if showingColors { showingColors = false; return .handled }
            if expandedID != nil { withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.85)) { expandedID = nil }; return .handled }
            if showPerch { return .ignored } // BirdBrain owns Escape at each navigation level.
            if searchOpen { closeSearch(); return .handled }
            return .ignored
        }
        .onReceive(NotificationCenter.default.publisher(for: .cworldMacRefresh)) { _ in
            Task {
                await appModel.refreshCatalog(); await appModel.refreshSharedWatchData()
                resumeSnapshotInitialized = false
                if showResume { captureResumeSnapshot() }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && playback == nil {
                Task {
                    await appModel.refreshSharedWatchData()
                    resumeSnapshotInitialized = false
                    if showResume { captureResumeSnapshot() }
                }
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .profiles: MacProfilePicker(isSwitching: true).environmentObject(appModel)
            case .editProfile:
                if let profile = appModel.activeProfile {
                    MacProfileEditor(profile: profile).environmentObject(appModel)
                }
            }
        }
        .blur(radius: showingColors || showingRequest ? 4 : 0)
        .overlay {
            if showingColors { MacColorPicker(preferences: preferences, close: { withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) { showingColors = false } }) }
            if showingRequest { MacDialog(width: 600, close: { showingRequest = false }) { MacRequestView(onClose: { showingRequest = false }) } }
        }
    }

    private var logoProfileRow: some View {
        HStack(spacing: 14) {
            Button { sheet = .editProfile } label: {
                if let profile = appModel.activeProfile {
                    ProfileAvatar(profile: profile, size: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }.help("Edit profile")
            VStack(alignment: .leading, spacing: 4) {
                Text(appModel.activeProfile?.name ?? "CWorld")
                    .font(.custom(CWorldFonts.poppins(.semibold), size: 15))
                Text(preferences.settings.profileBio.isEmpty ? "Welcome to your world." : preferences.settings.profileBio)
                    .font(.custom(CWorldFonts.poppins(), size: 12))
                    .foregroundStyle(.white.opacity(0.45)).lineLimit(1)
            }
            Spacer(minLength: 20)
            Button {
                captureResumeSnapshot()
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.55)) {
                    showResume = true; expandedID = nil; page = 0; closeSearch()
                }
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        if resumeItems.isEmpty {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 22, weight: .light))
                        } else {
                            ForEach(Array(resumeItems.prefix(3).enumerated()), id: \.element.id) { index, item in
                                CatalogImage(url: MacDesktopCatalog.placeholder(item.media, season: item.progress.season, episode: item.episode?.number),
                                             showsBorder: false, maxPixelSize: 240)
                                    .frame(width: 54, height: 32).clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 5))
                                    .rotationEffect(.degrees(Double(index - 1) * 7))
                                    .offset(x: CGFloat(index - 1) * 12, y: index == 1 ? -2 : 2)
                                    .shadow(color: .black.opacity(0.25), radius: 4, y: 3)
                                    .zIndex(index == 1 ? 3 : Double(index))
                            }
                        }
                    }.frame(width: 82, height: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Recently Watched")
                            .font(.custom(CWorldFonts.poppins(.semibold), size: 12))
                        Text(resumeItems.isEmpty ? "Explore your history" : "\(min(resumeItems.count, 10)) titles to continue")
                            .font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
                    }.lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                }
                .padding(.horizontal, 8).frame(height: 52)
                .contentShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.025, pressedScale: 0.98))
            .help("Open Recently Watched")
            .accessibilityLabel("Open Recently Watched")
        }
        .frame(height: 64)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { sheet = .editProfile } label: {
                if let profile = appModel.activeProfile {
                    ProfileAvatar(profile: profile, size: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(alignment: .bottomTrailing) { Image(systemName: "pencil.circle.fill").foregroundStyle(.white).opacity(sidebarHover == "photo" ? 1 : 0).offset(x: 7, y: 5) }
                }
            }.help("Change profile picture").onHover { sidebarHover = $0 ? "photo" : nil }.padding(.bottom, 20)
            VStack(alignment: .leading, spacing: 4) {
                if editingName {
                    HStack(spacing: 5) {
                        TextField("Name", text: $nameDraft).textFieldStyle(.roundedBorder).onSubmit { saveName() }
                        Button(action: saveName) { Image(systemName: "checkmark") }.help("Save name")
                    }
                } else {
                    Button { nameDraft = appModel.activeProfile?.name ?? ""; editingName = true } label: {
                        HStack(spacing: 6) { Text(appModel.activeProfile?.name ?? "CWorld").lineLimit(1); Image(systemName: "pencil").font(.caption2).opacity(sidebarHover == "name" ? 1 : 0) }
                    }.onHover { sidebarHover = $0 ? "name" : nil }
                }
                Group {
                    if editingBio {
                        HStack(spacing: 5) {
                            TextField("User Bio", text: $bioDraft).textFieldStyle(.roundedBorder).onSubmit { saveBio() }
                            Button(action: saveBio) { Image(systemName: "checkmark") }.help("Save bio")
                        }
                    } else {
                        Button { bioDraft = preferences.settings.profileBio; editingBio = true } label: {
                            HStack(spacing: 6) { Text(preferences.settings.profileBio.isEmpty ? "Welcome to your world." : preferences.settings.profileBio).lineLimit(2); Image(systemName: "pencil").font(.caption2).opacity(sidebarHover == "bio" ? 1 : 0) }
                        }.foregroundStyle(Color(white: 0.36)).onHover { sidebarHover = $0 ? "bio" : nil }
                    }
                }.font(.custom(CWorldFonts.poppins(), size: 14)).padding(.top, 14)
            }
            .font(.custom(CWorldFonts.poppins(.semibold), size: 16))
            .padding(.bottom, windowWidth <= 1280 ? 40 : windowWidth < 1536 ? 16 : 64)
            Divider().overlay(Color(white: 0.145)).opacity(compactLibrarySidebar ? 0 : 1)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: windowWidth <= 1280 ? 14 : 24) {
                  if searching && scope == .episodes {
                    ForEach(MacDesktopCatalog.page(searchResults, index: page, size: searchPageSize)) { result in
                        Button { closeSearch(); open(result.media, season: result.season, episode: result.episode) } label: {
                            VStack(alignment: .leading, spacing: 3) { Text(result.media.title).font(.system(size: 13, weight: .semibold)); Text("S\(result.season ?? 1)E\(result.episode ?? 1) — \(result.title)").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)) }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .lineLimit(2)
                        }.buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.01))
                    }
                  } else {
                    ForEach(MacDesktopCatalog.page(searching ? searchResults.map(\.media) : items, index: page).enumerated().map { IndexedMedia(index: $0.offset, media: $0.element) }) { entry in
                        Button { selectCard(entry.media) } label: {
                            Text(MacDesktopCatalog.sidebarTitle(entry.media)).font(.custom(CWorldFonts.poppins(), size: windowWidth <= 1280 ? 21 : 22))
                                .foregroundStyle(expandedID == entry.media.id || sidebarHover == entry.media.id ? .white : Color(white: 0.36))
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                                .frame(width: 204, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .onHover { hovering in
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                                if hovering { sidebarHover = entry.media.id }
                                else if sidebarHover == entry.media.id { sidebarHover = nil }
                            }
                        }
                        .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1, pressedScale: 1))
                    }
                  }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, windowWidth <= 1280 ? 18 : windowWidth < 1536 ? 16 : 64)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: page)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: searching)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: scope)
            }
            .opacity(compactLibrarySidebar ? 0 : 1)
            .offset(x: compactLibrarySidebar ? -16 : 0)
            .allowsHitTesting(!compactLibrarySidebar)
            .accessibilityHidden(compactLibrarySidebar)
            MacRecentLauncher(items: resumeItems) {
                if !showResume { captureResumeSnapshot() }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.55)) {
                    section = .library; showResume.toggle(); expandedID = nil; page = 0; closeSearch()
                }
            }
        }
        .padding(.leading, compactLibrarySidebar ? 20 : 30)
        .padding(.trailing, compactLibrarySidebar ? 16 : 50).padding(.vertical, 50)
    }

    private var header: some View {
        HStack(spacing: 14) {
            Text(section.rawValue)
                .font(.custom(CWorldFonts.poppins(.semibold), size: 28))
                .accessibilityAddTraits(.isHeader)
            Group {
                HStack(spacing: -6) {
                    ForEach(0..<3) { _ in MacBackgroundFill(value: preferences.settings.visualBackground).frame(width: 36, height: 36).clipShape(Circle()) }
                }.accessibilityHidden(true)
                Button { withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { showingRequest = true } } label: { Image(systemName: "plus.circle").font(.system(size: 20)) }.help("Request media")
                Button { withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.4)) { showingUsers = true } } label: {
                    Image(systemName: "person.2.fill").font(.system(size: 18)).foregroundStyle(.white.opacity(0.7))
                }.help("Users").accessibilityIdentifier("mac.users")
            }
            Spacer(minLength: 8)
            if section == .library && !libraryExpanded && !searchOpen {
                Button { presentPerch(true) } label: {
                    Image("BirdBrainBody")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 27, height: 27)
                        .offset(y: -1.35)
                        .accessibilityHidden(true)
                        .frame(width: 38, height: 40)
                        .cworldLiquidGlass(in: RoundedRectangle(cornerRadius: 14), fallback: .white.opacity(0.07), interactive: true)
                }
                .help("BirdBrain · Bird study")
                .accessibilityLabel("Open BirdBrain bird study")
                .accessibilityIdentifier("mac.library.perch")
                .disabled(switchingArtwork)
                Button {
                    guard !switchingArtwork else { return }
                    switchingArtwork = true
                    artworkSwitchRequest += 1
                } label: {
                    Image(systemName: mobileLogoView ? "square.grid.2x2" : "rectangle.portrait.on.rectangle.portrait")
                        .font(.system(size: 15, weight: .medium))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 38, height: 40)
                        .cworldLiquidGlass(in: RoundedRectangle(cornerRadius: 14), fallback: .white.opacity(0.07), interactive: true)
                }
                .help(mobileLogoView ? "Show card images" : "Show mobile logos")
                .accessibilityLabel(mobileLogoView ? "Switch to card images" : "Switch to mobile logos")
                .accessibilityIdentifier("mac.library.artworkToggle")
                .disabled(switchingArtwork)
            }
            HStack(spacing: 10) {
                Button {
                    if searchOpen { closeSearch() }
                    else { openSearch() }
                } label: { Image(systemName: searchOpen ? "xmark" : "magnifyingglass").font(.system(size: 14, weight: .medium)).frame(width: 28, height: 28) }
                .help(searchOpen ? "Close search (Esc)" : "Search library (/)")
                .accessibilityLabel(searchOpen ? "Close search" : "Search library")
                if searchOpen {
                    TextField(scope == .titles ? "Search movies & shows" : "Search episodes", text: $query)
                        .textFieldStyle(.plain).focused($searchFocused).frame(minWidth: 100)
                        .onSubmit {
                            if let result = searchIndex.search(query, scope: scope).first {
                                searchFocused = false
                                open(result.media, season: result.season, episode: result.episode)
                            }
                        }
                    if !query.isEmpty {
                        Button { query = ""; searchFocused = true } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.45))
                        }.help("Clear search").accessibilityLabel("Clear search")
                    }
                }
            }
            .padding(6).frame(width: searchOpen ? min(360, max(240, windowWidth - 940)) : 40)
            .cworldLiquidGlass(in: RoundedRectangle(cornerRadius: 14), fallback: .white.opacity(0.07), interactive: true)
            .overlay { RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(searchFocused ? 0.24 : 0.07)) }
            .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.88), value: searchOpen)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: searchFocused)
            Button { withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) { showingColors = true } } label: {
                Image(systemName: "paintpalette.fill").frame(width: 36, height: 36)
                    .background { MacBackgroundFill(value: preferences.settings.visualBackground).clipShape(RoundedRectangle(cornerRadius: 10)) }
            }.help("Pick a Color").accessibilityIdentifier("mac.colors")
        }.padding(.bottom, windowWidth <= 1280 ? 0 : 20)
    }

    @MainActor
    private func performArtworkSwitch() async {
        defer {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                displayedMobileLogoView = mobileLogoView
                artworkOffscreen = false
                switchingArtwork = false
            }
        }
        if reduceMotion {
            expandedID = nil
            mobileLogoView.toggle()
            displayedMobileLogoView = mobileLogoView
            return
        }
        let exitAnimation = Animation.timingCurve(0.4, 0, 0.8, 1, duration: 0.48)
        let entranceAnimation = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.55)
        // Change the surrounding layout immediately, keeping the outgoing grid mounted.
        withAnimation(exitAnimation) {
            expandedID = nil
            mobileLogoView.toggle()
            artworkOffscreen = true
        }
        do { try await Task.sleep(for: .milliseconds(480)) } catch { return }
        guard !Task.isCancelled else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { displayedMobileLogoView = mobileLogoView }
        // Lay out the incoming grid offscreen before revealing it.
        do { try await Task.sleep(for: .milliseconds(32)) } catch { return }
        guard !Task.isCancelled else { return }
        withAnimation(entranceAnimation) { artworkOffscreen = false }
        do { try await Task.sleep(for: .milliseconds(550)) } catch { return }
    }

    private var pageSlots: [ClosedRange<Int>] {
        let last = totalPages - 1
        let visible: [Int]
        if totalPages <= 7 { visible = Array(0...last) }
        else if page <= 3 { visible = [0, 1, 2, 3, 4, last] }
        else if page >= last - 3 { visible = [0] + Array((last - 4)...last) }
        else { visible = [0, page - 1, page, page + 1, last] }

        var slots: [ClosedRange<Int>] = []
        for index in visible {
            if let previous = slots.last?.upperBound, previous + 1 < index {
                slots.append((previous + 1)...(index - 1))
            }
            slots.append(index...index)
        }
        return slots
    }

    private func selectLibraryPage(_ index: Int) {
        pagePicker = nil
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.32)) {
            page = index
            expandedID = nil
        }
    }

    private func pageRow(compact: Bool) -> some View {
        HStack(spacing: compact ? 6 : 24) {
            ForEach(pageSlots, id: \.self) { range in
                if range.lowerBound == range.upperBound {
                    let index = range.lowerBound
                    Button { selectLibraryPage(index) } label: {
                        Text(compact ? "\(index + 1)" : "Page \(index + 1)")
                            .monospacedDigit()
                            .foregroundStyle(page == index ? .white : Color(white: 0.36))
                            .frame(width: compact ? 30 : 62)
                            .padding(.vertical, 12)
                            .overlay(alignment: .bottom) {
                                if page == index {
                                    Rectangle().fill(.white).frame(height: 1)
                                        .matchedGeometryEffect(id: "pageUnderline", in: pageUnderline)
                                }
                            }
                    }
                    .accessibilityLabel("Page \(index + 1)")
                    .accessibilityAddTraits(page == index ? .isSelected : [])
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(x: index < page ? -6 : 6)))
                } else {
                    Button { pagePicker = range } label: {
                        Text("…").foregroundStyle(Color(white: 0.55))
                            .frame(width: compact ? 30 : 62).padding(.vertical, 12)
                    }
                    .accessibilityLabel("Choose a page from \(range.lowerBound + 1) to \(range.upperBound + 1)")
                    .popover(isPresented: Binding(get: { pagePicker == range }, set: { if !$0 && pagePicker == range { pagePicker = nil } })) {
                        ScrollView {
                            LazyVGrid(columns: Array(repeating: GridItem(.fixed(42)), count: 3)) {
                                ForEach(range, id: \.self) { index in
                                    Button("\(index + 1)") { selectLibraryPage(index) }
                                        .frame(width: 42, height: 32)
                                        .accessibilityLabel("Page \(index + 1)")
                                }
                            }.padding(10)
                        }.frame(width: 168, height: min(200, CGFloat((range.count + 2) / 3) * 40 + 20))
                    }
                }
            }
        }
    }

    private var pageNavigation: some View {
        ViewThatFits(in: .horizontal) {
            pageRow(compact: false)
            pageRow(compact: true)
        }
        .frame(maxWidth: .infinity)
        .onChange(of: page) { _, _ in pagePicker = nil }
        .padding(.bottom, 28).padding(.top, 8)
    }

    private var cardGrid: some View {
        GeometryReader { geometry in
            let visible = MacDesktopCatalog.page(items, index: page, size: artworkPageSize)
            if items.isEmpty {
                ContentUnavailableView("No titles", systemImage: "film", description: Text("Try another filter or refresh the catalog."))
            } else {
                ZStack(alignment: .topLeading) {
                    Color.clear.contentShape(Rectangle()).onTapGesture { withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.85)) { expandedID = nil } }
                    ForEach(Array(visible.enumerated()), id: \.element.id) { index, media in
                        let selected = visible.firstIndex { $0.id == expandedID }
                        let useLogos = displayedMobileLogoView && section == .library
                        let rect = useLogos
                            ? mobileLogoFrame(index: index, size: geometry.size)
                            : MacGalleryGeometry.frame(index: index, selected: selected, size: geometry.size, windowWidth: windowWidth)
                        ZStack {
                            MacArtworkCard(media: media, expanded: expandedID == media.id, dimmed: expandedID != nil && expandedID != media.id,
                                       onSelect: { selectCard(media) }, onOpen: { open(media) })
                                .opacity(useLogos ? 0 : 1)
                                .allowsHitTesting(!useLogos)
                                .accessibilityHidden(useLogos)
                            MacMobileLogoCard(media: media, onOpen: { open(media) })
                                .opacity(useLogos ? 1 : 0)
                                .allowsHitTesting(useLogos)
                                .accessibilityHidden(!useLogos)
                        }
                            .frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY)
                            .zIndex(expandedID == media.id ? 2 : 1)
                            .animation(reduceMotion ? nil : .spring(response: 0.52, dampingFraction: 0.86).delay(Double(index) * 0.025), value: useLogos)
                    }
                }.animation(reduceMotion ? nil : .interpolatingSpring(mass: 0.82, stiffness: 380, damping: 30), value: expandedID)
                    .overlay { MacSwipeCapture { delta in
                        guard totalPages > 1 else { return }
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.4)) {
                            page = min(max(0, page + (delta < 0 ? 1 : -1)), totalPages - 1); expandedID = nil
                        }
                    }.allowsHitTesting(true) }
                    .id(page).transition(.opacity)
                    .simultaneousGesture(DragGesture(minimumDistance: 45).onEnded { value in
                        guard abs(value.translation.width) > abs(value.translation.height) * 1.35,
                              totalPages > 1 else { return }
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.4)) {
                            page = min(max(0, page + (value.translation.width < 0 ? 1 : -1)), totalPages - 1)
                            expandedID = nil
                        }
                    })
            }
        }
    }

    private func mobileLogoFrame(index: Int, size: CGSize) -> CGRect {
        let column = size.width / 4
        let row = size.height / 2
        let height = max(80, row - 22)
        let width = max(40, min(column - 28, (height - 52) * 2 / 3))
        return CGRect(x: CGFloat(index % 4) * column + (column - width) / 2,
                      y: CGFloat(index / 4) * row,
                      width: width, height: min(height, width * 1.5 + 52))
    }

    private var searchToolbar: some View {
        HStack(spacing: 6) {
            ForEach([CatalogSearchScope.titles, .episodes], id: \.self) { target in
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { scope = target; page = 0 }
                } label: {
                    Text(target == .titles ? "Movies & Shows" : "Episodes")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(scope == target ? 1 : 0.5))
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background {
                            if scope == target {
                                Capsule().fill(.white.opacity(0.12))
                                    .matchedGeometryEffect(id: "scope", in: searchSelection)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 8)
            if searching {
                Text(searchPending ? "Searching…" : "\(searchResults.count) \(searchResults.count == 1 ? "match" : "matches")")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.45))
                if totalPages > 1 {
                    Button { changeSearchPage(by: -1) } label: { Image(systemName: "chevron.left").frame(width: 30, height: 30).background(.white.opacity(0.06), in: Circle()) }
                        .disabled(page == 0).accessibilityLabel("Previous results")
                    Text("\(page + 1) / \(totalPages)").font(.system(size: 11)).monospacedDigit().foregroundStyle(.white.opacity(0.6))
                    Button { changeSearchPage(by: 1) } label: { Image(systemName: "chevron.right").frame(width: 30, height: 30).background(.white.opacity(0.06), in: Circle()) }
                        .disabled(page >= totalPages - 1).accessibilityLabel("Next results")
                }
            }
        }.padding(.vertical, 20).padding(.horizontal, 8)
    }

    private var searchPrompt: some View {
        VStack(spacing: 12) {
            Image(systemName: "magnifyingglass").font(.system(size: 28, weight: .light)).foregroundStyle(.white.opacity(0.4))
            Text(scope == .titles ? "Find your next watch" : "Find an episode").font(.custom(CWorldFonts.poppins(.semibold), size: 20))
            Text(scope == .titles ? "Search your library by title." : "Search by episode name or series.")
                .font(.system(size: 13)).foregroundStyle(.white.opacity(0.45))
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var searchGrid: some View {
        ScrollView {
            if searchResults.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 28, weight: .light)).foregroundStyle(.white.opacity(0.4))
                    Text(searchPending ? "Searching your library" : "No matches yet")
                        .font(.custom(CWorldFonts.poppins(.semibold), size: 20))
                    Text(searchPending ? " " : "Try another title, series, or episode name.")
                        .font(.system(size: 13)).foregroundStyle(.white.opacity(0.5))
                }.frame(maxWidth: .infinity).padding(.top, 80)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18), count: 3), spacing: 20) {
                    ForEach(MacDesktopCatalog.page(searchResults, index: page, size: searchPageSize)) { result in
                        Button { open(result.media, season: result.season, episode: result.episode) } label: {
                            MacSearchResultCard(result: result)
                        }.buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.025, pressedScale: 0.98, lift: 3))
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 10)))
                    }
                }.padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 24)
                    .opacity(searchPending ? 0.55 : 1)
                    .allowsHitTesting(!searchPending)
            }
        }
        .scrollIndicators(.hidden)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: searchPending)
    }

    private func changeSearchPage(by offset: Int) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.28)) {
            page = min(totalPages - 1, max(0, page + offset))
        }
    }

    private var archiveFilters: some View {
        HStack {
            Picker("Media", selection: $type) { ForEach(ArchiveTypeFilter.allCases) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented).frame(width: 260)
            Spacer()
            Picker("Sort", selection: $sort) { ForEach(ArchiveSortMode.allCases) { Text($0.rawValue).tag($0) } }.frame(width: 210)
        }.padding(.vertical, 5)
    }

    private var continueContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Continue Watching").font(.custom(CWorldFonts.poppins(.semibold), size: 20))
                    Spacer()
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.55)) { showResume = false }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 34, height: 34)
                            .cworldLiquidGlass(in: Circle(), fallback: .white.opacity(0.07), interactive: true)
                    }
                    .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1.06, pressedScale: 0.94))
                    .help("Back to Library")
                    .accessibilityLabel("Back to Library")
                    .padding(.trailing, 8)
                }
                .modifier(MacRecentEntrance(delay: 0.32))
                if displayedResumeItems.isEmpty {
                    Text("Your unfinished movies and episodes will appear here.")
                        .foregroundStyle(.white.opacity(0.6)).padding(.vertical, 18)
                        .modifier(MacRecentEntrance(delay: 0.38))
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(displayedResumeItems.enumerated()), id: \.element.id) { index, item in
                            MacHistoryCard(media: item.media, season: item.progress.season, episode: item.progress.episode,
                                           onOpen: { resumeFromShelf(item) },
                                           onRemove: { removeFromResumeSnapshot(item, index: index) }, onArtworkHover: { url, hovering in
                                               if hovering { hoveredContinueID = item.id }
                                               else if hoveredContinueID == item.id { hoveredContinueID = nil }
                                               updateRecentArtworkHover(url, hovering)
                                           })
                                .modifier(MacRecentEntrance(delay: 0.40 + Double(index) * 0.065))
                        }
                    }.padding(.horizontal, 10).padding(.vertical, 8)
                }
                MacShelfHoverDots(ids: displayedResumeItems.map(\.id), activeID: hoveredContinueID,
                                  artworkURL: hoveredContinueID == nil ? nil : hoveredRecentArtwork)
                    .modifier(MacRecentEntrance(delay: 0.48))
                Text("New on CearaWorld").font(.custom(CWorldFonts.poppins(.semibold), size: 20))
                    .padding(.top, 12)
                    .modifier(MacRecentEntrance(delay: 0.52))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(newShelfItems.enumerated()), id: \.element.id) { index, item in
                            if let media = catalog.first(where: { MacDesktopCatalog.normalizedID($0.id) == MacDesktopCatalog.normalizedID(item.id) }) {
                                MacHistoryCard(media: media, season: item.season, episode: item.episode,
                                               onOpen: { open(media, season: item.season, episode: item.episode) }, onRemove: nil, isNew: true, onArtworkHover: { url, hovering in
                                                   if hovering { hoveredNewID = item.id }
                                                   else if hoveredNewID == item.id { hoveredNewID = nil }
                                                   updateRecentArtworkHover(url, hovering)
                                               })
                                    .modifier(MacRecentEntrance(delay: 0.60 + Double(index) * 0.065))
                            }
                        }
                    }.padding(.horizontal, 10).padding(.vertical, 8)
                }
                MacShelfHoverDots(ids: newShelfItems.map(\.id), activeID: hoveredNewID,
                                  artworkURL: hoveredNewID == nil ? nil : hoveredRecentArtwork)
                    .modifier(MacRecentEntrance(delay: 0.68))
            }.padding(.top, 24).padding(.bottom, 18)
        }
    }

    private var historyContent: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if appModel.watchHistory.isEmpty { ContentUnavailableView("No watch history", systemImage: "clock") }
                ForEach(appModel.watchHistory) { record in
                    if let media = appModel.media(for: record.showID) {
                        HStack(spacing: 16) {
                            CatalogImage(url: media.artwork.card, maxPixelSize: 320).frame(width: 100, height: 66).clipped().clipShape(RoundedRectangle(cornerRadius: 10))
                            Button { open(media, season: record.season, episode: record.episode) } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(media.title).font(.headline)
                                    Text(record.episode.map { "Season \(record.season ?? 1) · Episode \($0)" } ?? "Movie")
                                        .font(.caption).foregroundStyle(.secondary)
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }
                            Button { Task { await appModel.removeWatchHistory(record) } } label: { Image(systemName: "xmark.circle") }.help("Remove from history")
                        }.padding(12).macPanel()
                    }
                }
            }.padding(.vertical, 14)
        }
    }

    private func selectCard(_ media: CWorldMedia) {
        if searching { open(media); return }
        if expandedID == media.id { open(media) }
        else { withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.85)) { expandedID = media.id } }
    }
    private func open(_ media: CWorldMedia, season: Int? = nil, episode: Int? = nil) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { initialSeason = season; initialEpisode = episode; detail = media }
    }
    private func closeSearch() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.26)) { searchOpen = false; query = ""; scope = .titles; page = 0; searchFocused = false }
        desktopFocused = true
    }
    private func openSearch() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
            section = .library; showResume = false; showPerch = false; searchOpen = true; expandedID = nil; page = 0
        }
        searchFocused = true
    }
    private func resumeFromShelf(_ item: ContinueWatchingItem) {
        hoveredRecentArtwork = nil; hoveredContinueID = nil
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) {
            initialSeason = item.progress.season
            initialEpisode = item.progress.episode
            detail = item.media
            playback = .resume(item)
        }
    }
    private func saveName() { Task { if await appModel.updateProfileName(nameDraft) { editingName = false } } }
    private func saveBio() { preferences.update { $0.profileBio = bioDraft }; editingBio = false }
    private func updateRecentArtworkHover(_ url: URL?, _ hovering: Bool) {
        if hovering { hoveredRecentArtwork = url }
        else if hoveredRecentArtwork == url { hoveredRecentArtwork = nil }
    }

    private func captureResumeSnapshot() {
        guard !resumeSnapshotInitialized else { return }
        resumeSnapshotIDs = Array(resumeItems.prefix(10).map(\.id))
        resumeSnapshotInitialized = true
    }
    private func removeFromResumeSnapshot(_ item: ContinueWatchingItem, index: Int) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.28)) {
            resumeSnapshotIDs.removeAll { $0 == item.id }
        }
        Task {
            guard !Task.isCancelled else { return }
            if !(await appModel.removeFromContinueWatching(item.media)) {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.28)) {
                    guard !resumeSnapshotIDs.contains(item.id) else { return }
                    resumeSnapshotIDs.insert(item.id, at: min(index, resumeSnapshotIDs.count))
                }
            }
        }
    }
    private func rebuild() {
        catalog = MacDesktopCatalog.ordered(appModel.catalog)
        searchIndex = CatalogSearchIndex(catalog: catalog)
        searchResults = searchIndex.search(query, scope: scope)
        rebuildArchive()
    }
    private func rebuildArchive() {
        archive = ArchiveCatalogSnapshot(catalog: appModel.catalog, type: type, sort: sort)
        page = 0; expandedID = nil
    }
    private func loadPreferences() {
        preferences.load(server: appModel.apiBaseURL, userID: appModel.user?.id, profileID: appModel.activeProfile?.id)
    }
    private struct IndexedMedia: Identifiable { let index: Int; let media: CWorldMedia; var id: String { media.id } }
}

/// Animate only presentation, keeping each tile's measured size stable.
struct MacRecentEntrance: ViewModifier {
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .opacity(visible || reduceMotion ? 1 : 0)
            .offset(x: visible || reduceMotion ? 0 : -32)
            .task {
                guard !visible else { return }
                guard !reduceMotion else { visible = true; return }
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.42)) { visible = true }
            }
    }
}

private struct MacSwipeCapture: UIViewRepresentable {
    let onSwipe: (CGFloat) -> Void
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onSwipe: (CGFloat) -> Void
        weak var region: UIView?
        init(onSwipe: @escaping (CGFloat) -> Void) { self.onSwipe = onSwipe }
        @objc func pan(_ recognizer: UIPanGestureRecognizer) {
            guard recognizer.state == .ended else { return }
            let translation = recognizer.translation(in: recognizer.view).x
            let velocity = recognizer.velocity(in: recognizer.view).x
            if abs(translation) > 50 || abs(velocity) > 250 { onSwipe(translation != 0 ? translation : velocity) }
        }
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            if let region, let window = region.window {
                let point = pan.location(in: window)
                guard region.convert(region.bounds, to: window).contains(point) else { return false }
            }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y) * 1.2
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
    }
    func makeCoordinator() -> Coordinator { Coordinator(onSwipe: onSwipe) }
    func makeUIView(context: Context) -> UIView {
        let view = SwipeCaptureView(frame: .zero)
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        context.coordinator.region = view
        view.installPan(target: context.coordinator)
        return view
    }
    func updateUIView(_ view: UIView, context: Context) { context.coordinator.onSwipe = onSwipe }
}

private final class SwipeCaptureView: UIView {
    private var coordinator: MacSwipeCapture.Coordinator?
    private weak var installedOn: UIView?
    func installPan(target: MacSwipeCapture.Coordinator) {
        coordinator = target
        DispatchQueue.main.async { [weak self] in
            guard let self, let parent = self.window, self.installedOn !== parent else { return }
            let pan = UIPanGestureRecognizer(target: target, action: #selector(MacSwipeCapture.Coordinator.pan(_:)))
            pan.cancelsTouchesInView = false
            pan.delaysTouchesBegan = false
            pan.delegate = target
            if #available(macCatalyst 13.0, *) { pan.allowedScrollTypesMask = [.continuous] }
            parent.addGestureRecognizer(pan)
            self.installedOn = parent
        }
    }
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { false }
}

private struct MacSearchResultCard: View {
    let result: CatalogSearchResult
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    private var badge: String {
        if let season = result.season, let episode = result.episode {
            return String(format: "S%02dE%02d", season, episode)
        }
        return result.media.type == "movie" ? "Movie" : "Series"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .frame(height: result.episode == nil ? 190 : 155)
                .overlay {
                    CatalogImage(url: result.episode == nil ? result.media.artwork.card : MacDesktopCatalog.placeholder(result.media, season: result.season, episode: result.episode), showsBorder: false, maxPixelSize: 800)
                        .scaleEffect(hovered && !reduceMotion ? 1.035 : 1)
                }
                .clipped()
                .overlay(alignment: .topLeading) {
                    Text(badge).font(.system(size: 10, weight: .semibold)).tracking(0.5)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(.black.opacity(0.6), in: Capsule()).padding(12)
                }
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(result.title).font(.custom(CWorldFonts.poppins(.semibold), size: 13))
                        .lineLimit(2).frame(height: 38, alignment: .topLeading)
                    Text(result.subtitle).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.65)).opacity(hovered ? 1 : 0)
                    .offset(x: hovered ? 0 : -4)
            }.padding(14)
        }
        .foregroundStyle(.white)
        .background(.white.opacity(hovered ? 0.09 : 0.045))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(hovered ? 0.22 : 0.08)) }
        .shadow(color: .black.opacity(hovered ? 0.3 : 0.15), radius: hovered ? 16 : 8, y: 6)
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: hovered)
    }
}

private enum MacBrowseFilter: String, CaseIterable {
    case all = "All", movies = "Movies", shows = "Shows", unwatched = "Unwatched", progress = "In Progress"
}
private enum MacBrowseSort: String, CaseIterable {
    case newest = "Recently Added", alphabetical = "A–Z", rating = "IMDb Rating", year = "Release Year"
}

private struct MacLogoBrowseView: View {
    let catalog: [CWorldMedia]
    let resume: [ContinueWatchingItem]
    let watchedIDs: Set<String>
    let revealed: Bool
    @Binding var filter: MacBrowseFilter
    @Binding var sort: MacBrowseSort
    @Binding var anchor: String?
    let onOpen: (CWorldMedia) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var matches: [CWorldMedia] = []
    @State private var renderedSelection: String?
    @State private var contentVisible = true
    @State private var updatingSelection = false
    @Namespace private var filterSelection

    private var snapshotKey: String {
        filter.rawValue + sort.rawValue + catalog.map { "\($0.id)|\($0.dateAdded ?? "")|\($0.metadata.rating)|\($0.metadata.year)|\($0.title)" }.joined() + watchedIDs.sorted().joined() + resume.map(\.id).joined()
    }
    private func letter(_ media: CWorldMedia) -> String {
        let first = String(media.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).uppercased().prefix(1))
        return first.range(of: "^[A-Z]$", options: .regularExpression) == nil ? "#" : first
    }
    private var letters: [String] { Array(Set(matches.map(letter))).sorted() }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                ForEach(MacBrowseFilter.allCases, id: \.self) { choice in
                    Button {
                        guard filter != choice else { return }
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { filter = choice }
                    } label: {
                        Text(choice.rawValue).font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(filter == choice ? 1 : 0.5))
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background { if filter == choice { Capsule().fill(.white.opacity(0.13)).matchedGeometryEffect(id: "filter", in: filterSelection) } }
                    }.buttonStyle(MacInteractiveButtonStyle(hoverScale: 1, pressedScale: 0.98))
                }
                Spacer(minLength: 8)
                Text("\(matches.count) titles").font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
                Menu {
                    Picker("Sort library", selection: $sort) {
                        ForEach(MacBrowseSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    Label(sort.rawValue, systemImage: "arrow.up.arrow.down")
                        .font(.system(size: 12, weight: .medium)).padding(9)
                }.background(MacPointerView()).help("Sort library")
            }.padding(.top, 8)
            GeometryReader { geometry in
                ScrollViewReader { proxy in
                    HStack(alignment: .top, spacing: 12) {
                        ScrollView(.vertical) {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 20), count: 5), spacing: 24) {
                                ForEach(Array(matches.enumerated()), id: \.element.id) { index, media in
                                    let width = max(80, (geometry.size.width - (sort == .alphabetical ? 40 : 0) - 112) / 5)
                                    MacMobileLogoCard(media: media, onOpen: { onOpen(media) })
                                    .frame(height: width * 1.5 + 56)
                                    .modifier(MacBrowseCardArrival(revealed: revealed, column: index % 5, reduceMotion: reduceMotion))
                                    .id(media.id)
                                }
                            }
                            .scrollTargetLayout()
                            .padding(.horizontal, 16).padding(.top, 24).padding(.bottom, 40)
                        }
                        .scrollClipDisabled(false)
                        .scrollPosition(id: Binding(get: { anchor }, set: { if !updatingSelection, let value = $0 { anchor = value } }), anchor: .top)
                        .id(renderedSelection)
                        .overlay {
                            if matches.isEmpty {
                                ContentUnavailableView("No matching titles", systemImage: "line.3.horizontal.decrease", description: Text("Choose another filter to browse your library."))
                            }
                        }
                        if sort == .alphabetical {
                            ScrollView(.vertical, showsIndicators: false) {
                                VStack(spacing: 3) {
                                    ForEach(letters, id: \.self) { initial in
                                        Button {
                                            guard let target = matches.first(where: { letter($0) == initial }) else { return }
                                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { proxy.scrollTo(target.id, anchor: .top) }
                                        } label: {
                                            Text(initial).font(.system(size: 11, weight: .semibold)).frame(width: 24, height: 20)
                                        }.buttonStyle(MacInteractiveButtonStyle(hoverScale: 1, pressedScale: 0.98)).help("Jump to \(initial)")
                                    }
                                }.padding(.vertical, 8)
                            }.frame(width: 28)
                        }
                    }
                    .opacity(contentVisible ? 1 : 0)
                    .offset(y: contentVisible || reduceMotion ? 0 : 8)
                    .allowsHitTesting(!updatingSelection)
                    .task(id: snapshotKey) {
                        let selection = filter.rawValue + "|" + sort.rawValue
                        let changed = renderedSelection != nil && renderedSelection != selection
                        let saved = changed ? nil : anchor
                        updatingSelection = true
                        if changed && !reduceMotion {
                            withAnimation(.easeOut(duration: 0.14)) { contentVisible = false }
                            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                        }
                        guard !Task.isCancelled else { return }
                        // Swap results while hidden; a new scroll identity starts each filter at the top.
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            if changed { anchor = nil }
                            rebuild()
                            renderedSelection = selection
                        }
                        await Task.yield()
                        guard !Task.isCancelled else { return }
                        if !changed, let saved, matches.contains(where: { $0.id == saved }) {
                            proxy.scrollTo(saved, anchor: .top)
                        }
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) { contentVisible = true }
                        updatingSelection = false
                    }
                }
            }
        }
    }

    private func rebuild() {
        let progressing = Set(resume.map(\.id))
        let filtered = catalog.filter { media in
            switch filter {
            case .all: return true
            case .movies: return media.type == "movie"
            case .shows: return media.type == "show"
            case .unwatched: return !watchedIDs.contains(media.id) && !progressing.contains(media.id)
            case .progress: return progressing.contains(media.id)
            }
        }
        switch sort {
        case .newest: matches = ArchiveCatalogSnapshot(catalog: filtered, sort: .newest).items
        case .alphabetical: matches = filtered.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .rating: matches = ArchiveCatalogSnapshot(catalog: filtered, sort: .highestRated).items
        case .year:
            matches = filtered.sorted {
                let a = Int($0.metadata.year.prefix(4)) ?? 0, b = Int($1.metadata.year.prefix(4)) ?? 0
                return a == b ? $0.title.localizedStandardCompare($1.title) == .orderedAscending : a > b
            }
        }
    }
}

/// Starts after the incoming container is revealed; delays stay short even deep in the catalog.
private struct MacBrowseCardArrival: ViewModifier {
    let revealed: Bool
    let column: Int
    let reduceMotion: Bool
    @State private var arrived = false

    func body(content: Content) -> some View {
        content
            .opacity(arrived || reduceMotion ? 1 : 0)
            .offset(x: arrived || reduceMotion ? 0 : 32)
            .task(id: revealed) {
                guard revealed else { return } // Outgoing cards stay visible for the container’s exit.
                guard !reduceMotion else { arrived = true; return }
                do { try await Task.sleep(for: .milliseconds(column * 35)) } catch { return }
                guard !Task.isCancelled else { return }
                withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.44)) { arrived = true }
            }
    }
}

private struct MacMobileLogoCard: View {
    let media: CWorldMedia
    let onOpen: () -> Void
    @State private var hovering = false
    @State private var shineOffset: CGFloat = -1.25
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 6) {
                    CatalogImage(url: media.artwork.poster ?? media.artwork.card, showsBorder: false,
                                 maxPixelSize: 900)
                        .frame(width: geometry.size.width, height: max(20, geometry.size.height - 52))
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .overlay {
                            GeometryReader { proxy in
                                LinearGradient(colors: [.clear, .white.opacity(0.28), .clear], startPoint: .top, endPoint: .bottom)
                                    .frame(width: max(70, proxy.size.width * 0.22), height: proxy.size.height * 1.5)
                                    .rotationEffect(.degrees(18))
                                    .offset(x: shineOffset * proxy.size.width)
                                    .blendMode(.screen)
                                    .opacity(hovering && !reduceMotion ? 1 : 0)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .allowsHitTesting(false)
                        }
                        .shadow(color: .black.opacity(hovering ? 0.35 : 0.22), radius: hovering ? 16 : 10, y: 8)
                    HStack(spacing: 5) {
                        Text("IMDb").font(.system(size: 9, weight: .black))
                            .foregroundStyle(.black).padding(.horizontal, 4).padding(.vertical, 2)
                            .background(Color.yellow.opacity(0.9), in: RoundedRectangle(cornerRadius: 3))
                        Text(media.metadata.rating.isEmpty ? "—" : media.metadata.rating)
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                    }
                    Text(media.title).font(.custom(CWorldFonts.poppins(.semibold), size: 13))
                        .tracking(0.1)
                        .foregroundStyle(.white.opacity(0.95)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .contentShape(Rectangle())
            }
            .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1, pressedScale: 0.99))
            .offset(y: hovering && !reduceMotion ? -3 : 0)
            .onHover { value in
                hovering = value
                guard !reduceMotion else { return }
                if value {
                    shineOffset = -1.25
                    withAnimation(.easeInOut(duration: 0.72)) { shineOffset = 1.25 }
                } else { shineOffset = -1.25 }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: hovering)
            .accessibilityLabel("\(media.title), IMDb \(media.metadata.rating)")
            .accessibilityHint("Open title page")
        }
    }
}

struct MacArtworkCard: View {
    let media: CWorldMedia
    let expanded: Bool
    let dimmed: Bool
    let onSelect: () -> Void
    let onOpen: () -> Void
    @State private var hovering = false
    @State private var shineOffset: CGFloat = -1.25
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { geometry in
            Button(action: onSelect) {
                CatalogImage(url: media.artwork.card ?? media.artwork.poster, showsBorder: false,
                             maxPixelSize: Int(min(1600, max(640, geometry.size.width * 2))))
                    .frame(width: geometry.size.width, height: geometry.size.height).clipped()
            }
            .buttonStyle(MacInteractiveButtonStyle(hoverScale: 1, pressedScale: expanded ? 1 : 0.99))
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .overlay {
                GeometryReader { proxy in
                    LinearGradient(colors: [.clear, .white.opacity(0.28), .clear],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(width: max(70, proxy.size.width * 0.22), height: proxy.size.height * 1.5)
                        .rotationEffect(.degrees(18))
                        .offset(x: shineOffset * proxy.size.width)
                        .blendMode(.screen)
                        .opacity(hovering && !dimmed && !reduceMotion ? 1 : 0)
                        .allowsHitTesting(false)
                }
                .clipShape(RoundedRectangle(cornerRadius: 20))
            }
            .opacity(dimmed ? 0.42 : 1)
            .offset(y: hovering && !reduceMotion && !expanded && !dimmed ? -4 : 0)
            .shadow(color: .black.opacity(expanded ? 0.32 : hovering ? 0.28 : 0), radius: expanded ? 26 : 15, y: expanded ? 24 : 14)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: hovering)
            .onHover { isHovering in
                hovering = isHovering
                guard !reduceMotion else { return }
                if isHovering {
                    shineOffset = -1.25
                    withAnimation(.easeInOut(duration: 0.72)) { shineOffset = 1.25 }
                } else {
                    shineOffset = -1.25
                }
            }
            .allowsHitTesting(!dimmed)
            .contextMenu { Button("Open title", action: onOpen) }
            .accessibilityLabel(media.title)
            .accessibilityHint(expanded ? "Open title page" : "Show title details")
        }
    }
}

struct MacDesktopBackground: View {
    let palette: String
    static let palettes = ["Sky", "Midnight", "Rose", "Forest", "Violet"]
    var colors: [Color] {
        switch palette {
        case "Midnight": [.black, Color(red: 0.10, green: 0.18, blue: 0.25)]
        case "Rose": [Color(red: 0.50, green: 0.22, blue: 0.32), Color(red: 0.95, green: 0.75, blue: 0.66)]
        case "Forest": [Color(red: 0.07, green: 0.24, blue: 0.22), Color(red: 0.6, green: 0.78, blue: 0.58)]
        case "Violet": [Color(red: 0.26, green: 0.15, blue: 0.46), Color(red: 0.66, green: 0.68, blue: 0.96)]
        default: [Color(red: 0.68, green: 0.85, blue: 0.9), .white]
        }
    }
    var body: some View { AngularGradient(colors: colors + colors.reversed(), center: .bottom, startAngle: .degrees(180), endAngle: .degrees(540)).ignoresSafeArea() }
}

extension View {
    func macPanel() -> some View {
        background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.1)) }
    }
}
#endif
