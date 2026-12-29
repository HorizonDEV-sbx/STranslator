import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

extension Color {
    /// L'indaco dell'icona. Il testo bianco resta leggibile in entrambi gli aspetti.
    static let brand = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.36, green: 0.42, blue: 0.95, alpha: 1)
            : NSColor(srgbRed: 0.25, green: 0.29, blue: 0.80, alpha: 1)
    })
    static let tileTop = Color(.sRGB, red: 0.23, green: 0.24, blue: 0.50)
    static let tileBottom = Color(.sRGB, red: 0.08, green: 0.09, blue: 0.25)
}

private func fileSize(_ bytes: Int64) -> String {
    bytes.formatted(.byteCount(style: .file).locale(Localization.locale))
}

struct ContentView: View {
    @EnvironmentObject private var model: Model
    @State private var confirmInstall = false
    private let timer = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            if model.ready {
                NavigationSplitView {
                    Sidebar().navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 320)
                } detail: { detail }
            } else {
                SetupView(confirmInstall: $confirmInstall)
            }
        }
        .id(model.language) // cambiando lingua si ridisegna tutto
        .environment(\.locale, Localization.locale)
        .safeAreaInset(edge: .bottom, spacing: 0) { if let busy = model.busy { progress(busy) } }
        .onReceive(timer) { _ in if model.busy == nil { model.refresh() } }
        .alert(L("Operazione non riuscita"), isPresented: Binding(
            get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button(L("Apri i log")) { NSWorkspace.shared.open(model.bridge.logs) }
            Button("OK", role: .cancel) {}
        } message: { Text(model.error ?? "") }
        .confirmationDialog(L("Installare Steam per Windows?"), isPresented: $confirmInstall) {
            Button(L("Scarica e installa")) { model.install() }
            Button(L("Annulla"), role: .cancel) {}
        } message: {
            Text(L("Verranno scaricati circa %@: il motore Wine e il template dal GitHub di Sikarugir, l'installer di Steam da Valve. Il motore non è autenticato da Apple. Tutto resta in Applicazioni/STranslator nella tua cartella Inizio.", fileSize(model.bridge.totalDownloadBytes)))
        }
    }

    @ViewBuilder private var detail: some View {
        switch model.selection ?? .library {
        case .library: LibraryView()
        case .settings: SettingsView()
        case .game(let id):
            if let game = model.games.first(where: { $0.id == id }) { GameView(game: game).id(id) } else { LibraryView() }
        }
    }

    private func progress(_ message: String) -> some View {
        HStack(spacing: 12) {
            if let fraction = model.fraction { ProgressView(value: fraction).frame(width: 160) } else { ProgressView().controlSize(.small) }
            Text(message).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(L("Annulla")) { model.cancel() }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

// MARK: - Barra laterale

struct Sidebar: View {
    @EnvironmentObject private var model: Model

    var body: some View {
        List(selection: $model.selection) {
            Label(L("Libreria"), systemImage: "square.grid.2x2").tag(Page.library)
            Label(L("Impostazioni"), systemImage: "gearshape")
                .badge(model.newRelease != nil || model.restartNeeded ? 1 : 0)
                .tag(Page.settings)
            if !model.games.isEmpty {
                Section(L("Giochi")) {
                    ForEach(model.games) { game in
                        HStack(spacing: 10) {
                            CoverImage(game: game, showsName: false).frame(width: 26, height: 39)
                                .clipShape(RoundedRectangle(cornerRadius: 4)).accessibilityHidden(true)
                            Text(game.name).lineLimit(2)
                        }
                        .padding(.vertical, 2)
                        .tag(Page.game(game.id))
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { steam }
    }

    private var steam: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.macSteamRunning {
                Label(L("Steam per Mac è aperto: chiudilo, altrimenti la sessione può disconnettersi."), systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                Image(systemName: model.running ? "circle.fill" : "circle").font(.system(size: 8))
                    .foregroundStyle(model.running ? Color.green : .secondary).accessibilityHidden(true)
                Text(model.running ? L("Steam è aperto") : L("Steam è chiuso")).foregroundStyle(.secondary)
            }
            Button { model.launch() } label: { Text(model.running ? L("Mostra Steam") : L("Apri Steam")).frame(maxWidth: .infinity) }
                .controlSize(.large)
                .disabled(model.busy != nil)
        }
        .padding(14)
        .overlay(alignment: .top) { Divider() }
    }
}

// MARK: - Libreria

struct CoverImage: View {
    @EnvironmentObject private var model: Model
    let game: Game
    var showsName = true

    var body: some View {
        if let cover = model.artwork[game.id]?.cover {
            Color.clear.overlay { Image(nsImage: cover).resizable().scaledToFill() }.clipped()
        } else {
            LinearGradient(colors: [.tileTop, .tileBottom], startPoint: .top, endPoint: .bottom).overlay {
                if showsName {
                    Text(game.name).font(.headline).foregroundStyle(.white).multilineTextAlignment(.center).padding(12)
                }
            }
        }
    }
}

struct LibraryView: View {
    @EnvironmentObject private var model: Model

    var body: some View {
        Group {
            if model.games.isEmpty {
                ContentUnavailableView {
                    Label(L("Nessun gioco installato"), systemImage: "square.grid.2x2")
                } description: { Text(L("Installa un gioco da Steam per Windows e comparirà qui.")) }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 24, alignment: .top)], alignment: .leading, spacing: 28) {
                        ForEach(model.games) { game in CoverTile(game: game) }
                    }
                    .padding(28)
                }
            }
        }
        .navigationTitle(L("Libreria"))
        .toolbar {
            let missing = model.games.filter { model.shortcuts[$0.id] == nil }
            if !missing.isEmpty {
                Button(L("Aggiungi tutti i giochi ad Applicazioni"), systemImage: "plus.app") { model.setShortcut(true, for: missing) }
                    .help(L("Aggiungi tutti i giochi ad Applicazioni"))
            }
        }
    }
}

/// Apre la pagina del gioco; non lo avvia.
struct CoverTile: View {
    @EnvironmentObject private var model: Model
    let game: Game
    @State private var hovering = false

    var body: some View {
        Button { model.selection = .game(game.id) } label: {
            VStack(alignment: .leading, spacing: 10) {
                CoverImage(game: game).aspectRatio(2 / 3, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(hovering ? Color.accentColor : .primary.opacity(0.12), lineWidth: hovering ? 3 : 1) }
                Text(game.name).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(L("Mostra %@", game.name))
    }
}

// MARK: - Pagina del gioco

/// Sempre pieno: lo stile di sistema diventa trasparente a finestra inattiva e sull'immagine non si legge.
struct PlayButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(enabled ? 1 : 0.6)).lineLimit(1).fixedSize()
            .padding(.horizontal, 24).padding(.vertical, 11)
            .background(enabled ? Color.brand : Color(white: 0.25), in: Capsule())
            .brightness(configuration.isPressed ? -0.1 : hovering && enabled ? 0.07 : 0)
            .contentShape(Capsule())
            .onHover { hovering = $0 }
    }
}

struct GameView: View {
    @EnvironmentObject private var model: Model
    let game: Game
    private var custom: Binding<Bool> {
        Binding(get: { model.settings.games[game.id] != nil },
                set: { model.settings.games[game.id] = $0 ? model.settings.general : nil })
    }
    private var withoutAntiCheat: Binding<Bool> {
        Binding(get: { model.settings.withoutAntiCheat?.contains(game.id) == true }, set: {
            var games = model.settings.withoutAntiCheat ?? []
            if $0 { games.insert(game.id) } else { games.remove(game.id) }
            model.settings.withoutAntiCheat = games
        })
    }
    private var profile: Binding<Profile> {
        Binding(get: { model.settings.profile(for: game.id) }, set: { model.settings.games[game.id] = $0 })
    }

    var body: some View {
        VStack(spacing: 0) {
            hero
            Form {
                Section(L("Grafica")) {
                    Toggle(L("Usa impostazioni proprie"), isOn: custom)
                    if custom.wrappedValue { ProfileEditor(profile: profile) }
                }
                if model.antiCheat[game.id] != nil || AntiCheat.launchWithout[game.id] != nil {
                    Section("Anti-cheat") {
                        if let name = model.antiCheat[game.id] {
                            LabeledContent(name) { Text(L("Online non disponibile su Mac")) }
                        }
                        if AntiCheat.launchWithout[game.id] != nil {
                            Toggle(L("Gioca senza anti-cheat, solo offline"), isOn: withoutAntiCheat)
                        }
                    }
                }
                Section(L("Collegamento")) {
                    Toggle(L("Mostra in Applicazioni"), isOn: Binding(
                        get: { model.shortcuts[game.id] != nil }, set: { model.setShortcut($0, for: [game]) }))
                    if let shortcut = model.shortcuts[game.id] { ShortcutEditor(game: game, shortcut: shortcut) }
                }
            }
            .formStyle(.grouped)
        }
        .navigationTitle(game.name)
    }

    private var hero: some View {
        LinearGradient(colors: [.tileTop, .tileBottom], startPoint: .top, endPoint: .bottom)
            .overlay {
                if let image = model.artwork[game.id]?.hero { Image(nsImage: image).resizable().scaledToFill() }
            }
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom) }
            .frame(height: 250)
            .clipped()
            .overlay(alignment: .bottom) {
                HStack(alignment: .bottom, spacing: 20) {
                    if let logo = model.artwork[game.id]?.logo {
                        Image(nsImage: logo).resizable().scaledToFit().frame(maxWidth: 260, maxHeight: 130, alignment: .bottomLeading)
                            .accessibilityLabel(game.name)
                    } else {
                        Text(game.name).font(.largeTitle.bold()).foregroundStyle(.white).lineLimit(2)
                    }
                    Spacer()
                    Button { model.launch(game) } label: { Label(L("Gioca"), systemImage: "play.fill") }
                    .buttonStyle(PlayButtonStyle())
                    .disabled(model.busy != nil)
                    .accessibilityLabel(L("Gioca a %@", game.name))
                }
                .padding(24)
            }
    }
}

struct ProfileEditor: View {
    @Binding var profile: Profile
    var body: some View {
        Picker(L("Traduzione DirectX"), selection: $profile.renderer) {
            ForEach(Renderer.allCases) { Text($0.label).tag($0) }
        }
        Toggle(L("Mostra FPS e statistiche Metal"), isOn: $profile.hud)
        Toggle(L("MetalFX al posto di DLSS (sperimentale)"), isOn: $profile.metalFX)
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
            TextField(L("Nome"), text: $name).onSubmit(save)
            Button(L("Rinomina"), action: save)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || name == current)
        }
        .onAppear { name = current }
        .onChange(of: shortcut) { name = current }
        LabeledContent(L("Icona")) {
            HStack(spacing: 10) {
                if let file = model.bridge.shortcutIcon(for: shortcut), let image = NSImage(contentsOf: file) {
                    Image(nsImage: image).resizable().frame(width: 56, height: 56).accessibilityHidden(true)
                }
                Button(L("Scegli immagine…")) { choosing = true }
                Button(L("Usa la copertina")) { model.setShortcutIcon(game, image: nil) }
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

// MARK: - Impostazioni

struct LanguagePicker: View {
    @EnvironmentObject private var model: Model
    var body: some View {
        Picker(L("Lingua"), selection: $model.language) {
            Text(L("Come il Mac")).tag(String?.none)
            Divider()
            ForEach(Localization.languages, id: \.code) { Text(verbatim: $0.name).tag(Optional($0.code)) }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: Model
    @State private var confirmStop = false
    @State private var confirmUninstall = false

    var body: some View {
        Form {
            Section { LanguagePicker() }
            Section(L("Grafica predefinita")) { ProfileEditor(profile: $model.settings.general) }
            Section {
                Toggle(L("Video dei giochi Unreal Engine"), isOn: Binding(
                    get: { model.videoFix == .patched }, set: { model.setVideoFix($0) }))
                    .disabled(model.videoFix == .unknown || model.running || model.busy != nil)
            } header: { Text(L("Correzioni")) } footer: {
                if model.videoFix == .unknown { Text(L("Non disponibile: il motore installato non è quello previsto.")) }
            }
            updates
            Section(L("File")) {
                LabeledContent(L("Cartella dei dati")) { Button(L("Mostra")) { NSWorkspace.shared.open(model.bridge.root) } }
                LabeledContent(L("Log dell'app")) { Button(L("Mostra")) { NSWorkspace.shared.open(model.bridge.logs) } }
                LabeledContent(L("Log di Steam")) { Button(L("Mostra")) { NSWorkspace.shared.open(model.bridge.steamDir.appendingPathComponent("logs")) } }
            }
            Section("Steam") {
                LabeledContent(L("Se Steam non risponde")) {
                    Button(L("Forza chiusura…")) { confirmStop = true }.disabled(!model.running || model.busy != nil)
                }
                LabeledContent(L("Steam per Windows e giochi")) {
                    Button(L("Disinstalla tutto…"), role: .destructive) { confirmUninstall = true }.disabled(model.running || model.busy != nil)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L("Impostazioni"))
        .confirmationDialog(L("Forzare la chiusura di Steam?"), isPresented: $confirmStop) {
            Button(L("Forza chiusura"), role: .destructive) { model.forceStop() }
            Button(L("Annulla"), role: .cancel) {}
        } message: { Text(L("I progressi non salvati nei giochi aperti andranno persi.")) }
        .confirmationDialog(L("Spostare tutto nel Cestino?"), isPresented: $confirmUninstall) {
            Button(L("Sposta nel Cestino"), role: .destructive) { model.uninstall() }
            Button(L("Annulla"), role: .cancel) {}
        } message: { Text(L("Include Steam per Windows, i giochi installati, i loro collegamenti in Applicazioni e i salvataggi non presenti su Steam Cloud.")) }
    }

    private var updates: some View {
        Section(L("Aggiornamenti")) {
            Toggle(L("Aggiorna automaticamente"), isOn: $model.autoUpdate)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "STranslator \(model.version)")
                    if let status = model.update.text { Text(status).font(.callout).foregroundStyle(.secondary) }
                }
                Spacer()
                if model.updating { ProgressView().controlSize(.small) }
                if model.restartNeeded {
                    Button(L("Riavvia")) { model.restart() }.disabled(model.busy != nil)
                } else if let release = model.newRelease {
                    Button(L("Installa %@", release.version)) { model.installUpdate() }.disabled(model.updating)
                } else {
                    Button(L("Cerca aggiornamenti")) { model.checkForUpdates() }.disabled(model.updating)
                }
            }
        }
    }
}

// MARK: - Prima installazione

struct SetupView: View {
    @EnvironmentObject private var model: Model
    @Binding var confirmInstall: Bool
    private var enoughSpace: Bool { model.bridge.freeBytes > 10_000_000_000 }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 128, height: 128).accessibilityHidden(true)
                VStack(spacing: 10) {
                    Text(L("Steam per Windows sul tuo Mac")).font(.largeTitle.bold())
                    Text(L("L'app prepara un ambiente Windows separato basato su Wine e D3DMetal. L'accesso a Steam lo fai tu, nella finestra di Steam."))
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                VStack(alignment: .leading, spacing: 12) {
                    requirement("Rosetta 2", ok: Bridge.hasRosetta, detail: Bridge.hasRosetta ? L("Presente") : L("Mancante"))
                    Divider()
                    requirement(L("Spazio su disco"), ok: enoughSpace,
                                detail: L("%@ liberi, giochi esclusi ne servono circa 10 GB", fileSize(model.bridge.freeBytes)))
                }
                .padding(16)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                Button { confirmInstall = true } label: { Text(L("Installa Steam per Windows")) }
                    .buttonStyle(PlayButtonStyle())
                    .disabled(model.busy != nil || !Bridge.hasRosetta || !enoughSpace)
                LanguagePicker().fixedSize()
            }
            .frame(maxWidth: 480)
            .padding(32)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
    }

    private func requirement(_ title: String, ok: Bool, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Label(title, systemImage: ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .foregroundStyle(ok ? Color.primary : Color.red)
            Spacer()
            Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
    }
}
