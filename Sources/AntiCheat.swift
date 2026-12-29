import Foundation

// MARK: - Giochi con anti-cheat
//
// Easy Anti-Cheat, BattlEye ed EA Javelin non funzionano con Wine su Mac, quindi l'online protetto non è disponibile.
// STranslator non li modifica e non li aggira. Per alcuni giochi l'editore prevede un avvio senza anti-cheat,
// limitato alla storia o ai server non ufficiali: l'interruttore usa solo quello.

enum AntiCheat {
    /// Argomenti di Steam per l'avvio senza anti-cheat previsto dall'editore.
    static let launchWithout: [String: String] = [
        "271590": "-applaunch 271590 -nobattleye",   // Grand Theft Auto V Legacy, modalità Storia
        "3240220": "-applaunch 3240220 -nobattleye", // Grand Theft Auto V Enhanced, modalità Storia
        // Qui la scelta è una voce di avvio del gioco: Steam mostra la finestra per sceglierla.
        "2399830": "steam://launch/2399830/dialog",  // ARK: Survival Ascended
        "976730": "steam://launch/976730/dialog",    // Halo: The Master Chief Collection
    ]

    private static let files = [
        "easyanticheat": "Easy Anti-Cheat", "easyanticheat_eos": "Easy Anti-Cheat", "start_protected_game.exe": "Easy Anti-Cheat",
        "battleye": "BattlEye", "eaanticheat.installer.exe": "EA Javelin", "eaanticheat.gameservicelauncher.exe": "EA Javelin",
    ]

    /// Anti-cheat riconosciuto dai file del gioco, cercando solo nei primi livelli.
    static func detect(in folder: URL) -> String? {
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { return nil }
        for case let file as URL in files {
            if let name = Self.files[file.lastPathComponent.lowercased()] { return name }
            if files.level >= 4 { files.skipDescendants() }
        }
        return nil
    }
}

extension Bridge {
    func antiCheat(for appID: String) -> String? {
        let apps = steamDir.appendingPathComponent("steamapps")
        guard let text = try? String(contentsOf: apps.appendingPathComponent("appmanifest_\(appID).acf"), encoding: .utf8),
              let folder = Self.manifestValue("installdir", in: text), !folder.isEmpty, !folder.contains("..") else { return nil }
        return AntiCheat.detect(in: apps.appendingPathComponent("common/\(folder)"))
    }

    func launchFlags(_ appID: String) -> String {
        if loadSettings().withoutAntiCheat?.contains(appID) == true, let flags = AntiCheat.launchWithout[appID] { return flags }
        return "-applaunch \(appID)"
    }
}
