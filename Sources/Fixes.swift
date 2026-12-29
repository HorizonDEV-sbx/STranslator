import CryptoKit
import Foundation

// MARK: - Correzioni per problemi noti dei giochi
//
// Ogni correzione controlla di agire sul file esatto per cui è stata scritta
// e si annulla in modo esatto.

enum VideoFixState: Equatable { case original, patched, unknown }

/// Video dei giochi Unreal Engine (Electra/WMF): su Mac il decodificatore H.264 di Wine
/// restituisce i fotogrammi come texture D3D11 NV12, che DXMT e D3DMetal non sanno creare,
/// quindi i video restano neri o invisibili (es. Femme in Drunken Goddess Reflux).
/// La correzione fa dichiarare al decodificatore MF_SA_D3D_AWARE e MF_SA_D3D11_AWARE = 0,
/// così i fotogrammi arrivano in memoria normale. È la stessa modifica della correzione
/// "Unreal Engine videos" usata con CrossOver, adattata a questo motore.
enum VideoFix {
    /// winegstreamer.dll a 64 bit del motore WS12WineSikarugir10.0_8.
    static let originalSHA = "49a9b6b36df06fe1bbfa74862824025417c0fc5a44806ea474448885de44d5be"
    static let patchedSHA = "56db490c692078054e87b16ce03dce18dc311be0839dade9c0948f17733f1dad"
    /// Byte immediato di `mov r8d, 1` (41 b8 01 00 00 00) prima di IMFAttributes::SetUINT32:
    /// D3D_AWARE e D3D11_AWARE nel decodificatore video generico e in quello H.264.
    static let offsets = [0x3526d, 0x35291, 0x36c22, 0x36c42]
    /// Giochi per cui la correzione si attiva da sola quando li avvii da STranslator.
    static let games: Set<String> = ["4150720"]

    static func setting(_ data: Data, to value: UInt8) throws -> Data {
        var bytes = [UInt8](data)
        for offset in offsets {
            guard offset + 4 < bytes.count, bytes[offset - 2] == 0x41, bytes[offset - 1] == 0xb8,
                  bytes[offset] == (value == 0 ? 1 : 0), bytes[offset + 1 ... offset + 3] == [0, 0, 0] else {
                throw BridgeError.message(L("winegstreamer.dll non ha il contenuto atteso: correzione non applicata."))
            }
            bytes[offset] = value
        }
        return Data(bytes)
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// DLSS → MetalFX con D3DMetal: l'SDK NVIDIA NGX dei giochi cerca nvngx.dll tramite questa chiave.
/// Senza, l'opzione DLSS non compare (Sikarugir issue 314).
enum NGXFix {
    static let section = "[System\\\\ControlSet001\\\\Services\\\\nvlddmkm\\\\NGXCore]"
    static let value = "\"NGXPath\"=\"C:\\\\Windows\\\\System32\""
}

/// Componenti Microsoft reinstallati a ogni avvio.
enum RedistFix {
    /// I giochi Unreal Engine leggono la versione di msvcp140_2.dll in System32. Wine presenta al suo posto
    /// la propria copia, senza numero di versione, e il gioco rilancia ogni volta vc_redist.
    /// Così Wine usa le librerie Microsoft, se sono installate, altrimenti le proprie.
    static let overrides = "[Software\\\\Wine\\\\DllOverrides]"
    static let libraries = ["concrt140", "msvcp140", "msvcp140_1", "msvcp140_2", "msvcp140_atomic_wait",
                            "msvcp140_codecvt_ids", "vcruntime140", "vcruntime140_1"].map { "\"\($0)\"=\"native,builtin\"" }
    /// DXSETUP di DirectX 9 fallisce sotto Wine, che ha già le proprie librerie: Steam lo ripete finché non risulta eseguito.
    static let directX = "[Software\\\\Wow6432Node\\\\Valve\\\\Steam\\\\Apps\\\\CommonRedist\\\\DirectX\\\\Jun2010]"
    static let directXDone = "\"dxsetup\"=dword:00000001"
}

extension Bridge {
    var gstreamerDLL: URL {
        wrapper.appendingPathComponent("Contents/SharedSupport/wine/lib/wine/x86_64-windows/winegstreamer.dll")
    }
    var systemRegistry: URL { wrapper.appendingPathComponent("Contents/SharedSupport/prefix/system.reg") }

    var videoFixState: VideoFixState {
        guard let data = try? Data(contentsOf: gstreamerDLL) else { return .unknown }
        switch VideoFix.sha256(data) {
        case VideoFix.originalSHA: return .original
        case VideoFix.patchedSHA: return .patched
        default: return .unknown
        }
    }

    func setVideoFix(_ enabled: Bool) throws {
        let target: VideoFixState = enabled ? .patched : .original
        let state = videoFixState
        if state == target { return }
        guard state != .unknown else {
            throw BridgeError.message(L("La versione di winegstreamer.dll non è quella prevista: la correzione video vale solo per il motore Sikarugir 10.0_8."))
        }
        guard !isRunning else {
            throw BridgeError.message(L("Chiudi Steam per Windows prima di cambiare la correzione video."))
        }
        let changed = try VideoFix.setting(Data(contentsOf: gstreamerDLL), to: enabled ? 0 : 1)
        guard VideoFix.sha256(changed) == (enabled ? VideoFix.patchedSHA : VideoFix.originalSHA) else {
            throw BridgeError.message(L("Verifica della correzione video fallita: nessun file modificato."))
        }
        try changed.write(to: gstreamerDLL, options: .atomic)
    }

    var userRegistry: URL { systemRegistry.deletingLastPathComponent().appendingPathComponent("user.reg") }

    var hasNGXPath: Bool { registry(systemRegistry, NGXFix.section, contains: NGXFix.value) }
    func ensureNGXPath() throws { try addToRegistry(systemRegistry, NGXFix.section, [NGXFix.value]) }

    /// True se una sezione con questo nome contiene la riga.
    func registry(_ file: URL, _ section: String, contains line: String) -> Bool {
        guard let data = try? Data(contentsOf: file) else { return false }
        var inside = false
        for row in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
            if row.hasPrefix("[") { inside = row.lowercased().hasPrefix(section.lowercased()) } else if inside, row == line { return true }
        }
        return false
    }

    /// Aggiunge le righe che mancano: Wine unisce da solo le sezioni con lo stesso nome.
    /// Wine riscrive il registro mentre è aperto, quindi si modifica solo a Wine chiuso.
    func addToRegistry(_ file: URL, _ section: String, _ lines: [String]) throws {
        guard !isRunning, FileManager.default.fileExists(atPath: file.path) else { return }
        let missing = lines.filter { !registry(file, section, contains: $0) }
        guard !missing.isEmpty else { return }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        let time = Int(Date().timeIntervalSince1970)
        try handle.write(contentsOf: Data("\n\(section) \(time)\n\(missing.joined(separator: "\n"))\n".utf8))
    }

    /// Comando che carica la libreria per il Dock (Native/dock.m) nei processi Wine.
    func dockCommand() throws -> String {
        guard let source = Bundle.main.url(forResource: "dock", withExtension: "dylib") else { return "" }
        let fm = FileManager.default
        let library = wrapper.appendingPathComponent("Contents/SharedSupport/stranslator-dock.dylib")
        if !fm.contentsEqual(atPath: source.path, andPath: library.path) {
            // File nuovo e non sovrascritto: i processi già aperti usano ancora il precedente.
            try? fm.removeItem(at: library)
            try fm.copyItem(at: source, to: library)
        }
        return "export DYLD_INSERT_LIBRARIES='\(library.path.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    /// Correzioni da applicare prima di avviare Steam o un gioco.
    func prepareFixes(for appID: String?, profile: Profile) throws {
        if let appID, VideoFix.games.contains(appID) { try setVideoFix(true) }
        try addToRegistry(userRegistry, RedistFix.overrides, RedistFix.libraries)
        try addToRegistry(systemRegistry, RedistFix.directX, [RedistFix.directXDone])
        if profile.metalFX && profile.renderer == .d3dmetal { try ensureNGXPath() }
    }
}
