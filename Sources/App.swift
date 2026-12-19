import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

@main
enum Main {
    static func main() async {
        // Uso da script: STranslator --launch [AppID] [--alert], STranslator --update
        let arguments = CommandLine.arguments
        if arguments.contains("--update") { await update(); return }
        guard let index = arguments.firstIndex(of: "--launch") else { STranslatorApp.main(); return }
        do {
            let next = arguments.indices.contains(index + 1) ? arguments[index + 1] : nil
            try await Bridge().launch(appID: next == "--alert" ? nil : next)
        } catch {
            if arguments.contains("--alert") { alert(error.localizedDescription) }
            fail(error)
        }
    }

    private static func update() async {
        do {
            let updater = Updater()
            guard let release = try await updater.check() else { print("STranslator \(updater.current) è aggiornato."); return }
            try await updater.install(release)
            print("Installata la versione \(release.version).")
        } catch { fail(error) }
    }

    private static func fail(_ error: Error) -> Never {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        exit(1)
    }

    /// Per i collegamenti in Applicazioni, che non hanno una finestra.
    private static func alert(_ message: String) {
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApplication.shared.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Il gioco non è stato avviato"
        alert.informativeText = message
        alert.runModal()
    }
}

struct STranslatorApp: App {
    @StateObject private var model = Model()
    var body: some Scene {
        Window("STranslator", id: "main") {
            ContentView().environmentObject(model).frame(minWidth: 560, minHeight: 520)
        }
        .defaultSize(width: 640, height: 760)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Cerca aggiornamenti…") { model.checkForUpdates() }.disabled(model.updating)
            }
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
    @Published var updateStatus = ""
    @Published var updating = false
    @Published var newRelease: Release?
    @Published var restartNeeded = false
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
        if found != games { games = found }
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
        updating = true
        lastCheck = Date()
        updateStatus = "Cerco aggiornamenti…"
        Task {
            do {
                newRelease = try await updater.check()
                updateStatus = newRelease.map { "Disponibile la versione \($0.version)" } ?? "Aggiornato"
                updating = false
                if install { installUpdate() }
            } catch {
                updateStatus = "Controllo non riuscito: \(error.localizedDescription)"
                updating = false
            }
        }
    }

    func installUpdate() {
        guard let release = newRelease, !updating else { return }
        updating = true
        updateStatus = "Installo la versione \(release.version)…"
        Task {
            do {
                try await updater.install(release)
                newRelease = nil
                restartNeeded = true
                updateStatus = "Versione \(release.version) installata: riavvia per usarla"
            } catch { updateStatus = "Aggiornamento non riuscito: \(error.localizedDescription)" }
            updating = false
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
        perform("Avvio l'installazione…") { [bridge] in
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
        perform("Avvio \(game?.name ?? "Steam")…") { [bridge] in
            try await bridge.launch(appID: game?.id)
            try await Task.sleep(for: .seconds(5))
        }
    }
    func setVideoFix(_ enabled: Bool) {
        do { try bridge.setVideoFix(enabled) } catch { self.error = error.localizedDescription }
        refresh()
    }
    func forceStop() { perform("Chiudo Steam…") { [bridge] in try await bridge.forceStop() } }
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

struct ContentView: View {
    @EnvironmentObject private var model: Model
    @State private var confirmInstall = false
    @State private var confirmStop = false
    @State private var confirmUninstall = false
    private let timer = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            if model.ready { home } else { setup }
            updates
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom) { if let busy = model.busy { progress(busy) } }
        .toolbar { menu }
        .onReceive(timer) { _ in if model.busy == nil { model.refresh() } }
        .alert("Operazione non riuscita", isPresented: Binding(
            get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("Apri i log") { NSWorkspace.shared.open(model.bridge.logs) }
            Button("OK", role: .cancel) {}
        } message: { Text(model.error ?? "") }
        .confirmationDialog("Installare Steam per Windows?", isPresented: $confirmInstall) {
            Button("Scarica e installa") { model.install() }
            Button("Annulla", role: .cancel) {}
        } message: {
            Text("Verranno scaricati circa \(size(model.bridge.totalDownloadBytes)): il motore Wine e il template dal GitHub di Sikarugir, l'installer di Steam da Valve. Il motore non è autenticato da Apple. Tutto resta in Applicazioni/STranslator nella tua cartella Inizio.")
        }
        .confirmationDialog("Forzare la chiusura di Steam?", isPresented: $confirmStop) {
            Button("Forza chiusura", role: .destructive) { model.forceStop() }
            Button("Annulla", role: .cancel) {}
        } message: { Text("I progressi non salvati nei giochi aperti andranno persi.") }
        .confirmationDialog("Spostare tutto nel Cestino?", isPresented: $confirmUninstall) {
            Button("Sposta nel Cestino", role: .destructive) { model.uninstall() }
            Button("Annulla", role: .cancel) {}
        } message: { Text("Include Steam per Windows, i giochi installati, i loro collegamenti in Applicazioni e i salvataggi non presenti su Steam Cloud.") }
    }

    @ViewBuilder private var setup: some View {
        Section {
            Text("Steam per Windows sul tuo Mac").font(.title2.bold())
            Text("L'app prepara un ambiente Windows separato basato su Wine e D3DMetal. L'accesso a Steam lo fai tu, nella finestra di Steam.")
                .foregroundStyle(.secondary)
        }
        Section("Requisiti") {
            requirement("Rosetta 2", ok: Bridge.hasRosetta, detail: Bridge.hasRosetta ? "Presente" : "Mancante")
            requirement("Spazio su disco", ok: model.bridge.freeBytes > 10_000_000_000,
                        detail: "\(size(model.bridge.freeBytes)) liberi, giochi esclusi ne servono circa 10 GB")
        }
        Section {
            Button("Installa Steam per Windows") { confirmInstall = true }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(model.busy != nil || !Bridge.hasRosetta || model.bridge.freeBytes < 10_000_000_000)
        }
    }

    @ViewBuilder private var home: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Steam per Windows").font(.title2.bold())
                    Text(model.running ? "In esecuzione" : "Pronto").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Apri Steam") { model.launch() }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(model.running || model.busy != nil)
            }
            if model.macSteamRunning {
                Label("Steam per Mac è aperto: chiudilo, altrimenti la sessione può disconnettersi.", systemImage: "exclamationmark.triangle")
            }
        }
        Section {
            ProfileEditor(profile: $model.settings.general)
        } header: { Text("Grafica predefinita") }
        Section {
            Toggle("Video dei giochi Unreal Engine", isOn: Binding(
                get: { model.videoFix == .patched },
                set: { model.setVideoFix($0) }))
                .disabled(model.videoFix == .unknown || model.running || model.busy != nil)
        } header: { Text("Correzioni") } footer: {
            if model.videoFix == .unknown { Text("Non disponibile: il motore installato non è quello previsto.") }
        }
        Section("Giochi installati") {
            if model.games.isEmpty {
                Text("Installa un gioco da Steam per Windows e comparirà qui.").foregroundStyle(.secondary)
            }
            ForEach(model.games) { GameRow(game: $0) }
            let missing = model.games.filter { model.shortcuts[$0.id] == nil }
            if !missing.isEmpty {
                Button("Aggiungi tutti i giochi ad Applicazioni") { model.setShortcut(true, for: missing) }
            }
        }
    }

    private var updates: some View {
        Section("Aggiornamenti") {
            Toggle("Aggiorna automaticamente", isOn: $model.autoUpdate)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("STranslator \(model.version)")
                    if !model.updateStatus.isEmpty { Text(model.updateStatus).font(.callout).foregroundStyle(.secondary) }
                }
                Spacer()
                if model.updating { ProgressView().controlSize(.small) }
                if model.restartNeeded {
                    Button("Riavvia") { model.restart() }.disabled(model.busy != nil)
                } else if let release = model.newRelease {
                    Button("Installa \(release.version)") { model.installUpdate() }.disabled(model.updating)
                } else {
                    Button("Cerca aggiornamenti") { model.checkForUpdates() }.disabled(model.updating)
                }
            }
        }
    }

    private func requirement(_ title: String, ok: Bool, detail: String) -> some View {
        LabeledContent { Text(detail) } label: {
            Label(title, systemImage: ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .foregroundStyle(ok ? Color.primary : Color.red)
        }
    }

    private func progress(_ message: String) -> some View {
        HStack(spacing: 12) {
            if let fraction = model.fraction { ProgressView(value: fraction).frame(width: 120) } else { ProgressView().controlSize(.small) }
            Text(message).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Annulla") { model.cancel() }
        }
        .padding().background(.bar)
    }

    private var menu: some ToolbarContent {
        ToolbarItem {
            Menu("Altro", systemImage: "ellipsis.circle") {
                Button("Mostra la cartella dei dati") { NSWorkspace.shared.open(model.bridge.root) }
                Button("Log dell'app") { NSWorkspace.shared.open(model.bridge.logs) }
                Button("Log di Steam") { NSWorkspace.shared.open(model.bridge.steamDir.appendingPathComponent("logs")) }
                Divider()
                Button("Forza chiusura di Steam…") { confirmStop = true }.disabled(!model.running || model.busy != nil)
                Button("Disinstalla tutto…") { confirmUninstall = true }
                    .disabled(model.running || model.busy != nil || !FileManager.default.fileExists(atPath: model.bridge.root.path))
            }
        }
    }

    private func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
}

struct ProfileEditor: View {
    @Binding var profile: Profile
    var body: some View {
        Picker("Traduzione DirectX", selection: $profile.renderer) {
            ForEach(Renderer.allCases) { Text($0.label).tag($0) }
        }
        Toggle("Mostra FPS e statistiche Metal", isOn: $profile.hud)
        Toggle("MetalFX al posto di DLSS (sperimentale)", isOn: $profile.metalFX)
            .disabled(profile.renderer != .d3dmetal)
    }
}

struct ShortcutEditor: View {
    @EnvironmentObject private var model: Model
    let game: Game
    let shortcut: URL
    @State private var name = ""
    @State private var choosing = false
    private var current: String { shortcut.deletingPathExtension().lastPathComponent }

    var body: some View {
        HStack {
            TextField("Nome", text: $name).onSubmit(save)
            Button("Rinomina", action: save)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || name == current)
        }
        .onAppear { name = current }
        .onChange(of: shortcut) { name = current }
        LabeledContent("Icona") {
            HStack {
                if let file = model.bridge.shortcutIcon(for: shortcut), let image = NSImage(contentsOf: file) {
                    Image(nsImage: image).resizable().frame(width: 40, height: 40).accessibilityHidden(true)
                }
                Button("Scegli immagine…") { choosing = true }
                Button("Usa la copertina") { model.setShortcutIcon(game, image: nil) }
            }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.image, .icns, .ico]) { result in
            switch result {
            case .success(let file): model.setShortcutIcon(game, image: file)
            case .failure(let error): model.error = error.localizedDescription
            }
        }
    }

    private func save() {
        model.renameShortcut(game, to: name)
        name = model.shortcuts[game.id]?.deletingPathExtension().lastPathComponent ?? name
    }
}

struct GameRow: View {
    @EnvironmentObject private var model: Model
    let game: Game
    @State private var expanded = false
    private var custom: Binding<Bool> {
        Binding(get: { model.settings.games[game.id] != nil },
                set: { model.settings.games[game.id] = $0 ? model.settings.general : nil })
    }
    private var profile: Binding<Profile> {
        Binding(get: { model.settings.profile(for: game.id) }, set: { model.settings.games[game.id] = $0 })
    }
    var body: some View {
        // «Gioca» resta fuori dal comando che apre i dettagli: dentro un DisclosureGroup
        // VoiceOver e gli altri strumenti di accessibilità lo attivavano al posto della freccia.
        HStack {
            Button { expanded.toggle() } label: {
                HStack {
                    Image(systemName: "chevron.right").rotationEffect(.degrees(expanded ? 90 : 0))
                        .font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
                    Text(game.name)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Impostazioni di \(game.name)")
            .accessibilityValue(expanded ? "Aperte" : "Chiuse")
            Button("Gioca") { model.launch(game) }
                .disabled(model.busy != nil)
                .help("Avvia \(game.name)")
                .accessibilityLabel("Gioca a \(game.name)")
        }
        if expanded {
            Toggle("Collegamento in Applicazioni", isOn: Binding(
                get: { model.shortcuts[game.id] != nil }, set: { model.setShortcut($0, for: [game]) }))
            if let shortcut = model.shortcuts[game.id] { ShortcutEditor(game: game, shortcut: shortcut) }
            Toggle("Usa impostazioni proprie", isOn: custom)
            if custom.wrappedValue { ProfileEditor(profile: profile) }
        }
    }
}
