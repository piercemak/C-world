sub init()
    m.catalogGrid = m.top.findNode("catalogGrid")
    m.libraryInfo = m.top.findNode("libraryInfo")
    m.libraryEntrance = m.top.findNode("libraryEntrance")
    m.artworkMap = ParseJson(ReadAsciiFile("pkg:/images/card-map.json"))
    if m.artworkMap = invalid then m.artworkMap = {}
    m.catalogGrid.observeField("itemFocused", "onCatalogFocusChanged")
    m.catalogGrid.observeField("pageRequested", "onLibraryPageRequested")
    m.catalogGrid.observeField("visible", "onLibraryVisibilityChanged")
    m.catalogTask = m.top.findNode("catalogTask")
    m.catalogErrorView = m.top.findNode("catalogErrorView")
    m.top.findNode("catalogRetry").observeField("buttonSelected", "loadCatalogAndProgress")
    m.playbackTask = m.top.findNode("playbackTask")
    m.loginView = m.top.findNode("loginView")
    m.usernameInput = m.top.findNode("usernameInput")
    m.passwordInput = m.top.findNode("passwordInput")
    m.loginButton = m.top.findNode("loginButton")
    m.loginStatus = m.top.findNode("loginStatus")
    m.profileView = m.top.findNode("profileView")
    m.profileList = m.top.findNode("profileList")
    m.profileStatus = m.top.findNode("profileStatus")
    m.loginTask = m.top.findNode("loginTask")
    m.deviceLoginView = m.top.findNode("deviceLoginView")
    m.deviceQr = m.top.findNode("deviceQr")
    m.deviceCode = m.top.findNode("deviceCode")
    m.deviceUrl = m.top.findNode("deviceUrl")
    m.deviceStatus = m.top.findNode("deviceStatus")
    m.useRemoteLoginButton = m.top.findNode("useRemoteLoginButton")
    m.refreshDeviceButton = m.top.findNode("refreshDeviceButton")
    m.deviceTask = m.top.findNode("deviceTask")
    m.devicePollTimer = m.top.findNode("devicePollTimer")
    m.profileTask = m.top.findNode("profileTask")
    m.progressTask = m.top.findNode("progressTask")
    m.historyTask = m.top.findNode("historyTask")
    m.detailView = m.top.findNode("detailView")
    m.detailPoster = m.top.findNode("detailPoster")
    m.detailTitle = m.top.findNode("detailTitle")
    m.detailMeta = m.top.findNode("detailMeta")
    m.detailDescription = m.top.findNode("detailDescription")
    m.detailStatus = m.top.findNode("detailStatus")
    m.episodeList = m.top.findNode("episodeList")
    m.seasonButton = m.top.findNode("seasonButton")
    m.seasonButton.observeField("buttonSelected", "onSeasonSelected")
    m.episodeList.observeField("itemFocused", "onEpisodeFocused")
    m.seasonView = m.top.findNode("seasonView")
    m.seasonList = m.top.findNode("seasonList")
    m.seasonList.observeField("itemSelected", "onSeasonChoice")
    m.browseButton = m.top.findNode("browseButton")
    m.browseButton.observeField("buttonSelected", "onBrowseSelected")
    m.pages = m.top.findNode("pages")
    m.pageKeys = []
    for i = 0 to 6
        pageKey = m.pages.createChild("GlassButton")
        pageKey.width = 98
        pageKey.height = 34
        pageKey.observeField("buttonSelected", "onPageChosen")
        m.pageKeys.push(pageKey)
    end for
    m.pageStart = 0
    m.posterMode = false
    m.browseDialog = invalid
    m.searchDialog = invalid
    m.seasonIndex = 0
    m.seasonDialog = invalid
    m.detailArtwork = ParseJson(ReadAsciiFile("pkg:/images/detail-map.json"))
    if m.detailArtwork = invalid then m.detailArtwork = {}
    m.moviePlayButton = m.top.findNode("moviePlayButton")
    m.top.findNode("detailContinue").observeField("buttonSelected", "onDetailContinue")
    m.allTitlesButton = m.top.findNode("allTitlesButton")
    m.continueButton = m.top.findNode("continueButton")
    m.moviesButton = m.top.findNode("moviesButton")
    m.showsButton = m.top.findNode("showsButton")
    m.searchButton = m.top.findNode("searchButton")
    m.moviesButton.observeField("buttonSelected", "showMovies")
    m.showsButton.observeField("buttonSelected", "showShows")
    m.searchButton.observeField("buttonSelected", "openSearch")
    m.header = [m.allTitlesButton, m.moviesButton, m.showsButton, m.searchButton, m.browseButton]
    m.video = m.top.findNode("video")
    m.playerOverlay = m.top.findNode("playerOverlay")
    m.playerOverlay.video = m.video
    m.playerOverlay.observeField("action", "onPlayerAction")
    m.progressQueue = []
    m.forceStart = false
    m.playbackTransition = false
    m.retryPosition = invalid
    m.status = m.top.findNode("status")
    m.view = "boot"
    m.catalogItems = []
    m.activeItems = []
    m.continueSelections = []
    m.gridMode = "all"
    m.episodeItems = []
    m.profiles = []
    m.progressByKey = {}
    m.pauseOnStart = false
    m.reloading = false
    m.quality = "auto"
    m.qualities = {}
    m.selectedItem = invalid
    m.profileId = ""
    m.apiBase = ""
    m.authToken = ""
    m.catalogLoaded = false
    m.progressLoaded = false
    m.progressSyncBusy = false
    m.pendingFinalProgress = false
    m.lastProgressPosition = 0
    m.resumePosition = 0
    m.usernameValue = ""
    m.passwordValue = ""
    m.loginField = ""
    m.loginKeyboard = invalid
    m.devicePollToken = ""
    m.devicePollBusy = false
    m.playbackSubtitleUrls = []
    m.playbackBusy = false
    m.playbackRef = { mediaId: "", season: 0, episode: 0 }

    m.catalogTask.observeField("resultJson", "onCatalogLoaded")
    m.catalogTask.observeField("errorMessage", "onCatalogError")
    m.playbackTask.observeField("resultJson", "onPlaybackReady")
    m.playbackTask.observeField("errorMessage", "onPlaybackError")
    m.loginTask.observeField("resultJson", "onLoginReady")
    m.loginTask.observeField("errorMessage", "onLoginError")
    m.deviceTask.observeField("resultJson", "onDeviceLoginReady")
    m.deviceTask.observeField("errorMessage", "onDeviceLoginError")
    m.profileTask.observeField("resultJson", "onProfilesLoaded")
    m.profileTask.observeField("errorMessage", "onProfilesError")
    m.progressTask.observeField("resultJson", "onProgressResult")
    m.progressTask.observeField("errorMessage", "onProgressError")
    m.historyTask.observeField("errorMessage", "onHistoryError")
    m.catalogGrid.observeField("itemSelected", "onCatalogItemSelected")
    m.episodeList.observeField("itemSelected", "onEpisodeSelected")
    m.moviePlayButton.observeField("buttonSelected", "onMoviePlaySelected")
    m.allTitlesButton.observeField("buttonSelected", "onAllTitlesSelected")
    m.continueButton.observeField("buttonSelected", "onContinueSelected")
    m.continueButton.observeField("focusedChild", "onRecentFocus")
    m.usernameInput.observeField("buttonSelected", "onUsernameSelected")
    m.passwordInput.observeField("buttonSelected", "onPasswordSelected")
    m.loginButton.observeField("buttonSelected", "onLoginSelected")
    m.useRemoteLoginButton.observeField("buttonSelected", "onUseRemoteLoginSelected")
    m.refreshDeviceButton.observeField("buttonSelected", "onRefreshDeviceSelected")
    m.profileList.observeField("itemSelected", "onProfileSelected")
    m.progressClock = m.top.findNode("progressClock")
    m.progressClock.observeField("fire", "onVideoPositionChanged")
    m.video.observeField("state", "onVideoStateChanged")
    m.devicePollTimer.observeField("fire", "onDevicePollTimerFired")
    onLibraryVisibilityChanged()
    m.top.setFocus(true)
end sub

sub onConfigChanged()
    config = m.top.config
    if config = invalid
        return
    end if

    m.apiBase = config.apiBase
    m.accountStore = CreateObject("roRegistrySection", "SeedSpaceAccount")
    m.sessionSaved = true
    m.authToken = config.authToken
    if m.authToken = "" then m.authToken = readSession(m.accountStore, m.apiBase)
    if m.authToken = ""
        startDeviceLogin("Scan the QR code with your phone to sign in.")
    else
        requestProfiles()
    end if
end sub

sub showLogin(message as String)
    m.devicePollTimer.control = "stop"
    m.deviceLoginView.visible = false
    m.view = "login"
    m.deviceLoginView.visible = false
    m.devicePollTimer.control = "stop"
    m.devicePollToken = ""
    m.devicePollBusy = false
    m.catalogGrid.visible = false
    m.libraryInfo.visible = false
    m.status.visible = false
    m.detailView.visible = false
    m.profileView.visible = false
    m.video.visible = false
    m.loginView.visible = true
    m.usernameInput.text = loginFieldText(m.usernameValue, "Username")
    m.passwordInput.text = loginFieldText(m.passwordValue, "Password")
    m.loginStatus.text = message
    m.usernameInput.setFocus(true)
end sub

sub startDeviceLogin(message as String)
    m.view = "deviceLogin"
    m.catalogGrid.visible = false
    m.libraryInfo.visible = false
    m.status.visible = false
    m.detailView.visible = false
    m.profileView.visible = false
    m.loginView.visible = false
    m.video.visible = false
    m.deviceLoginView.visible = true
    m.deviceCode.text = "Creating a sign-in code..."
    m.deviceUrl.text = ""
    m.deviceStatus.text = message
    m.deviceQr.uri = ""
    m.devicePollToken = ""
    m.devicePollBusy = false
    m.devicePollTimer.control = "stop"
    m.deviceTask.apiBase = m.apiBase
    m.deviceTask.operation = "START"
    m.deviceTask.pollToken = ""
    m.deviceTask.errorMessage = ""
    m.deviceTask.resultJson = ""
    m.deviceTask.control = "STOP"
    m.deviceTask.control = "RUN"
    m.refreshDeviceButton.setFocus(true)
end sub

sub onDeviceLoginReady()
    if m.view <> "deviceLogin" then return
    if m.deviceTask.resultJson = ""
        return
    end if
    payload = ParseJson(m.deviceTask.resultJson)
    if payload = invalid
        m.devicePollBusy = false
        m.deviceStatus.text = "The sign-in response was not valid. Select New QR code to try again."
        return
    end if

    if m.deviceTask.operation = "START"
        if payload.pollToken = invalid or payload.pollToken = ""
            m.deviceStatus.text = "A sign-in code could not be created. Select New QR code to try again."
            return
        end if
        m.devicePollToken = payload.pollToken
        if payload.deviceCode <> invalid
            m.deviceCode.text = "Code: " + payload.deviceCode
        end if
        if payload.verificationUrl <> invalid
            m.deviceUrl.text = payload.verificationUrl
        end if
        if payload.qrUrl <> invalid
            m.deviceQr.uri = payload.qrUrl
        end if
        m.deviceStatus.text = "On your phone: sign in, then select Approve. Waiting for approval..."
        m.devicePollBusy = false
        m.devicePollTimer.control = "start"
        return
    end if

    if payload.status = "pending"
        m.devicePollBusy = false
        m.deviceStatus.text = "On your phone: sign in, then select Approve. Waiting for approval..."
        return
    end if

    if payload.token = invalid or payload.token = ""
        m.devicePollBusy = false
        m.deviceStatus.text = "Approval was incomplete. Select New QR code to try again."
        return
    end if

    m.devicePollTimer.control = "stop"
    m.devicePollBusy = false
    m.devicePollToken = ""
    rememberLogin(payload.token)
    m.deviceStatus.text = "Connected. Loading profiles..."
    requestProfiles()
end sub

sub onDeviceLoginError()
    if m.deviceTask.errorMessage = "" then return
    if m.view <> "deviceLogin" then return
    m.devicePollBusy = false
    pollError = m.deviceTask.errorMessage
    transientError = instr(1, pollError, "timed out") > 0 or instr(1, pollError, "could not start") > 0 or instr(1, pollError, "HTTP 5") > 0
    isTransientPollError = m.deviceTask.operation = "POLL" and transientError
    if isTransientPollError
        m.deviceStatus.text = "Connection interrupted. Retrying approval check..."
    else
        m.devicePollTimer.control = "stop"
        m.deviceStatus.text = m.deviceTask.errorMessage
    end if
end sub

sub onDevicePollTimerFired()
    if m.view <> "deviceLogin" or m.devicePollToken = "" or m.devicePollBusy
        return
    end if

    m.devicePollBusy = true
    m.deviceTask.apiBase = m.apiBase
    m.deviceTask.operation = "POLL"
    m.deviceTask.pollToken = m.devicePollToken
    m.deviceTask.errorMessage = ""
    m.deviceTask.resultJson = ""
    ' Force a new Task run after the previous asynchronous request completes.
    m.deviceTask.control = "STOP"
    m.deviceTask.control = "RUN"
end sub

sub onUseRemoteLoginSelected()
    if m.view = "deviceLogin"
        showLogin("Use the Roku remote to sign in to CWorld.")
    end if
end sub

sub onRefreshDeviceSelected()
    if m.view = "deviceLogin"
        startDeviceLogin("Creating a new sign-in code...")
    end if
end sub

function loginFieldText(value as String, placeholder as String) as String
    if value = ""
        return placeholder
    end if
    return value
end function

sub onUsernameSelected()
    if m.view = "login"
        openLoginKeyboard("username")
    end if
end sub

sub onPasswordSelected()
    if m.view = "login"
        openLoginKeyboard("password")
    end if
end sub

sub openLoginKeyboard(field as String)
    m.loginField = field
    m.loginKeyboard = CreateObject("roSGNode", "KeyboardDialog")
    if field = "password"
        m.loginKeyboard.title = "Enter your password"
        m.loginKeyboard.text = m.passwordValue
        m.loginKeyboard.keyboard.textEditBox.secureMode = true
    else
        m.loginKeyboard.title = "Enter your username"
        m.loginKeyboard.text = m.usernameValue
        m.loginKeyboard.keyboard.textEditBox.secureMode = false
    end if
    m.loginKeyboard.buttons = ["OK", "Cancel"]
    m.loginKeyboard.observeField("buttonSelected", "onLoginKeyboardSelected")
    m.top.dialog = m.loginKeyboard
end sub

sub onLoginKeyboardSelected()
    if m.loginKeyboard = invalid
        return
    end if

    if m.loginKeyboard.buttonSelected = 0
        if m.loginField = "password"
            m.passwordValue = m.loginKeyboard.text
            m.passwordInput.text = loginFieldText(m.passwordValue, "Password")
            m.loginButton.setFocus(true)
        else
            m.usernameValue = m.loginKeyboard.text
            m.usernameInput.text = loginFieldText(m.usernameValue, "Username")
            m.passwordInput.setFocus(true)
        end if
    else
        if m.loginField = "password"
            m.passwordInput.setFocus(true)
        else
            m.usernameInput.setFocus(true)
        end if
    end if

    m.top.dialog = invalid
    m.loginKeyboard = invalid
    m.loginField = ""
end sub

sub onLoginSelected()
    if m.view <> "login"
        return
    end if

    if m.usernameValue = "" or m.passwordValue = ""
        m.loginStatus.text = "Enter a username and password."
        if m.usernameValue = ""
            m.usernameInput.setFocus(true)
        else
            m.passwordInput.setFocus(true)
        end if
        return
    end if

    m.loginStatus.text = "Signing in..."
    m.loginTask.apiBase = m.apiBase
    m.loginTask.username = m.usernameValue
    m.loginTask.password = m.passwordValue
    m.loginTask.errorMessage = ""
    m.loginTask.resultJson = ""
    m.loginTask.control = "RUN"
end sub

sub onLoginReady()
    if m.view <> "login" or m.loginTask.resultJson = "" then return
    payload = ParseJson(m.loginTask.resultJson)
    if payload = invalid
        m.loginStatus.text = "Login response was not valid."
        return
    end if
    if payload.token = invalid or payload.token = ""
        m.loginStatus.text = "Login response was not valid."
        return
    end if

    rememberLogin(payload.token)
    m.passwordValue = ""
    m.passwordInput.text = "Password"
    requestProfiles()
end sub

sub onLoginError()
    if m.loginTask.errorMessage <> ""
        m.loginStatus.text = m.loginTask.errorMessage
    end if
end sub

sub requestProfiles(allowReturn = false as Boolean)
    m.allowProfileReturn = allowReturn
    m.devicePollTimer.control = "stop"
    m.devicePollBusy = false
    m.deviceLoginView.visible = false
    m.view = "profiles"
    m.top.setFocus(true)
    m.profileList.content = CreateObject("roSGNode", "ContentNode")
    m.loginView.visible = false
    m.profileView.visible = true
    m.catalogGrid.visible = false
    m.libraryInfo.visible = false
    m.status.visible = false
    m.detailView.visible = false
    m.profileRetry = false
    m.profileStatus.text = "Loading profiles..."
    m.profileTask.responseCode = 0
    m.profileTask.apiBase = m.apiBase
    m.profileTask.authToken = m.authToken
    m.profileTask.errorMessage = ""
    m.profileTask.resultJson = ""
    m.profileTask.control = "RUN"
end sub

sub onProfilesLoaded()
    if m.view <> "profiles" then return
    if m.profileTask.resultJson = "" then return
    payload = ParseJson(m.profileTask.resultJson)
    if type(payload) <> "roArray"
        m.profileRetry = true
        m.profileStatus.text = "Invalid response. OK to retry   ·   * to sign out"
        return
    end if
    if payload.Count() = 0
        m.profileRetry = true
        m.profileStatus.text = "No profiles found. OK to retry   ·   * to sign out"
        return
    end if

    m.profiles = payload
    content = CreateObject("roSGNode", "ContentNode")
    selected = 0
    for i = 0 to payload.Count() - 1
        profile = payload[i]
        row = content.createChild("ContentNode")
        row.title = profile.name
        row.HDPosterUrl = profilePhoto(profile)
        if profile.id.toStr() = m.profileId then selected = i
    end for
    columns = payload.Count()
    if columns > 4 then columns = 4
    m.profileList.numColumns = columns
    m.profileList.translation = [640 - columns * 135, 228]
    m.profileList.content = content
    m.profileList.jumpToItem = selected
    m.profileStatus.text = "Press OK to enter your library"
    if payload.Count() > 4 then m.profileStatus.text = "Up and Down for more profiles   ·   OK to select"
    if not m.sessionSaved then m.profileStatus.text = "Login could not be saved. OK to continue"
    m.profileStatus.text = m.profileStatus.text + "   ·   * to sign out"
    m.profileList.setFocus(true)
    m.top.findNode("profilesIn").control = "start"
end sub

function profilePhoto(profile as Object) as String
    url = profile.avatar_url
    if url = invalid then return ""
    if Left(url,2) = "//" then return "https:" + url
    if Left(url,1) = "/" then return m.apiBase + url
    return url
end function

sub setLoading(active as Boolean)
    m.top.findNode("loadingView").visible = active
    pulse = m.top.findNode("loadingPulse")
    if active
        m.top.setFocus(true)
        m.top.findNode("loadingText").text = "Opening your library…"
        pulse.control = "start"
    else
        pulse.control = "stop"
    end if
end sub

sub rememberLogin(token as String)
    m.authToken = token
    m.sessionSaved = storeSession(m.accountStore, m.apiBase, token)
    m.loginTask.password = ""
    m.loginTask.resultJson = ""
    m.deviceTask.resultJson = ""
    m.deviceTask.pollToken = ""
end sub

sub onProfilesError()
    if m.view <> "profiles" or m.profileTask.errorMessage = "" then return
    if m.profileTask.responseCode = 401
        endLocalSession("Session expired. Scan to sign in again.")
        return
    end if
    m.profileRetry = true
    m.profileStatus.text = "Could not load profiles. OK to retry   ·   * to sign out"
end sub

sub confirmSignOut()
    m.signOutDialog = CreateObject("roSGNode", "Dialog")
    m.signOutDialog.title = "Sign out on this Roku?"
    m.signOutDialog.buttons = ["Cancel", "Sign out"]
    m.signOutDialog.observeField("buttonSelected", "onSignOutChoice")
    m.top.dialog = m.signOutDialog
end sub

sub onSignOutChoice()
    if m.signOutDialog = invalid then return
    signOut = m.signOutDialog.buttonSelected = 1
    m.top.dialog = invalid
    m.signOutDialog = invalid
    if signOut and m.view = "profiles" then endLocalSession("Signed out. Scan to sign in.")
end sub

sub endLocalSession(message as String)
    if not forgetSession(m.accountStore)
        m.profileStatus.text = "Could not clear saved login. Press * to retry."
        return
    end if
    m.authToken = ""
    m.usernameValue = ""
    m.passwordValue = ""
    m.profileId = ""
    m.profiles = []
    m.profileList.content = CreateObject("roSGNode", "ContentNode")
    m.top.findNode("profileAvatar").uri = ""
    m.top.findNode("profileName").text = ""
    m.catalogLoaded = false
    m.allowProfileReturn = false
    m.progressByKey = {}
    m.progressQueue = []
    m.selectedItem = invalid
    for each worker in [m.profileTask, m.catalogTask, m.progressTask, m.historyTask, m.playbackTask]
        worker.authToken = ""
    end for
    startDeviceLogin(message)
end sub

sub onProfileSelected()
    if m.view <> "profiles"
        return
    end if

    index = m.profileList.itemSelected
    if index < 0 or index >= m.profiles.Count()
        return
    end if

    m.profileId = m.profiles[index].id.ToStr()
    m.top.findNode("profileName").text = m.profiles[index].name
    m.top.findNode("avatarInitial").text = UCase(Left(m.profiles[index].name, 1))
    m.top.findNode("profileAvatar").uri = profilePhoto(m.profiles[index])
    loadCatalogAndProgress()
end sub

sub loadCatalogAndProgress()
    m.catalogErrorView.visible = false
    m.view = "loading"
    setLoading(true)
    m.profileView.visible = false
    m.catalogGrid.visible = false
    m.libraryInfo.visible = false
    m.status.visible = true
    m.status.text = "Loading library…"
    m.catalogLoaded = false
    m.progressLoaded = false
    m.progressByKey = {}

    m.catalogTask.apiBase = m.apiBase
    m.catalogTask.authToken = m.authToken
    m.catalogTask.errorMessage = ""
    m.catalogTask.resultJson = ""
    m.catalogTask.control = "RUN"

    m.progressSyncBusy = true
    m.progressTask.apiBase = m.apiBase
    m.progressTask.authToken = m.authToken
    m.progressTask.profileId = m.profileId
    m.progressTask.method = "GET"
    m.progressTask.bodyJson = ""
    m.progressTask.errorMessage = ""
    m.progressTask.resultJson = ""
    m.progressOperation = "GET"
    m.progressTask.control = "RUN"
end sub


' Match MacDesktopCatalog.ordered before slicing pages or filtering titles.
function desktopOrder(items as Object, reference as Dynamic) as Object
    if type(reference) <> "roArray" then return items
    punctuation = CreateObject("roRegex", "[^a-z0-9]", "i")
    buckets = {}
    keys = []
    for each id in reference
        key = LCase(punctuation.replaceAll(id, ""))
        if not buckets.doesExist(key)
            keys.push(key)
            buckets[key] = []
        end if
    end for
    extra = []
    for each item in items
        key = LCase(punctuation.replaceAll(item.id, ""))
        if buckets.doesExist(key)
            buckets[key].push(item)
        else
            extra.push(item)
        end if
    end for
    ordered = []
    for each key in keys
        ordered.append(buckets[key])
    end for
    ordered.append(extra)
    return ordered
end function

sub onCatalogLoaded()
    if m.view <> "loading" then return
    raw = m.catalogTask.resultJson
    ' alwaysNotify also fires when the request resets its output field.
    if raw = "" then return
    payload = ParseJson(raw)
    validItems = false
    if type(payload) = "roArray"
        m.catalogItems = payload
        validItems = true
    else if type(payload) = "roAssociativeArray"
        if type(payload.items) = "roArray"
            m.catalogItems = payload.items
            validItems = true
        end if
    end if
    if not validItems
        print "[Roku catalog] Invalid response; bytes="; Len(raw)
        showCatalogFailure("The server returned an unexpected catalog format. Please try again.")
        return
    end if
    reference = ParseJson(ReadAsciiFile("pkg:/images/library-order.json"))
    m.newMedia = ParseJson(ReadAsciiFile("pkg:/images/new-media.json"))
    feed = invalid
    if m.catalogTask.libraryJson <> "" then feed = ParseJson(m.catalogTask.libraryJson)
    if not validLibraryFeed(feed) then feed = {}
    if feed.order <> invalid then reference = feed.order
    if feed.newMedia <> invalid then m.newMedia = feed.newMedia
    m.liveCards = libraryImages(feed.cards, "png")
    m.liveDetails = libraryImages(feed.details, "jpg")
    m.catalogItems = desktopOrder(m.catalogItems, reference)
    print "[Roku catalog] Loaded titles="; m.catalogItems.Count()
    m.catalogLoaded = true
    maybeShowCatalog()
end sub

sub showCatalogFailure(message as String)
    m.catalogLoaded = false
    setLoading(false)
    m.view = "catalogError"
    m.status.text = "Library unavailable"
    m.catalogErrorView.visible = true
    m.top.findNode("catalogErrorText").text = message
    m.top.findNode("catalogRetry").setFocus(true)
end sub

sub onCatalogError()
    if m.view <> "loading" then return
    if m.catalogTask.errorMessage = "" then return
    print "[Roku catalog] "; m.catalogTask.errorMessage
    showCatalogFailure(m.catalogTask.errorMessage)
end sub

sub onProgressResult()
    if m.progressTask.resultJson = "" then return
    m.progressSyncBusy = false
    if m.progressOperation = "GET"
        payload = ParseJson(m.progressTask.resultJson)
        if type(payload) = "roArray"
            for each item in payload
                key = progressKey(item.show_id, item.season, item.episode)
                m.progressByKey[key] = item
            end for
        end if
        m.progressLoaded = true
        refreshProgressPresentation()
        return
    end if

    if m.sentProgress <> invalid
        body = m.sentProgress
        key = progressKey(body.show_id, body.season, body.episode)
        now = CreateObject("roDateTime")
        body.updated_at = now.ToISOString()
        m.progressByKey[key] = body
    end if
    flushProgressQueue()
end sub

sub onProgressError()
    if m.progressTask.errorMessage = "" then return
    m.progressSyncBusy = false
    if m.progressOperation = "GET"
        m.progressLoaded = true
        refreshProgressPresentation()
        return
    end if

    flushProgressQueue()
end sub

sub onHistoryError()
    if m.historyTask.errorMessage <> "" and m.view = "detail"
        m.detailStatus.text = "Playback started, but watch history could not sync."
    end if
end sub

sub maybeShowCatalog()
    if not m.catalogLoaded or m.view <> "loading"
        return
    end if

    setLoading(false)
    m.view = "catalog"
    m.status.visible = true
    m.loginView.visible = false
    m.profileView.visible = false
    m.catalogGrid.visible = true
    m.libraryInfo.visible = true
    buildContinueSelections()
    showAllTitles()
    focusLibrary()
end sub

sub onAllTitlesSelected()
    if m.view = "catalog"
        showAllTitles()
        focusLibrary()
    end if
end sub

sub onContinueSelected()
    if m.view = "catalog"
        showContinueWatching()
        focusLibrary()
    end if
end sub

sub showAllTitles()
    m.gridMode = "all"
    m.activeItems = m.catalogItems
    m.status.text = m.catalogItems.Count().ToStr() + " titles"
    if not m.progressLoaded then m.status.text = m.status.text + " · Syncing progress..."
    setCatalogGridContent(m.catalogItems, invalid)
end sub

sub showContinueWatching()
    m.gridMode = "continue"
    if m.continueSelections.Count() = 0
        m.activeItems = []
        m.status.text = "Nothing to resume"
        if not m.progressLoaded then m.status.text = "Loading Continue Watching..."
        setCatalogGridContent([], invalid)
        return
    end if

    m.activeItems = []
    for each selection in m.continueSelections
        m.activeItems.Push(selection.item)
    end for
    m.status.text = "Continue Watching"
    setCatalogGridContent(m.activeItems, m.continueSelections)
end sub

function validLibraryFeed(feed as Dynamic) as Boolean
    if type(feed) <> "roAssociativeArray" then return false
    if feed.version <> 1 then return false
    if type(feed.order) <> "roArray" or type(feed.newMedia) <> "roArray" then return false
    if feed.order.count() = 0 then return false
    for each slug in feed.order
        if type(slug) <> "roString" and type(slug) <> "String" then return false
    end for
    for each entry in feed.newMedia
        if type(entry) <> "roAssociativeArray" then return false
        if type(entry.id) <> "roString" and type(entry.id) <> "String" then return false
    end for
    return true
end function

function libraryImages(files as Dynamic, extension as String) as Object
    urls = {}
    if type(files) <> "roAssociativeArray" then return urls
    pattern = CreateObject("roRegex", "^[a-f0-9]{24}[.]" + extension + "$", "")
    for each slug in files
        value = files[slug]
        if type(value) = "roString" or type(value) = "String"
            if pattern.isMatch(value) then urls[slug] = "https://cearaworld.com/roku/" + value
        end if
    end for
    return urls
end function

function newestTitles(items as Object, entries as Dynamic) as Object
    result = []
    if type(entries) <> "roArray" then return result
    punctuation = CreateObject("roRegex", "[^a-z0-9]", "i")
    available = {}
    for each item in items
        key = LCase(punctuation.replaceAll(item.id, ""))
        if not available.doesExist(key) then available[key] = item
    end for
    for each entry in entries
        key = LCase(punctuation.replaceAll(entry.id, ""))
        if available.doesExist(key)
            result.push(available[key])
            available.delete(key)
            if result.count() = 10 then exit for
        end if
    end for
    return result
end function

function catalogPoster(item as Object) as String
    if item.artwork = invalid then return ""
    url = item.artwork.poster
    if url = invalid then return ""
    if instr(1,LCase(url),".svg") > 0 then return ""
    return url
end function

function cardFallback(item as Object) as String
    if m.artworkMap[item.id] <> invalid then return m.artworkMap[item.id]
    return catalogPoster(item)
end function

function cardUrl(item as Object) as String
    if m.posterMode and catalogPoster(item) <> "" then return catalogPoster(item)
    if m.liveCards[item.id] <> invalid then return m.liveCards[item.id]
    return cardFallback(item)
end function

sub setCatalogGridContent(items as Object, selections as Object)
    content = CreateObject("roSGNode", "ContentNode")
    for index = 0 to items.Count() - 1
        item = items[index]
        tile = content.CreateChild("ContentNode")
        tile.id = item.id
        tile.addFields({posterMode: m.posterMode, isRecent: selections <> invalid})
        if selections <> invalid
            recent = selections[index]
            tile.title = recent.label
            tile.HDPosterUrl = placeholderUrl(item, recent.season, recent.episode)
            tile.addFields({progressFraction: progressFraction(item.id, recent.season, recent.episode), fallbackUrl: detailCover(item)})
            tile.description = "Movie"
            if item.type <> "movie"
                tile.description = "S" + paddedNumber(recent.season) + "E" + paddedNumber(recent.episode)
                if recent.label <> item.title then tile.description = tile.description + " · " + item.title
            end if
        else
            tile.title = item.title
            tile.addFields({fallbackUrl: cardFallback(item)})
            tile.HDPosterUrl = cardUrl(item)
        end if
    end for
    m.gridContent = content
    m.pageStart = 0
    m.top.findNode("librarySlide").keyValue = [[408,170],[310,170]]
    renderLibraryPage()
    m.catalogGrid.jumpToItem = 0
    if items.count() = 0 then onCatalogFocusChanged()
    m.libraryEntrance.control = "stop"
    m.libraryEntrance.control = "start"
end sub

sub onCatalogFocusChanged()
    index = m.pageStart + m.catalogGrid.itemFocused
    if index < 0 then index = 0
    if index >= m.activeItems.Count()
        m.top.findNode("focusedTitle").text = "Nothing here yet"
        m.top.findNode("focusedMeta").text = ""
        m.top.findNode("focusedDescription").text = ""
        emptyMessage = "No matching titles"
        if m.gridMode = "continue"
            emptyMessage = "No titles to continue yet"
            if not m.progressLoaded then emptyMessage = "Loading watch progress…"
        end if
        m.top.findNode("libraryPosition").text = emptyMessage
        for i = 0 to 5
            m.top.findNode("sideTitle" + i.ToStr()).text = ""
        end for
        return
    end if
    item = m.activeItems[index]
    m.top.findNode("focusedTitle").text = m.gridContent.getChild(index).title
    m.top.findNode("focusedMeta").text = buildMetaText(item)
    m.top.findNode("focusedDescription").text = item.description
    for i = 0 to 5
        label = m.top.findNode("sideTitle" + i.ToStr())
        itemIndex = m.pageStart + i
        label.text = ""
        if itemIndex < m.activeItems.Count()
            label.text = m.gridContent.getChild(itemIndex).title
            if m.gridMode <> "continue" and m.activeItems[itemIndex].id = "fmab" then label.text = "Fullmetal Alchemist"
        end if
        label.color = "0x808080FF"
        if itemIndex = index then label.color = "0xFFFFFFFF"
    end for
end sub

function resumeTitle(series as String, ep as Object) as String
    if ep.title <> invalid
        name = ep.title.trim()
        if name <> "" then return name
    end if
    return series
end function

sub buildContinueSelections()
    candidates = []
    byTitle = {}
    for each key in m.progressByKey
        entry = m.progressByKey[key]
        if entry.show_id <> invalid
            if byTitle[entry.show_id] = invalid then byTitle[entry.show_id] = []
            byTitle[entry.show_id].push(entry)
        end if
    end for
    for each item in m.catalogItems
        best = invalid
        records = byTitle[item.id]
        if records = invalid then records = []
        for each progress in records
            if hasResumableProgress(progress)
                stamp = ""
                if progress.updated_at <> invalid then stamp = progress.updated_at
                seasonNumber = 0
                episodeNumber = 0
                displayTitle = item.title
                validEpisode = item.type = "movie"
                if item.type <> "movie"
                    if progress.season <> invalid and progress.episode <> invalid
                        seasonNumber = progress.season
                        episodeNumber = progress.episode
                        for each season in item.seasons
                            if season.number = seasonNumber
                                for each ep in season.episodes
                                    if ep.number = episodeNumber
                                        validEpisode = true
                                        displayTitle = resumeTitle(item.title, ep)
                                        exit for
                                    end if
                                end for
                            end if
                        end for
                    end if
                end if
                if validEpisode
                    candidate = {item:item, season:seasonNumber, episode:episodeNumber, label:displayTitle, stamp:stamp}
                    if best = invalid
                        best = candidate
                    else if stamp > best.stamp
                        best = candidate
                    end if
                end if
            end if
        end for
        if best <> invalid then candidates.Push(best)
    end for
    m.continueSelections = []
    while candidates.Count() > 0 and m.continueSelections.Count() < 10
        newest = 0
        for i = 1 to candidates.Count() - 1
            if candidates[i].stamp > candidates[newest].stamp then newest = i
        end for
        m.continueSelections.Push(candidates[newest])
        candidates.Delete(newest)
    end while
    for i = 0 to 2
        layer = m.top.findNode("recentLayer" + i.toStr())
        layer.visible = i < m.continueSelections.count()
        if layer.visible
            selection = m.continueSelections[i]
            m.top.findNode("recentThumb" + i.toStr()).fallbackUrl = detailCover(selection.item)
            m.top.findNode("recentThumb" + i.toStr()).uri = placeholderUrl(selection.item, selection.season, selection.episode)
        end if
    end for
end sub

sub onRecentFocus()
    motion = m.top.findNode("recentMotion")
    motion.control = "stop"
    targets = [[0,0],[-22,4],[22,4]]
    if m.continueButton.hasFocus() then targets = [[0,-3],[-29,4],[29,4]]
    for i = 0 to 2
        layer = m.top.findNode("recentLayer" + i.toStr())
        m.top.findNode("recentMove" + i.toStr()).keyValue = [layer.translation, targets[i]]
    end for
    motion.control = "start"
end sub

function hasResumableProgress(progress as Object) as Boolean
    currentTime = CDbl(progress.current_time)
    duration = CDbl(progress.duration)
    if currentTime < 5
        return false
    end if
    return duration = 0 or currentTime < duration - 10
end function

sub onCatalogItemSelected()
    if m.view = "catalog"
        if m.gridMode = "continue"
            startContinueSelection()
        else
            openSelectedTitle()
        end if
    end if
end sub

sub startContinueSelection()
    index = m.pageStart + m.catalogGrid.itemSelected
    if index < 0 or index >= m.continueSelections.Count()
        return
    end if

    selection = m.continueSelections[index]
    m.selectedItem = selection.item
    showSelectedDetail()
    if m.selectedItem.type <> "movie"
        for i = 0 to m.selectedItem.seasons.Count() - 1
            if m.selectedItem.seasons[i].number = selection.season then m.seasonIndex = i
        end for
        populateEpisodes(m.selectedItem)
    end if
    requestSelectedPlayback(selection.season, selection.episode)
end sub

sub onEpisodeSelected()
    if m.view <> "detail" or m.selectedItem = invalid
        return
    end if

    index = m.episodeList.itemSelected
    if index >= 0 and index < m.episodeItems.Count()
        episode = m.episodeItems[index]
        requestSelectedPlayback(episode.playbackRef.season, episode.playbackRef.episode)
    end if
end sub

sub onMoviePlaySelected()
    if m.view = "detail" and m.selectedItem <> invalid
        if m.selectedItem.type = "movie"
            requestSelectedPlayback(0, 0)
        else
            index = m.episodeList.itemFocused
            if index < 0 then index = 0
            if index < m.episodeItems.Count()
                ep = m.episodeItems[index]
                requestSelectedPlayback(ep.playbackRef.season, ep.number)
            end if
        end if
    end if
end sub

sub openSelectedTitle()
    index = m.pageStart + m.catalogGrid.itemSelected
    if index < 0 or index >= m.activeItems.Count()
        return
    end if

    m.selectedItem = m.activeItems[index]
    showSelectedDetail()
end sub

sub showSelectedDetail()
    m.view = "detail"
    m.quality = "auto"
    m.catalogGrid.visible = false
    m.libraryInfo.visible = false
    m.status.visible = false
    m.detailView.visible = true
    m.detailStatus.text = ""
    m.seasonIndex = 0
    m.top.findNode("detailBackdrop").fallbackUrl = detailFallback(m.selectedItem)
    m.top.findNode("detailBackdrop").uri = detailCover(m.selectedItem)
    m.detailPoster.fallbackUrl = detailCover(m.selectedItem)
    if m.selectedItem.type <> "movie" then m.detailPoster.uri = m.detailPoster.fallbackUrl
    m.top.findNode("previewTitle").text = m.selectedItem.title
    m.top.findNode("previewMeta").text = "Select an episode"
    m.top.findNode("previewProgress").width = 0
    m.top.findNode("detailEntrance").control = "stop"
    m.top.findNode("detailEntrance").control = "start"
    m.detailTitle.text = m.selectedItem.title
    m.detailDescription.text = m.selectedItem.description
    m.detailMeta.text = buildMetaText(m.selectedItem)
    m.top.findNode("statRuntime").text = m.selectedItem.metadata.duration
    m.top.findNode("statResume").text = "Start"

    m.top.findNode("detailContinue").visible = false
    if m.selectedItem.type <> "movie"
        for each entry in m.continueSelections
            if entry.item.id = m.selectedItem.id then m.top.findNode("detailContinue").visible = true
        end for
    end if
    m.seasonButton.visible = m.selectedItem.type <> "movie"
    if m.selectedItem.type = "movie"
        m.detailPoster.uri = placeholderUrl(m.selectedItem, 0, 0)
        m.top.findNode("previewMeta").text = progressLabel(m.selectedItem.id, 0, 0, m.selectedItem.metadata.duration)
        m.top.findNode("previewProgress").width = 328 * progressFraction(m.selectedItem.id, 0, 0)
        m.moviePlayButton.text = "Play"
        if resumePositionFor(m.selectedItem.id, 0, 0) > 0 then m.moviePlayButton.text = "Resume"
        m.episodeList.visible = false
        m.moviePlayButton.visible = true
        m.moviePlayButton.setFocus(true)
    else
        m.moviePlayButton.visible = true
        m.moviePlayButton.text = "Play"
        m.episodeList.visible = true
        populateEpisodes(m.selectedItem)
        if m.episodeItems.Count() > 0
            m.episodeList.setFocus(true)
        else
            m.seasonButton.setFocus(true)
        end if
    end if
end sub

function buildMetaText(item as Object) as String
    meta = item.metadata
    if meta = invalid
        return item.type
    end if

    parts = []
    if meta.year <> ""
        parts.Push(meta.year)
    end if
    if meta.rating <> ""
        parts.Push("Rating " + meta.rating)
    end if
    if meta.duration <> ""
        parts.Push(meta.duration)
    end if
    if parts.Count() = 0
        parts.Push(item.type)
    end if
    return parts.Join("  |  ")
end function

function progressKey(mediaId as String, season, episode) as String
    seasonPart = "0"
    episodePart = "0"
    if season <> invalid
        seasonPart = season.ToStr()
    end if
    if episode <> invalid
        episodePart = episode.ToStr()
    end if
    return mediaId + ":" + seasonPart + ":" + episodePart
end function

function currentVideoPosition() as Float
    if m.video.position = invalid
        return 0
    end if
    return CDbl(m.video.position)
end function

function currentVideoDuration() as Float
    if m.video.duration = invalid
        return 0
    end if
    return CDbl(m.video.duration)
end function

function resumePositionFor(mediaId as String, season as Integer, episode as Integer) as Float
    key = progressKey(mediaId, season, episode)
    if not m.progressByKey.DoesExist(key)
        return 0
    end if

    item = m.progressByKey[key]
    currentTime = CDbl(item.current_time)
    duration = CDbl(item.duration)
    if currentTime < 5
        return 0
    end if
    if duration > 0 and currentTime >= duration - 10
        return 0
    end if
    return currentTime
end function

sub populateEpisodes(item as Object)
    m.episodeItems = []
    content = CreateObject("roSGNode", "ContentNode")
    if item.seasons.Count() = 0
        m.seasonButton.text = "No episodes yet"
        m.episodeList.content = content
        m.seasonButton.setFocus(true)
        return
    end if
    season = item.seasons[m.seasonIndex]
    m.seasonButton.text = "Season " + season.number.ToStr()
    for each episode in season.episodes
        m.episodeItems.Push(episode)
        row = content.CreateChild("ContentNode")
        row.addFields({fallbackUrl: detailCover(item), progressFraction: progressFraction(item.id, season.number, episode.number)})
        row.addFields({episodeCode: "S" + paddedNumber(season.number) + "E" + paddedNumber(episode.number)})
        row.title = episode.title
        row.description = progressLabel(item.id, season.number, episode.number, episode.duration)
        row.HDPosterUrl = placeholderUrl(item, season.number, episode.number)
    end for
    m.episodeList.content = content
    m.episodeList.jumpToItem = 0
    m.detailStatus.text = season.episodes.Count().ToStr() + " episodes · OK to play · Up to change season"
end sub

function detailCover(item as Object) as String
    if m.liveDetails <> invalid
        if m.liveDetails[item.id] <> invalid then return m.liveDetails[item.id]
    end if
    return detailFallback(item)
end function

function detailFallback(item as Object) as String
    if m.detailArtwork[item.id] <> invalid then return m.detailArtwork[item.id]
    return cardFallback(item)
end function

function placeholderUrl(item as Object, season as Integer, episode as Integer) as String
    asset = item.assetId
    if asset = invalid or asset = "" then asset = item.id.Replace("-", "")
    if season > 0
        return "https://d20honz3pkzrs8.cloudfront.net/" + asset + "/placeholders/season" + season.ToStr() + "/S" + season.ToStr() + "E" + episode.ToStr() + "_" + asset + "_placeholder.png"
    end if
    url = "https://cearaworld.com/images/" + asset + "/placeholders/" + asset + "_placeholder.png"
    if asset = "thegrey" then url = url + "?v=53e47519f8c3"
    return url
end function

function progressFraction(id as String, season as Integer, episode as Integer) as Float
    key = progressKey(id, season, episode)
    if not m.progressByKey.DoesExist(key) then return 0
    p = m.progressByKey[key]
    if p.duration = invalid or p.current_time = invalid then return 0
    if p.duration <= 0 then return 0
    value = p.current_time / p.duration
    if value > 1 then return 1
    if value < 0 then return 0
    return value
end function

function progressLabel(id as String, season as Integer, episode as Integer, duration as Dynamic) as String
    label = "Unwatched"
    fraction = progressFraction(id, season, episode)
    if fraction >= 0.95
        label = "Watched"
    else if fraction > 0
        label = "In progress"
    end if
    if duration <> invalid and duration <> "" then label = label + " · " + duration
    return label
end function

sub onEpisodeFocused()
    index = m.episodeList.itemFocused
    if m.selectedItem = invalid or index < 0 or index >= m.episodeItems.Count() then return
    ep = m.episodeItems[index]
    season = ep.playbackRef.season
    m.detailPoster.uri = placeholderUrl(m.selectedItem, season, ep.number)
    m.top.findNode("previewTitle").text = "S" + season.ToStr() + "E" + ep.number.ToStr() + " · " + ep.title
    m.top.findNode("previewMeta").text = progressLabel(m.selectedItem.id, season, ep.number, ep.duration)
    m.top.findNode("previewProgress").width = 328 * progressFraction(m.selectedItem.id, season, ep.number)
    m.detailTitle.text = ep.title
    m.top.findNode("statRuntime").text = ep.duration
    m.top.findNode("statResume").text = "Start"
    f = progressFraction(m.selectedItem.id, season, ep.number)
    if f > 0 then m.top.findNode("statResume").text = Int(f * 100).ToStr() + "%"
    m.detailDescription.text = ep.description
    if ep.description = "" then m.detailDescription.text = m.selectedItem.description
end sub

sub onSeasonSelected()
    if m.selectedItem = invalid or m.selectedItem.seasons.Count() = 0 then return
    content = CreateObject("roSGNode", "ContentNode")
    for each season in m.selectedItem.seasons
        row = content.CreateChild("ContentNode")
        row.title = "Season " + season.number.ToStr() + " · " + season.episodes.Count().ToStr() + " episodes"
    end for
    m.seasonList.content = content
    m.seasonList.jumpToItem = m.seasonIndex
    m.seasonView.visible = true
    m.top.findNode("seasonEntrance").control = "start"
    m.seasonList.setFocus(true)
end sub

sub onSeasonChoice()
    if not m.seasonView.visible or m.selectedItem = invalid then return
    index = m.seasonList.itemSelected
    if index < 0 or index >= m.selectedItem.seasons.Count() then return
    m.seasonIndex = index
    m.seasonView.visible = false
    populateEpisodes(m.selectedItem)
    if m.episodeItems.Count() > 0
        m.episodeList.setFocus(true)
        onEpisodeFocused()
    else
        m.seasonButton.setFocus(true)
    end if
end sub

sub requestSelectedPlayback(season as Integer, episode as Integer)
    if m.playbackBusy then return
    if not m.progressLoaded
        m.detailStatus.text = "Resume position is still syncing. Please select Play again shortly."
        return
    end if
    if m.authToken = ""
        m.detailStatus.text = "Sign in before starting playback."
        return
    end if

    m.playbackBusy = true
    m.playbackTransition = true
    m.detailStatus.text = "Preparing playback..."
    m.playbackRef = {
        mediaId: m.selectedItem.id,
        season: season,
        episode: episode
    }
    m.resumePosition = resumePositionFor(m.selectedItem.id, season, episode)
    if m.forceStart then m.resumePosition = 0
    if m.retryPosition <> invalid then m.resumePosition = m.retryPosition
    m.forceStart = false
    m.retryPosition = invalid
    m.playbackSubtitleUrls = []
    if m.selectedItem.type = "movie"
        if m.selectedItem.rokuSubtitleTracks <> invalid
            m.playbackSubtitleUrls = m.selectedItem.rokuSubtitleTracks
        else if m.selectedItem.subtitleTracks <> invalid
            m.playbackSubtitleUrls = m.selectedItem.subtitleTracks
        end if
    else
        for each showSeason in m.selectedItem.seasons
            if showSeason.number = season
                for each showEpisode in showSeason.episodes
                    if showEpisode.number = episode
                        if showEpisode.rokuSubtitles <> invalid
                            m.playbackSubtitleUrls = showEpisode.rokuSubtitles
                        else
                            m.playbackSubtitleUrls = showEpisode.subtitles
                        end if
                    end if
                end for
            end if
        end for
    end if
    m.playbackTask.apiBase = m.apiBase
    m.playbackTask.authToken = m.authToken
    m.playbackTask.mediaId = m.selectedItem.id
    m.playbackTask.season = season
    m.playbackTask.episode = episode
    m.playbackTask.errorMessage = ""
    m.playbackTask.resultJson = ""
    m.playbackTask.control = "RUN"
end sub

function sessionUrl(payload as Object, quality as String) as String
    if payload.playbackType <> "hls" or quality = "auto" or payload.qualities = invalid then return payload.url
    if payload.qualities[quality] = invalid then return payload.url
    separator = "?"
    if instr(1,payload.url,"?") > 0 then separator = "&"
    return payload.url + separator + "quality=" + quality
end function

sub onPlaybackReady()
    if m.playbackTask.resultJson = "" or not m.playbackBusy then return
    m.playbackBusy = false
    payload = ParseJson(m.playbackTask.resultJson)
    if payload = invalid
        m.playbackTask.errorMessage = "Invalid playback response."
        return
    end if
    if payload.url = invalid or payload.url = ""
        m.playbackTask.errorMessage = "No playback URL returned."
        return
    end if

    mediaContent = CreateObject("roSGNode", "ContentNode")
    m.qualities = {}
    if payload.qualities <> invalid then m.qualities = payload.qualities
    if m.qualities[m.quality] = invalid then m.quality = "auto"
    mediaContent.url = sessionUrl(payload, m.quality)
    mediaContent.streamFormat = "mp4"
    if payload.playbackType = "hls"
        mediaContent.streamFormat = "hls"
    end if
    mediaContent.title = m.selectedItem.title
    mediaContent.VideoDisableUI = true
    mediaContent.PlayStart = m.resumePosition
    if m.playbackSubtitleUrls.Count() > 0
        subtitleTracks = []
        for each subtitleUrl in m.playbackSubtitleUrls
            subtitleTracks.Push({
                "Language": "eng",
                "Description": "English",
                "TrackName": subtitleUrl
            })
        end for
        mediaContent.SubtitleTracks = subtitleTracks
    end if
    m.video.content = mediaContent
    m.lastProgressPosition = m.resumePosition
    m.detailView.visible = false
    m.video.visible = true
    m.view = "video"
    m.playerOverlay.setFocus(true)
    info = playerInfo()
    m.progressOutro = info.outroStart
    m.playerOverlay.playbackInfo = info
    m.playerOverlay.active = true
    m.video.control = "play"
    if not m.reloading then requestHistoryUpdate()
    m.reloading = false
end sub

sub onPlaybackError()
    if m.playbackTask.errorMessage <> ""
        m.playbackBusy = false
        if m.view = "video"
            m.playerOverlay.failure = m.playbackTask.errorMessage
        else if m.gridMode = "continue" and m.view = "catalog"
            m.status.text = m.playbackTask.errorMessage
        else
            m.detailStatus.text = m.playbackTask.errorMessage
        end if
    end if
end sub

sub onVideoPositionChanged()
    if m.view <> "video" or m.progressSyncBusy or m.playbackTransition
        return
    end if

    if Abs(currentVideoPosition() - m.lastProgressPosition) < 10
        return
    end if

    requestProgressPost()
end sub

sub requestProgressPost()
    if m.profileId = "" or m.playbackRef.mediaId = "" then return
    body = {
        show_id: m.playbackRef.mediaId,
        season: m.playbackRef.season,
        episode: m.playbackRef.episode,
        current_time: currentVideoPosition(),
        duration: currentVideoDuration()
    }
    if m.video.state = "finished" or m.video.state = "error"
        clock = m.playerOverlay.callFunc("stoppedClock")
        if clock <> invalid
            body.current_time = clock.position
            body.duration = clock.duration
        end if
    end if
    if body.duration <= 0 then return
    m.lastProgressPosition = body.current_time
    if m.progressOutro <> invalid
        if m.progressOutro > 0 and m.progressOutro < body.duration and body.current_time >= m.progressOutro then body.current_time = body.duration
    end if
    ' Coalesce repeated remote actions while the network task is busy.
    count = m.progressQueue.Count()
    if count > 0
        pending = m.progressQueue[count - 1]
        if pending.show_id = body.show_id and pending.season = body.season and pending.episode = body.episode
            m.progressQueue.Pop()
        end if
    end if
    m.progressQueue.Push(body)
    flushProgressQueue()
end sub

sub flushProgressQueue()
    if m.progressSyncBusy or m.progressQueue.Count() = 0 then return
    m.sentProgress = m.progressQueue.Shift()
    m.progressSyncBusy = true
    m.progressOperation = "POST"
    m.progressTask.apiBase = m.apiBase
    m.progressTask.authToken = m.authToken
    m.progressTask.profileId = m.profileId
    m.progressTask.method = "POST"
    m.progressTask.bodyJson = FormatJson(m.sentProgress)
    m.progressTask.errorMessage = ""
    m.progressTask.resultJson = ""
    m.progressTask.control = "RUN"
end sub

sub saveCurrentProgress()
    if m.view = "video" and not m.playbackTransition then requestProgressPost()
end sub

sub requestHistoryUpdate()
    if m.profileId = "" or m.playbackRef.mediaId = ""
        return
    end if

    m.historyTask.apiBase = m.apiBase
    m.historyTask.authToken = m.authToken
    m.historyTask.profileId = m.profileId
    m.historyTask.bodyJson = FormatJson({
        show_id: m.playbackRef.mediaId,
        season: m.playbackRef.season,
        episode: m.playbackRef.episode
    })
    m.historyTask.errorMessage = ""
    m.historyTask.control = "RUN"
end sub

sub returnToDetail()
    m.pauseOnStart = false
    m.reloading = false
    saveCurrentProgress()
    m.playerOverlay.active = false
    m.detailStatus.text = ""
    if m.playbackBusy
        m.playbackTask.control = "STOP"
        m.playbackBusy = false
    end if
    m.video.control = "stop"
    m.video.visible = false
    m.detailView.visible = true
    m.view = "detail"
    if m.selectedItem.type = "movie"
        m.moviePlayButton.setFocus(true)
    else
        m.episodeList.setFocus(true)
    end if
end sub

sub onVideoStateChanged()
    m.progressClock.control = "stop"
    if m.view <> "video" then return
    if m.video.state = "playing" then m.progressClock.control = "start"
    if m.video.state = "playing"
        m.playbackTransition = false
        if m.pauseOnStart
            m.pauseOnStart = false
            m.video.control = "pause"
        end if
    else if m.video.state = "finished"
        saveCurrentProgress()
        m.playerOverlay.callFunc("playbackEnded")
    else if m.video.state = "error"
        m.playerOverlay.failure = "Playback failed (" + m.video.errorCode.ToStr() + "). " + m.video.errorMsg
    end if
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press
        return false
    end if

    ' Roku hardware reports OK; RokuLab reports the equivalent button as select.
    if key = "select" or key = "enter"
        key = "OK"
    end if

    if m.top.dialog <> invalid then return false
    if m.view = "profiles"
        if key = "options"
            confirmSignOut()
            return true
        else if key = "OK" and m.profileRetry
            requestProfiles(m.allowProfileReturn)
            return true
        end if
    end if
    if m.view = "loading"
        if key = "back"
            m.catalogTask.control = "STOP"
            m.progressTask.control = "STOP"
            m.progressSyncBusy = false
            setLoading(false)
            requestProfiles()
        end if
        return true
    end if
    if m.seasonView.visible
        if key = "back"
            m.seasonView.visible = false
            m.seasonButton.setFocus(true)
            return true
        end if
        return false
    end if
    if m.view = "detail"
        if key = "play"
            onMoviePlaySelected()
            return true
        end if
        if key = "up" and m.episodeList.hasFocus()
            m.seasonButton.setFocus(true)
            return true
        else if key = "down" and m.seasonButton.hasFocus() and m.episodeItems.Count() > 0
            m.episodeList.setFocus(true)
            return true
        else if key = "up" and m.seasonButton.hasFocus()
            m.moviePlayButton.setFocus(true)
            return true
        else if key = "right" and m.moviePlayButton.hasFocus() and m.top.findNode("detailContinue").visible
            m.top.findNode("detailContinue").setFocus(true)
            return true
        else if key = "left" and m.top.findNode("detailContinue").hasFocus()
            m.moviePlayButton.setFocus(true)
            return true
        else if key = "down" and (m.moviePlayButton.hasFocus() or m.top.findNode("detailContinue").hasFocus()) and m.seasonButton.visible
            m.seasonButton.setFocus(true)
            return true
        end if
    end if

    if m.view = "catalogError" and key = "back"
        m.catalogErrorView.visible = false
        requestProfiles()
        return true
    end if
    if m.view = "catalogError" and key = "OK"
        loadCatalogAndProgress()
        return true
    end if

    if m.view = "deviceLogin"
        if key = "left" and m.refreshDeviceButton.hasFocus()
            m.useRemoteLoginButton.setFocus(true)
            return true
        else if key = "right" and m.useRemoteLoginButton.hasFocus()
            m.refreshDeviceButton.setFocus(true)
            return true
        else if key = "OK"
            if m.useRemoteLoginButton.hasFocus()
                onUseRemoteLoginSelected()
                return true
            else if m.refreshDeviceButton.hasFocus()
                onRefreshDeviceSelected()
                return true
            end if
        else if key = "back"
            onUseRemoteLoginSelected()
            return true
        end if
    else if m.view = "login"
        if key = "up"
            if m.loginButton.hasFocus()
                m.passwordInput.setFocus(true)
                return true
            else if m.passwordInput.hasFocus()
                m.usernameInput.setFocus(true)
                return true
            end if
        else if key = "down"
            if m.usernameInput.hasFocus()
                m.passwordInput.setFocus(true)
                return true
            else if m.passwordInput.hasFocus()
                m.loginButton.setFocus(true)
                return true
            end if
        else if key = "OK"
            if m.usernameInput.hasFocus()
                openLoginKeyboard("username")
                return true
            else if m.passwordInput.hasFocus()
                openLoginKeyboard("password")
                return true
            else if m.loginButton.hasFocus()
                onLoginSelected()
                return true
            end if
        end if
    else if m.view = "catalog"
        return libraryKey(key)
    else if m.view = "profiles" and key = "back" and m.catalogLoaded and m.allowProfileReturn
        m.profileView.visible = false
        m.view = "catalog"
        m.catalogGrid.visible = true
        m.status.visible = true
        focusLibrary()
        return true
    end if

    if key = "back"
        if m.view = "video"
            returnToDetail()
            return true
        end if

        if m.view = "detail"
            if m.playbackBusy
                m.playbackTask.control = "STOP"
                m.playbackBusy = false
            end if
            m.detailView.visible = false
            m.catalogGrid.visible = true
            m.libraryInfo.visible = true
            m.status.visible = true
            m.view = "catalog"
            m.catalogGrid.setFocus(true)
            return true
        end if
    end if

    return false
end function

sub focusLibrary()
    if m.activeItems.Count() > 0
        m.catalogGrid.setFocus(true)
    else
        m.allTitlesButton.setFocus(true)
    end if
end sub

function libraryKey(key as String) as Boolean
    if key = "options"
        onBrowseSelected()
        return true
    end if
    if key = "back"
        if m.gridMode <> "all"
            onAllTitlesSelected()
        else
            requestProfiles()
        end if
        return true
    end if
    if m.pages.isInFocusChain()
        for i = 0 to m.pageNumbers.count()-1
            if m.pageKeys[i].hasFocus()
                if key = "left" and i > 0
                    m.pageKeys[i-1].setFocus(true)
                else if key = "right" and i+1 < m.pageNumbers.count()
                    m.pageKeys[i+1].setFocus(true)
                else if key = "up"
                    m.header[Int((i+0.5)*5/m.pageNumbers.count())].setFocus(true)
                else if key = "down"
                    focusLibrary()
                end if
                return true
            end if
        end for
    end if
    if m.continueButton.hasFocus()
        if key = "up" then m.allTitlesButton.setFocus(true)
        if key = "right" then focusLibrary()
        return true
    end if
    if m.catalogGrid.hasFocus()
        if key = "up"
            column = m.catalogGrid.itemFocused mod 3
            if m.pages.visible
                m.pageKeys[m.currentSlot].setFocus(true)
            else
                m.header[column * 2].setFocus(true)
            end if
        else if key = "play" and m.activeItems.Count() > 0
            m.catalogGrid.itemSelected = m.catalogGrid.itemFocused
            if m.gridMode <> "continue" and m.view = "detail" then onDetailContinue()
        else if key = "fwd"
            changeLibraryPage(1)
        else if key = "rev"
            changeLibraryPage(-1)
        else
            return false
        end if
        return true
    end if
    for i = 0 to m.header.Count() - 1
        if m.header[i].hasFocus()
            if key = "left"
                if i = 0
                    m.continueButton.setFocus(true)
                else
                    m.header[i-1].setFocus(true)
                end if
            else if key = "right" and i < m.header.Count()-1
                m.header[i+1].setFocus(true)
            else if key = "down" and m.pages.visible
                m.pageKeys[Int((i+0.5)*m.pageNumbers.count()/5)].setFocus(true)
            else if key = "down" and m.activeItems.Count() > 0
                column = Int((i+1)/2)
                if column >= m.catalogGrid.content.getChildCount() then column = m.catalogGrid.content.getChildCount()-1
                m.catalogGrid.jumpToItem = column
                m.catalogGrid.setFocus(true)
            end if
            return true
        end if
    end for
    return false
end function

sub onLibraryVisibilityChanged()
    for each headerButton in m.header
        headerButton.visible = m.catalogGrid.visible
    end for
    m.continueButton.visible = m.catalogGrid.visible
    m.libraryInfo.visible = m.catalogGrid.visible
    m.top.findNode("libraryHeading").visible = m.catalogGrid.visible
end sub

sub refreshProgressPresentation()
    if not m.catalogLoaded then return
    buildContinueSelections()
    if m.view = "loading"
        maybeShowCatalog()
    else if m.view = "catalog"
        if m.gridMode = "continue"
            showContinueWatching()
        else
            m.status.text = m.catalogItems.Count().ToStr() + " titles"
        end if
    end if
end sub

sub onBrowseSelected()
    m.browseDialog = CreateObject("roSGNode", "Dialog")
    m.browseDialog.title = "Browse your library"
    m.browseDialog.buttons = ["New on SeedSpace", "Switch artwork view", "Switch profile"]
    m.browseDialog.observeField("buttonSelected", "onBrowseChoice")
    m.top.dialog = m.browseDialog
end sub

sub onBrowseChoice()
    if m.browseDialog = invalid then return
    choice = m.browseDialog.buttonSelected
    m.top.dialog = invalid
    m.browseDialog = invalid
    if choice = 2
        requestProfiles(true)
        return
    else if choice = 1
        m.posterMode = not m.posterMode
        if m.gridMode = "continue"
            onAllTitlesSelected()
            return
        end if
        if m.gridContent <> invalid
            for i = 0 to m.gridContent.getChildCount()-1
                tile = m.gridContent.getChild(i)
                tile.posterMode = m.posterMode
                tile.HDPosterUrl = cardUrl(m.activeItems[i])
            end for
            renderLibraryPage()
            m.libraryEntrance.control = "stop"
            m.libraryEntrance.control = "start"
        end if
        focusLibrary()
        return
    end if
    filterLibrary("new")
end sub

sub openSearch()
    m.searchDialog = CreateObject("roSGNode", "KeyboardDialog")
    m.searchDialog.title = "Search library titles"
    m.searchDialog.buttons = ["Search", "Cancel"]
    m.searchDialog.observeField("buttonSelected", "onSearchChoice")
    m.top.dialog = m.searchDialog
end sub

sub showMovies()
    filterLibrary("movie")
end sub

sub showShows()
    filterLibrary("show")
end sub

sub filterLibrary(wantedType as String)
    m.gridMode = "filtered"
    m.activeItems = []
    if wantedType = "new"
        m.activeItems = newestTitles(m.catalogItems, m.newMedia)
        m.status.text = "New on SeedSpace"
    else
        for each item in m.catalogItems
            if item.type = wantedType then m.activeItems.Push(item)
        end for
        m.status.text = m.activeItems.Count().ToStr() + " " + wantedType + " titles"
    end if
    setCatalogGridContent(m.activeItems, invalid)
    focusLibrary()
end sub

sub onSearchChoice()
    if m.searchDialog = invalid then return
    applySearch = m.searchDialog.buttonSelected = 0
    query = LCase(m.searchDialog.text.Trim())
    m.top.dialog = invalid
    m.searchDialog = invalid
    if applySearch
        m.gridMode = "filtered"
        m.activeItems = []
        for each item in m.catalogItems
            if query = "" or instr(1, LCase(item.title), query) > 0 then m.activeItems.Push(item)
        end for
        m.status.text = m.activeItems.Count().ToStr() + " search results"
        setCatalogGridContent(m.activeItems, invalid)
        focusLibrary()
    else
        m.searchButton.setFocus(true)
    end if
end sub

function paddedNumber(value as Integer) as String
    if value < 10 then return "0" + value.ToStr()
    return value.ToStr()
end function

sub renderLibraryPage()
    content = CreateObject("roSGNode", "ContentNode")
    if m.gridContent = invalid then return
    stopIndex = m.pageStart + 5
    if stopIndex >= m.gridContent.getChildCount() then stopIndex = m.gridContent.getChildCount() - 1
    for i = m.pageStart to stopIndex
        content.appendChild(m.gridContent.getChild(i).clone(false))
    end for
    m.catalogGrid.content = content
    updatePageLabels()
end sub

function pageWindow(page as Integer, total as Integer) as Object
    slots = []
    if total <= 7
        for i = 1 to total
            slots.push(i)
        end for
        return slots
    end if
    first = page - 2
    if first < 2 then first = 2
    if first > total - 5 then first = total - 5
    return [1, first, first+1, first+2, first+3, first+4, total]
end function

sub updatePageLabels()
    page = Int(m.pageStart / 6) + 1
    total = Int((m.activeItems.Count() + 5) / 6)
    m.pages.visible = total > 1
    m.top.findNode("libraryPosition").visible = total = 0
    m.pageNumbers = pageWindow(page, total)
    if total < 2 then return
    offset = 413 - m.pageNumbers.count()*57
    for i = 0 to 6
        button = m.pageKeys[i]
        button.visible = i < m.pageNumbers.count()
        if button.visible
            button.translation = [offset + 114*i, 0]
            button.text = "Page " + m.pageNumbers[i].toStr()
            if page = m.pageNumbers[i] then m.currentSlot = i
        end if
    end for
    motion = m.top.findNode("pageMotion")
    motion.control = "stop"
    line = m.top.findNode("pageLine")
    m.top.findNode("pageOffset").keyValue = [line.translation, [offset + 114*m.currentSlot + 18,39]]
    motion.control = "start"
end sub

sub onPageChosen()
    for i = 0 to m.pageNumbers.count()-1
        if m.pageKeys[i].hasFocus()
            delta = m.pageNumbers[i] - (Int(m.pageStart / 6) + 1)
            if delta <> 0 then changeLibraryPage(delta)
            m.catalogGrid.jumpToItem = 0
            focusLibrary()
            return
        end if
    end for
end sub

sub changeLibraryPage(delta as Integer)
    nextStart = m.pageStart + delta * 6
    if nextStart < 0
        m.continueButton.setFocus(true)
        return
    end if
    if nextStart >= m.activeItems.Count() then return
    row = Int(m.catalogGrid.itemFocused / 3)
    target = row * 3
    if delta < 0 then target = target + 2
    m.pageStart = nextStart
    renderLibraryPage()
    count = m.catalogGrid.content.getChildCount()
    if target >= count then target = count - 1
    m.catalogGrid.jumpToItem = target
    startX = 408
    if delta < 0 then startX = 212
    m.top.findNode("librarySlide").keyValue = [[startX,170],[310,170]]
    m.libraryEntrance.control = "stop"
    m.libraryEntrance.control = "start"
end sub

sub onDetailContinue()
    if m.selectedItem = invalid then return
    buildContinueSelections()
    for each selection in m.continueSelections
        if selection.item.id = m.selectedItem.id
            requestSelectedPlayback(selection.season, selection.episode)
            return
        end if
    end for
    onMoviePlaySelected()
end sub

sub onLibraryPageRequested()
    if m.view = "catalog" then changeLibraryPage(m.catalogGrid.pageRequested)
end sub

function orderedEpisodes() as Object
    episodes = []
    if m.selectedItem.type = "movie" then return episodes
    for each season in m.selectedItem.seasons
        for each ep in season.episodes
            episodes.Push(ep)
        end for
    end for
    return episodes
end function

function adjacentEpisode(delta as Integer) as Dynamic
    episodes = orderedEpisodes()
    for i = 0 to episodes.Count()-1
        ep = episodes[i]
        if ep.playbackRef.season = m.playbackRef.season and ep.number = m.playbackRef.episode
            target = i + delta
            if target >= 0 and target < episodes.Count() then return episodes[target]
            return invalid
        end if
    end for
    return invalid
end function

function playerInfo() as Object
    ep = adjacentEpisode(0)
    previous = adjacentEpisode(-1)
    following = adjacentEpisode(1)
    info = {mediaId:m.selectedItem.id, title:m.selectedItem.title, episodeLabel:"", introStart:invalid, introEnd:invalid, outroStart:invalid, hasPrevious:previous <> invalid, hasNext:following <> invalid, nextTitle:"", nextArtwork:"", subtitlesDefaultEnabled:m.selectedItem.subtitlesDefaultEnabled = true}
    info.captionUrl = ""
    if m.playbackSubtitleUrls.count() > 0 then info.captionUrl = m.playbackSubtitleUrls[0]
    ' Use the same WebVTT source as Catalyst, retaining the Roku SRT as backup.
    info.vttUrl = ""
    tracks = m.selectedItem.subtitleTracks
    if ep <> invalid then tracks = ep.subtitles
    if tracks <> invalid
        if tracks.count() > 0 then info.vttUrl = tracks[0]
    end if
    info.reloading = m.reloading
    info.qualities = m.qualities
    info.quality = m.quality
    if ep <> invalid
        info.episodeLabel = "S" + paddedNumber(ep.playbackRef.season) + "E" + paddedNumber(ep.number) + " · " + ep.title
        info.introStart = ep.skipIntroStart
        info.introEnd = ep.skipIntroEnd
        info.outroStart = ep.skipOutroStart
    end if
    if following <> invalid
        info.nextTitle = "S" + paddedNumber(following.playbackRef.season) + "E" + paddedNumber(following.number) + " · " + following.title
        info.nextArtwork = placeholderUrl(m.selectedItem,following.playbackRef.season,following.number)
    end if
    return info
end function

sub onPlayerAction()
    action = m.playerOverlay.action
    if action = "close"
        returnToDetail()
    else if action = "save"
        saveCurrentProgress()
    else if action = "previous" or action = "next"
        if m.playbackBusy then return
        delta = 1
        if action = "previous" then delta = -1
        ep = adjacentEpisode(delta)
        if ep = invalid then return
        saveCurrentProgress()
        m.playerOverlay.active = false
        m.video.control = "stop"
        m.forceStart = true
        for i = 0 to m.selectedItem.seasons.Count()-1
            if m.selectedItem.seasons[i].number = ep.playbackRef.season then m.seasonIndex = i
        end for
        populateEpisodes(m.selectedItem)
        for i = 0 to m.episodeItems.Count()-1
            if m.episodeItems[i].number = ep.number then m.episodeList.jumpToItem = i
        end for
        m.playerOverlay.active = true
        m.playerOverlay.failure = ""
        requestSelectedPlayback(ep.playbackRef.season,ep.number)
    else if action = "retry" or Left(action,8) = "quality:"
        if m.playbackBusy then return
        if action <> "retry"
            m.reloading = true
            m.pauseOnStart = m.video.state = "paused"
            m.quality = Mid(action,9)
            saveCurrentProgress()
        end if
        m.retryPosition = currentVideoPosition()
        if action = "retry" and not m.playbackTransition and m.retryPosition <= 0
            clock = m.playerOverlay.callFunc("stoppedClock")
            if clock <> invalid then m.retryPosition = clock.position
        end if
        if m.retryPosition <= 0 and m.playbackTransition then m.retryPosition = m.resumePosition
        m.playerOverlay.failure = ""
        m.video.control = "stop"
        requestSelectedPlayback(m.playbackRef.season,m.playbackRef.episode)
    end if
end sub
