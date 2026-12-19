import AppKit
import ImageIO

// MARK: - Collegamenti ai giochi nella cartella Applicazioni
//
// Ogni collegamento è una piccola app che chiama `STranslator --launch <AppID>`.
// Il file `stranslator-gioco` contiene l'AppID e distingue i collegamenti dalle altre app:
// STranslator sostituisce o elimina solo quelli che lo contengono.

extension Bridge {
    private static let marker = "Contents/Resources/stranslator-gioco"

    /// /Applications, oppure ~/Applications per gli utenti non amministratori.
    static var defaultShortcutFolders: [URL] {
        [URL(fileURLWithPath: "/Applications"), FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
    }

    /// Collegamenti esistenti, per AppID.
    func shortcuts() -> [String: URL] {
        var found: [String: URL] = [:]
        for folder in shortcutFolders {
            for app in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where app.pathExtension == "app" {
                if let id = try? String(contentsOf: app.appendingPathComponent(Self.marker), encoding: .utf8), found[id] == nil { found[id] = app }
            }
        }
        return found
    }

    func addShortcut(for game: Game, launcher: URL = Bundle.main.bundleURL) throws {
        let fm = FileManager.default
        guard Self.isValidAppID(game.id) else { throw BridgeError.message("ID gioco non valido: \(game.id)") }
        guard !launcher.path.contains("/AppTranslocation/") else {
            throw BridgeError.message("Sposta STranslator nella cartella Applicazioni e riaprilo per creare i collegamenti.")
        }
        guard shortcuts()[game.id] == nil else { return }
        guard let folder = shortcutFolders.first(where: { fm.isWritableFile(atPath: $0.path) }) else {
            throw BridgeError.message("Non posso scrivere nella cartella Applicazioni.")
        }
        // Mai sopra un'altra app con lo stesso nome, per esempio la versione Mac del gioco.
        let name = Self.fileName(game.name, fallback: game.id)
        guard let destination = [name, "\(name) (Steam Windows)", "\(name) (\(game.id))"]
            .map({ folder.appendingPathComponent($0 + ".app") }).first(where: { !fm.fileExists(atPath: $0.path) }) else {
            throw BridgeError.message("In Applicazioni esiste già un'app di nome \(name).")
        }

        let work = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: folder, create: true)
        defer { try? fm.removeItem(at: work) }
        let app = work.appendingPathComponent("gioco.app")
        let resources = app.appendingPathComponent("Contents/Resources"), macOS = app.appendingPathComponent("Contents/MacOS")
        try fm.createDirectory(at: resources, withIntermediateDirectories: true)
        try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
        try Data(game.id.utf8).write(to: app.appendingPathComponent(Self.marker))

        let quoted = "'" + launcher.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let script = macOS.appendingPathComponent("avvia")
        try """
        #!/bin/bash
        # Creato da STranslator: avvia il gioco Steam \(game.id).
        for app in \(quoted) /Applications/STranslator.app; do
          [ -x "$app/Contents/MacOS/STranslator" ] && exec "$app/Contents/MacOS/STranslator" --launch \(game.id) --alert
        done
        exec /usr/bin/osascript -e 'display alert "STranslator non trovato" message "Rimetti STranslator nella cartella Applicazioni per avviare questo gioco."'

        """.write(to: script, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let icon = resources.appendingPathComponent("AppIcon.icns")
        if !writeIcon(for: game.id, to: icon) {
            try? fm.copyItem(at: launcher.appendingPathComponent("Contents/Resources/AppIcon.icns"), to: icon)
        }
        let info: [String: Any] = [
            "CFBundleExecutable": "avvia", "CFBundleIdentifier": "local.stranslator.game.\(game.id)",
            "CFBundleName": game.name, "CFBundleDisplayName": game.name, "CFBundleIconFile": "AppIcon",
            "CFBundlePackageType": "APPL", "CFBundleShortVersionString": "1.0", "CFBundleVersion": "1",
            "LSMinimumSystemVersion": "14.6", "LSUIElement": true, "LSArchitecturePriority": ["arm64"],
            "LSApplicationCategoryType": "public.app-category.games"
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Contents/Info.plist"))
        try fm.moveItem(at: app, to: destination)
    }

    /// Sposta il collegamento nel Cestino. Il gioco resta installato.
    func removeShortcut(for appID: String) throws {
        guard let app = shortcuts()[appID] else { return }
        try FileManager.default.trashItem(at: app, resultingItemURL: nil)
    }

    static func isValidAppID(_ id: String) -> Bool { !id.isEmpty && id.allSatisfy { $0.isASCII && $0.isNumber } }

    static func fileName(_ name: String, fallback: String) -> String {
        let parts = name.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters))
        let clean = parts.joined(separator: "-").trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespaces))
        return clean.isEmpty ? "Gioco \(fallback)" : String(clean.prefix(60))
    }

    /// Ricava l'icona dalla copertina che Steam ha già salvato sul disco.
    private func writeIcon(for appID: String, to file: URL) -> Bool {
        let cache = steamDir.appendingPathComponent("appcache/librarycache/\(appID)")
        let files = (FileManager.default.enumerator(at: cache, includingPropertiesForKeys: nil)?.allObjects as? [URL]) ?? []
        let names = ["library_600x900.jpg", "library_capsule.jpg", "library_header.jpg", "header.jpg"]
        guard let cover = names.lazy.compactMap({ name in files.first { $0.lastPathComponent == name } }).first,
              let source = CGImageSourceCreateWithURL(cover as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return false }
        let side = min(image.width, image.height)
        let sizes = [1024, 512, 256, 128, 32, 16]
        guard let square = image.cropping(to: CGRect(x: (image.width - side) / 2, y: (image.height - side) / 2, width: side, height: side)),
              let output = CGImageDestinationCreateWithURL(file as CFURL, "com.apple.icns" as CFString, sizes.count, nil) else { return false }
        for size in sizes {
            guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            let s = CGFloat(size) / 1024, tile = CGRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
            context.interpolationQuality = .high
            context.addPath(CGPath(roundedRect: tile, cornerWidth: 185 * s, cornerHeight: 185 * s, transform: nil))
            context.clip()
            context.draw(square, in: tile)
            guard let icon = context.makeImage() else { return false }
            CGImageDestinationAddImage(output, icon, nil)
        }
        return CGImageDestinationFinalize(output)
    }
}
