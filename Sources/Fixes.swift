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

    var hasNGXPath: Bool {
        guard let data = try? Data(contentsOf: systemRegistry) else { return false }
        return data.range(of: Data(NGXFix.section.utf8)) != nil
    }

    /// Aggiunge la chiave NGXPath. Wine riscrive system.reg mentre è aperto, quindi si modifica solo a Wine chiuso.
    func ensureNGXPath() throws {
        guard !hasNGXPath, !isRunning, FileManager.default.fileExists(atPath: systemRegistry.path) else { return }
        let handle = try FileHandle(forWritingTo: systemRegistry)
        defer { try? handle.close() }
        try handle.seekToEnd()
        let time = Int(Date().timeIntervalSince1970)
        try handle.write(contentsOf: Data("\n\(NGXFix.section) \(time)\n\(NGXFix.value)\n".utf8))
    }

    /// Correzioni da applicare prima di avviare Steam o un gioco.
    func prepareFixes(for appID: String?, profile: Profile) throws {
        if let appID, VideoFix.games.contains(appID) { try setVideoFix(true) }
        if profile.metalFX && profile.renderer == .d3dmetal { try ensureNGXPath() }
    }
}
