import CryptoKit
import Darwin
import Foundation

// MARK: - Componenti scaricati

struct Component {
    let name: String
    let url: URL
    /// nil solo per l'installer di Steam: Valve può aggiornarlo, quindi non ha un hash fisso.
    let sha256: String?
    let bytes: Int64
    var fileName: String { url.lastPathComponent }
}

extension Component {
    // Coppia segnalata funzionante con Steam su macOS 27.2.1 (Sikarugir issue 303).
    // Il motore 11.0_1 mostra il login di Steam tutto nero: non aggiornare senza provare.
    static let template = Component(
        name: "Sikarugir Template 1.0.30",
        url: URL(string: "https://github.com/Sikarugir-App/Template/releases/download/v1.0/Template-1.0.30.tar.xz")!,
        sha256: "addfb59e7eebf19a8a5cd119f968c73c6ab81ef0b3f6b47d4ebc74383e920eca",
        bytes: 93_918_968)
    static let wine = Component(
        name: "Sikarugir Wine 10.0_8",
        url: URL(string: "https://github.com/Sikarugir-App/Engines/releases/download/v1.0/WS12WineSikarugir10.0_8.tar.xz")!,
        sha256: "2a6bcf2a3bf13cddf825599b6bc1e3659cbf71e1282c6d77141a92f6ac8d4c68",
        bytes: 166_321_980)
    static let steam = Component(
        name: "Steam Setup",
        url: URL(string: "https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe")!,
        sha256: nil,
        bytes: 2_380_800)
}

// MARK: - Impostazioni

enum Renderer: String, Codable, CaseIterable, Identifiable {
    case d3dmetal, dxmt, dxvk
    var id: String { rawValue }
    var label: String {
        switch self {
        case .d3dmetal: return "D3DMetal (DirectX 11, 12)"
        case .dxmt: return "DXMT (DirectX 10, 11)"
        case .dxvk: return "DXVK (DirectX 10, 11, Vulkan)"
        }
    }
}

struct Profile: Codable, Equatable {
    var renderer: Renderer = .d3dmetal
    var hud = false
    var metalFX = false

    /// Chiavi dell'Info.plist del wrapper. DXMT non ha una chiave: è il default con le altre due a 0.
    func plistValues(program: String, flags: String) -> [String: Any] {
        [
            "D3DMETAL": renderer == .d3dmetal ? 1 : 0,
            "DXVK": renderer == .dxvk ? 1 : 0,
            "METAL_HUD": hud ? 1 : 0,
            "CLI Custom Commands": metalFX && renderer == .d3dmetal ? "export D3DM_ENABLE_METALFX=1" : "",
            "Program Name and Path": program,
            "Program Flags": flags,
            "Skip Gecko": 1,
            "Skip Mono": 1,
            "WINEESYNC": 1,
            "WINEMSYNC": 1,
            "Symlinks In User Folder": 0,
            // Il lanciatore non è un'app da mostrare: niente Dock, e nelle richieste di macOS compare STranslator.
            "LSUIElement": true,
            "CFBundleName": "STranslator",
        ]
    }
}

struct Settings: Codable {
    var general = Profile()
    var games: [String: Profile] = [:]
    /// Giochi da avviare senza anti-cheat. Opzionale: i file delle versioni precedenti non hanno questa chiave.
    var withoutAntiCheat: Set<String>?
    func profile(for appID: String?) -> Profile { appID.flatMap { games[$0] } ?? general }
}

struct Game: Identifiable, Equatable {
    let id: String
    let name: String
}

enum BridgeError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { return text }; return nil }
}

// MARK: - Ambiente

final class Bridge {
    let root: URL
    let template: Component, wine: Component, steam: Component

    init(root: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/STranslator"),
         template: Component = .template, wine: Component = .wine, steam: Component = .steam) {
        self.root = root
        self.template = template
        self.wine = wine
        self.steam = steam
    }

    private var fm: FileManager { .default }
    var shortcutFolders = Bridge.defaultShortcutFolders
    // Nessuno spazio nel nome: riduce i rischi con gli script interni del wrapper.
    // Sta in una cartella che inizia con un punto: così Spotlight e l'elenco delle app non lo mostrano.
    private var hiddenWrapper: URL { root.appendingPathComponent(".ambiente/Windows.app") }
    /// Posizioni usate fino alla 0.1.0 e fino alla 0.3.0.
    private var oldWrapper: URL? {
        ["SteamWindows.app", ".ambiente/SteamWindows.app"].map { root.appendingPathComponent($0) }.first { fm.fileExists(atPath: $0.path) }
    }
    var wrapper: URL { fm.fileExists(atPath: hiddenWrapper.path) ? hiddenWrapper : oldWrapper ?? hiddenWrapper }

    /// Sposta l'ambiente delle versioni precedenti al posto attuale. Solo a Steam chiuso.
    func hideEnvironment() throws {
        guard !fm.fileExists(atPath: hiddenWrapper.path), let old = oldWrapper, !isRunning else { return }
        try fm.createDirectory(at: hiddenWrapper.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: old, to: hiddenWrapper)
    }
    var downloads: URL { root.appendingPathComponent("Downloads") }
    var logs: URL { root.appendingPathComponent("Logs") }
    var driveC: URL { wrapper.appendingPathComponent("Contents/drive_c") }
    var steamDir: URL { driveC.appendingPathComponent("Program Files (x86)/Steam") }
    private var infoPlist: URL { wrapper.appendingPathComponent("Contents/Info.plist") }
    private var prefixMarker: URL { root.appendingPathComponent(".prefix-ready") }
    private var settingsFile: URL { root.appendingPathComponent("settings.json") }

    var isAssembled: Bool { fm.fileExists(atPath: infoPlist.path) }
    var isSteamInstalled: Bool {
        // Il file system può distinguere maiuscole e minuscole.
        ["steam.exe", "Steam.exe"].contains { fm.fileExists(atPath: steamDir.appendingPathComponent($0).path) }
    }
    var isReady: Bool { isAssembled && fm.fileExists(atPath: prefixMarker.path) && isSteamInstalled }
    var totalDownloadBytes: Int64 { template.bytes + wine.bytes + steam.bytes }

    // MARK: Requisiti

    static var hasRosetta: Bool { FileManager.default.fileExists(atPath: "/Library/Apple/usr/libexec/oah/libRosettaRuntime") }

    var freeBytes: Int64 {
        let home = fm.homeDirectoryForCurrentUser
        return (try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage ?? 0
    }

    // MARK: Processi

    static func runningExecutables() -> [String] {
        let capacity = Int(proc_listallpids(nil, 0)) + 64
        var pids = [pid_t](repeating: 0, count: capacity)
        let count = Int(proc_listallpids(&pids, Int32(capacity * MemoryLayout<pid_t>.size)))
        guard count > 0 else { return [] }
        return pids.prefix(count).compactMap { pid in
            var buffer = [CChar](repeating: 0, count: 4096)
            return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
        }
    }

    /// Percorso fisico, come lo riporta il kernel (URL.resolvingSymlinksInPath toglie /private).
    private var realWrapperPath: String {
        guard let resolved = realpath(wrapper.path, nil) else { return wrapper.path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// True se sono attivi processi Wine di questo ambiente.
    var isRunning: Bool {
        let prefix = realWrapperPath + "/"
        return Self.runningExecutables().contains { $0.hasPrefix(prefix) }
    }

    /// Il launcher Sikarugir attende la fine di QUALSIASI wineserver (issue 322).
    var isOtherWineRunning: Bool {
        let prefix = realWrapperPath + "/"
        return Self.runningExecutables().contains {
            !$0.hasPrefix(prefix) && ($0 as NSString).lastPathComponent == "wineserver"
        }
    }

    // MARK: Impostazioni

    func loadSettings() -> Settings {
        guard let data = try? Data(contentsOf: settingsFile) else { return Settings() }
        return (try? JSONDecoder().decode(Settings.self, from: data)) ?? Settings()
    }

    func save(_ settings: Settings) throws {
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(settings).write(to: settingsFile, options: .atomic)
    }

    func apply(_ profile: Profile, program: String = "/Program Files (x86)/Steam/Steam.exe", flags: String = "") throws {
        var values = profile.plistValues(program: program, flags: flags)
        let commands = [values["CLI Custom Commands"] as? String ?? "", try dockCommand()].filter { !$0.isEmpty }
        values["CLI Custom Commands"] = commands.joined(separator: "; ")
        try updatePlist(values)
    }

    private func updatePlist(_ values: [String: Any]) throws {
        let data = try Data(contentsOf: infoPlist)
        guard var plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw BridgeError.message(L("La configurazione dell'ambiente non è leggibile."))
        }
        plist.merge(values) { _, new in new }
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: infoPlist, options: .atomic)
    }

    // MARK: Installazione (ripetibile: ogni passo già completato viene saltato)

    typealias Report = @Sendable (_ message: String, _ fraction: Double?) -> Void

    func install(report: @escaping Report) async throws {
        guard !isOtherWineRunning else {
            throw BridgeError.message(L("È in esecuzione un altro programma basato su Wine. Chiudilo e riprova."))
        }
        try fm.createDirectory(at: downloads, withIntermediateDirectories: true)
        try fm.createDirectory(at: logs, withIntermediateDirectories: true)

        if !isAssembled {
            let templateFile = try await fetch(template, report: report)
            let wineFile = try await fetch(wine, report: report)
            report(L("Preparo l'ambiente Windows…"), nil)
            try await assemble(template: templateFile, wine: wineFile)
        }
        try apply(loadSettings().general)

        if !fm.fileExists(atPath: prefixMarker.path) {
            report(L("Creo il disco C: virtuale. Può richiedere qualche minuto…"), nil)
            try await runLauncher(["WSS-wineprefixcreate"], log: "prefix.log")
            for folder in ["Program Files", "Program Files (x86)"]
            where !fm.fileExists(atPath: driveC.appendingPathComponent(folder).path) {
                throw BridgeError.message(L("Creazione del disco C: non riuscita: manca %@. Controlla i log.", folder))
            }
            try isolateUserFolders()
            try Data().write(to: prefixMarker)
        }

        if !isSteamInstalled {
            let setup = try await fetch(steam, report: report)
            guard try FileHandle(forReadingFrom: setup).read(upToCount: 2) == Data("MZ".utf8) else {
                try? fm.removeItem(at: setup)
                throw BridgeError.message(L("L'installer di Steam scaricato non è valido. Riprova."))
            }
            report(L("Installo Steam per Windows…"), nil)
            // WSS-installer non inoltra gli argomenti: /S (installazione silenziosa) passa dalla configurazione.
            let local = driveC.appendingPathComponent("SteamSetup.exe")
            try? fm.removeItem(at: local)
            try fm.copyItem(at: setup, to: local)
            defer { try? fm.removeItem(at: local) }
            try apply(loadSettings().general, program: "/SteamSetup.exe", flags: "/S")
            try await runLauncher([], log: "steam-setup.log")
            try apply(loadSettings().general)
            guard isSteamInstalled else {
                throw BridgeError.message(L("Steam non risulta installato. Riprova e, se l'errore si ripete, controlla i log."))
            }
        }
        report(L("Pronto"), 1)
    }

    private func assemble(template: URL, wine: URL) async throws {
        let staging = root.appendingPathComponent(".staging")
        try? fm.removeItem(at: staging)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        try await run("/usr/bin/tar", ["-xf", template.path, "-C", staging.path], log: "assemble.log")
        guard let app = try fm.contentsOfDirectory(at: staging, includingPropertiesForKeys: nil)
            .first(where: { $0.pathExtension == "app" }) else {
            throw BridgeError.message(L("Il template scaricato non contiene l'ambiente atteso."))
        }
        let shared = app.appendingPathComponent("Contents/SharedSupport")
        try fm.createDirectory(at: shared, withIntermediateDirectories: true)
        try await run("/usr/bin/tar", ["-xf", wine.path, "-C", shared.path], log: "assemble.log")
        try fm.moveItem(at: shared.appendingPathComponent("wswine.bundle"), to: shared.appendingPathComponent("wine"))
        // Spostato solo quando è completo: un'interruzione non lascia un ambiente a metà.
        try fm.createDirectory(at: hiddenWrapper.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: app, to: hiddenWrapper)
    }

    /// Sostituisce i collegamenti a Documenti, Scrivania ecc. con cartelle interne (Sikarugir issue 321).
    /// Il file segnaposto impedisce a Wine di ricreare i collegamenti. Non tocca le cartelle reali.
    func isolateUserFolders() throws {
        let users = driveC.appendingPathComponent("users")
        for user in (try? fm.contentsOfDirectory(at: users, includingPropertiesForKeys: nil)) ?? [] {
            for entry in (try? fm.contentsOfDirectory(at: user, includingPropertiesForKeys: nil)) ?? [] {
                guard let target = try? fm.destinationOfSymbolicLink(atPath: entry.path),
                      target.hasPrefix(fm.homeDirectoryForCurrentUser.path),
                      !target.hasPrefix(root.path) else { continue }
                try fm.removeItem(at: entry) // rimuove il collegamento, non la destinazione
                try fm.createDirectory(at: entry, withIntermediateDirectories: false)
                try Data().write(to: entry.appendingPathComponent(".stranslator"))
            }
        }
    }

    // MARK: Avvio

    func launch(appID: String? = nil) async throws {
        guard isReady else { throw BridgeError.message(L("Completa prima l'installazione.")) }
        if let appID, !Self.isValidAppID(appID) { throw BridgeError.message(L("ID gioco non valido: %@", appID)) }
        if isRunning {
            // Un secondo avvio passa la richiesta allo Steam già aperto. La grafica resta quella in uso.
            // Senza un gioco, riporta davanti la finestra di Steam: non ha un'icona nel Dock.
            if let appID, VideoFix.games.contains(appID) { try setVideoFix(true) }
            try updatePlist(["Program Flags": appID.map(launchFlags) ?? "steam://open/main"])
            try await run("/usr/bin/open", ["-n", wrapper.path], log: "launch.log")
            return
        }
        try hideEnvironment()
        let profile = loadSettings().profile(for: appID)
        try prepareFixes(for: appID, profile: profile)
        try apply(profile, flags: appID.map(launchFlags) ?? "")
        try await run("/usr/bin/open", [wrapper.path], log: "launch.log")
    }

    func forceStop() async throws {
        try await runLauncher(["WSS-wineserverkill"], log: "stop.log")
    }

    func installedGames() -> [Game] {
        let apps = steamDir.appendingPathComponent("steamapps")
        let files = (try? fm.contentsOfDirectory(at: apps, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.lastPathComponent.hasPrefix("appmanifest_") && $0.pathExtension == "acf" }
            .compactMap { (try? String(contentsOf: $0, encoding: .utf8)).flatMap(Self.parseManifest) }
            .filter { $0.id != "228980" } // Steamworks Common Redistributables
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func manifestValue(_ key: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "(?im)^\\s*\"\(key)\"\\s+\"([^\"]*)\""),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    static func parseManifest(_ text: String) -> Game? {
        guard let id = manifestValue("appid", in: text), !id.isEmpty, let name = manifestValue("name", in: text) else { return nil }
        return Game(id: id, name: name)
    }

    /// Sposta tutto nel Cestino: recuperabile finché non viene svuotato.
    func uninstall() throws {
        guard !isRunning else { throw BridgeError.message(L("Chiudi prima Steam per Windows.")) }
        try fm.trashItem(at: root, resultingItemURL: nil)
        for app in shortcuts().values { try fm.trashItem(at: app, resultingItemURL: nil) }
    }

    // MARK: Utilità

    private func runLauncher(_ arguments: [String], log: String) async throws {
        let macOS = wrapper.appendingPathComponent("Contents/MacOS")
        guard let launcher = ["Sikarugir", "launcher"].map({ macOS.appendingPathComponent($0) })
            .first(where: { fm.isExecutableFile(atPath: $0.path) }) else {
            throw BridgeError.message(L("Componente di avvio mancante nell'ambiente."))
        }
        do {
            try await run(launcher.path, arguments, log: log)
        } catch {
            // Annullando, i processi Wine figli resterebbero attivi: li chiude un task indipendente.
            if Task.isCancelled, arguments != ["WSS-wineserverkill"] {
                await Task.detached { try? await self.run(launcher.path, ["WSS-wineserverkill"], log: "stop.log") }.value
            }
            throw error
        }
    }

    private func run(_ executable: String, _ arguments: [String], log: String) async throws {
        try Task.checkCancellation()
        try fm.createDirectory(at: logs, withIntermediateDirectories: true)
        let logURL = logs.appendingPathComponent(log)
        if !fm.fileExists(atPath: logURL.path) { fm.createFile(atPath: logURL.path, contents: nil) }
        let handle = try FileHandle(forWritingTo: logURL)
        try handle.seekToEnd()
        defer { try? handle.close() }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = handle
        process.standardError = handle
        let status: Int32 = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
                do { try process.run() } catch {
                    process.terminationHandler = nil
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
        try Task.checkCancellation()
        guard status == 0 else {
            throw BridgeError.message(L("%@ è terminato con errore %@. Dettagli in %@.", (executable as NSString).lastPathComponent, String(status), log))
        }
    }

    private func fetch(_ component: Component, report: @escaping Report) async throws -> URL {
        let destination = downloads.appendingPathComponent(component.fileName)
        if fm.fileExists(atPath: destination.path) {
            if try Self.verify(destination, component) { return destination }
            try fm.removeItem(at: destination)
        }
        report(L("Scarico: %@", component.name), 0)
        let downloader = Downloader(destination: destination) { received in
            report(L("Scarico: %@", component.name), min(1, Double(received) / Double(max(1, component.bytes))))
        }
        try await downloader.start(component.url)
        guard try Self.verify(destination, component) else {
            try? fm.removeItem(at: destination)
            throw BridgeError.message(L("Verifica di sicurezza fallita per %@: il file è stato eliminato.", component.name))
        }
        return destination
    }

    private static func verify(_ file: URL, _ component: Component) throws -> Bool {
        guard let expected = component.sha256 else { return true }
        return try sha256(of: file) == expected
    }

    static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Download con avanzamento

final class Downloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let progress: @Sendable (Int64) -> Void
    private var continuation: CheckedContinuation<Void, Error>?
    private var moveError: Error?

    init(destination: URL, progress: @escaping @Sendable (Int64) -> Void) {
        self.destination = destination
        self.progress = progress
    }

    func start(_ url: URL) async throws {
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
        let task = session.downloadTask(with: url)
        defer { session.finishTasksAndInvalidate() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                task.resume()
            }
        } onCancel: { task.cancel() }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        progress(totalBytesWritten)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        do {
            if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw BridgeError.message(L("Il server ha risposto con errore %@.", String(http.statusCode)))
            }
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
        } catch { moveError = error }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let failure = error ?? moveError { continuation?.resume(throwing: failure) } else { continuation?.resume() }
        continuation = nil
    }
}
