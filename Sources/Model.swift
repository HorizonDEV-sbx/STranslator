import AppKit
import SwiftUI

enum Page: Hashable { case library, game(String), settings }

/// Immagini che Steam ha già salvato sul disco. Nulla viene scaricato.
struct Artwork {
    let cover: NSImage?, hero: NSImage?, logo: NSImage?

    init(_ appID: String, bridge: Bridge) {
        func image(_ names: String...) -> NSImage? { bridge.artwork(for: appID, names).flatMap(NSImage.init(contentsOf:)) }
        cover = bridge.artwork(for: appID, Bridge.coverNames).flatMap(NSImage.init(contentsOf:))
        hero = image("library_hero.jpg")
        logo = image("logo.png")
    }
}

enum UpdateState {
    case idle, checking, current
    case available(String), installing(String), installed(String), checkFailed(String), installFailed(String)

    var text: String? {
        switch self {
        case .idle: return nil
        case .checking: return L("Cerco aggiornamenti…")
        case .current: return L("Aggiornato")
        case .available(let version): return L("Disponibile la versione %@", version)
        case .installing(let version): return L("Installo la versione %@…", version)
        case .installed(let version): return L("Versione %@ installata: riavvia per usarla", version)
        case .checkFailed(let reason): return L("Controllo non riuscito: %@", reason)
        case .installFailed(let reason): return L("Aggiornamento non riuscito: %@", reason)
        }
    }
}

@MainActor
final class Model: ObservableObject {
    let bridge = Bridge()
    @Published var ready = false
    @Published var running = false
    @Published var macSteamRunning = false
    @Published var games: [Game] = []
    @Published var videoFix: VideoFixState = .unknown
    @Published var settings = Settings() { didSet { saveSettings() } }
    @Published var busy: String?
    @Published var fraction: Double?
    @Published var error: String?
    @Published var shortcuts: [String: URL] = [:]
    @Published var artwork: [String: Artwork] = [:]
    @Published var antiCheat: [String: String] = [:]
    @Published var selection: Page? = .library
    @Published var language = Localization.choice { didSet { Localization.choice = language } }
    @Published var update = UpdateState.idle
    @Published var newRelease: Release?
    var updating: Bool { switch update { case .checking, .installing: return true; default: return false } }
    var restartNeeded: Bool { if case .installed = update { return true }; return false }
    @Published var autoUpdate = UserDefaults.standard.object(forKey: "autoUpdate") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoUpdate, forKey: "autoUpdate"); automaticUpdate() }
    }
    private let updater = Updater()
    private var lastCheck: Date?
    var version: String { updater.current }
    private var task: Task<Void, Never>?
    private var loaded = false

    init() {
        settings = bridge.loadSettings()
        loaded = true
        refresh()
    }

    func refresh() {
        if busy == nil { try? bridge.hideEnvironment() }
        ready = bridge.isReady
        running = ready && bridge.isRunning
        macSteamRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.valvesoftware.steam").isEmpty
        videoFix = ready ? bridge.videoFixState : .unknown
        let found = ready ? bridge.installedGames() : []
        if found != games {
            games = found
            antiCheat = found.reduce(into: [:]) { $0[$1.id] = bridge.antiCheat(for: $1.id) }
        }
        if case .game(let id) = selection, !found.contains(where: { $0.id == id }) { selection = .library }
        // Steam salva le immagini con calma: riprova finché manca la copertina.
        for game in found where artwork[game.id]?.cover == nil {
            let images = Artwork(game.id, bridge: bridge)
            if artwork[game.id] == nil || images.cover != nil { artwork[game.id] = images }
        }
        let links = ready ? bridge.shortcuts() : [:]
        if links != shortcuts { shortcuts = links }
        automaticUpdate()
    }

    // MARK: Aggiornamenti

    /// All'apertura e poi una volta al giorno: scarica e installa senza chiedere, ma non riavvia mai l'app da solo.
    private func automaticUpdate() {
        guard loaded, autoUpdate, !updating, !restartNeeded, lastCheck.map({ Date().timeIntervalSince($0) > 86_400 }) ?? true else { return }
        checkForUpdates(install: true)
    }

    func checkForUpdates(install: Bool = false) {
        guard !updating, !restartNeeded else { return }
        update = .checking
        lastCheck = Date()
        Task {
            do {
                newRelease = try await updater.check()
                update = newRelease.map { .available($0.version) } ?? .current
                if install { installUpdate() }
            } catch { update = .checkFailed(error.localizedDescription) }
        }
    }

    func installUpdate() {
        guard let release = newRelease, !updating else { return }
        update = .installing(release.version)
        Task {
            do {
                try await updater.install(release)
                newRelease = nil
                update = .installed(release.version)
            } catch { update = .installFailed(error.localizedDescription) }
        }
    }

    func restart() {
        do { try updater.reopenAfterExit(); NSApp.terminate(nil) } catch { self.error = error.localizedDescription }
    }

    // MARK: Collegamenti

    func renameShortcut(_ game: Game, to name: String) {
        do { try bridge.renameShortcut(for: game.id, to: name) } catch { self.error = error.localizedDescription }
        refresh()
    }

    func setShortcutIcon(_ game: Game, image: URL?) {
        do { try bridge.setShortcutIcon(for: game.id, image: image) } catch { self.error = error.localizedDescription }
        objectWillChange.send()
    }

    func setShortcut(_ enabled: Bool, for list: [Game]) {
        do {
            for game in list {
                if enabled { try bridge.addShortcut(for: game) } else { try bridge.removeShortcut(for: game.id) }
            }
        } catch { self.error = error.localizedDescription }
        refresh()
    }

    private func saveSettings() {
        guard loaded else { return }
        do { try bridge.save(settings) } catch { self.error = error.localizedDescription }
    }

    private func perform(_ message: String, _ work: @escaping () async throws -> Void) {
        guard busy == nil else { return }
        busy = message
        fraction = nil
        task = Task {
            do { try await work() } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            busy = nil
            fraction = nil
            refresh()
        }
    }

    func install() {
        perform(L("Avvio l'installazione…")) { [bridge] in
            try await bridge.install { message, fraction in
                Task { @MainActor in
                    guard self.busy != nil else { return }
                    self.busy = message
                    self.fraction = fraction
                }
            }
        }
    }

    func cancel() { task?.cancel() }
    func launch(_ game: Game? = nil) {
        perform(L("Avvio %@…", game?.name ?? "Steam")) { [bridge] in
            try await bridge.launch(appID: game?.id)
            try await Task.sleep(for: .seconds(5))
        }
    }
    func setVideoFix(_ enabled: Bool) {
        do { try bridge.setVideoFix(enabled) } catch { self.error = error.localizedDescription }
        refresh()
    }
    func forceStop() { perform(L("Chiudo Steam…")) { [bridge] in try await bridge.forceStop() } }
    func uninstall() {
        do {
            try bridge.uninstall()
            loaded = false
            settings = Settings()
            loaded = true
        } catch { self.error = error.localizedDescription }
        refresh()
    }
}
