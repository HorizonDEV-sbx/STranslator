import AppKit
import Combine
import SwiftUI

@main
enum Main {
    static func main() async {
        // Uso da script: STranslator --launch [AppID]
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--launch") else { STranslatorApp.main(); return }
        do {
            try await Bridge().launch(appID: arguments.indices.contains(index + 1) ? arguments[index + 1] : nil)
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }
}

struct STranslatorApp: App {
    @StateObject private var model = Model()
    var body: some Scene {
        Window("STranslator", id: "main") {
            ContentView().environmentObject(model).frame(minWidth: 560, minHeight: 520)
        }
        .defaultSize(width: 640, height: 640)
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
    private var task: Task<Void, Never>?
    private var loaded = false

    init() {
        settings = bridge.loadSettings()
        loaded = true
        refresh()
    }

    func refresh() {
        ready = bridge.isReady
        running = ready && bridge.isRunning
        macSteamRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.valvesoftware.steam").isEmpty
        videoFix = ready ? bridge.videoFixState : .unknown
        let found = ready ? bridge.installedGames() : []
        if found != games { games = found }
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
        } message: { Text("Include Steam per Windows, i giochi installati e i salvataggi non presenti su Steam Cloud.") }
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
        } header: { Text("Grafica predefinita") } footer: {
            Text("Le modifiche valgono dal prossimo avvio di Steam.")
        }
        Section {
            Toggle("Video dei giochi Unreal Engine", isOn: Binding(
                get: { model.videoFix == .patched },
                set: { model.setVideoFix($0) }))
                .disabled(model.videoFix == .unknown || model.running || model.busy != nil)
        } header: { Text("Correzioni") } footer: {
            Text(model.videoFix == .unknown
                 ? "Non disponibile: il motore installato non è quello previsto."
                 : "Mostra i video che restano neri o invisibili, come Femme in Drunken Goddess Reflux. Si attiva da sola per i giochi che ne hanno bisogno. Cambiala a Steam chiuso. DLSS → MetalFX si attiva da sola quando abiliti MetalFX con D3DMetal.")
        }
        Section("Giochi installati") {
            if model.games.isEmpty {
                Text("Installa un gioco da Steam per Windows e comparirà qui.").foregroundStyle(.secondary)
            }
            ForEach(model.games) { GameRow(game: $0) }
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

struct GameRow: View {
    @EnvironmentObject private var model: Model
    let game: Game
    private var custom: Binding<Bool> {
        Binding(get: { model.settings.games[game.id] != nil },
                set: { model.settings.games[game.id] = $0 ? model.settings.general : nil })
    }
    private var profile: Binding<Profile> {
        Binding(get: { model.settings.profile(for: game.id) }, set: { model.settings.games[game.id] = $0 })
    }
    var body: some View {
        DisclosureGroup {
            Toggle("Usa impostazioni proprie", isOn: custom)
            if custom.wrappedValue { ProfileEditor(profile: profile) }
        } label: {
            HStack {
                Text(game.name)
                Spacer()
                Button("Gioca") { model.launch(game) }
                    .disabled(model.running || model.busy != nil)
                    .help(model.running ? "Steam è già aperto: avvia il gioco dalla sua libreria" : "Avvia \(game.name)")
            }
        }
    }
}
