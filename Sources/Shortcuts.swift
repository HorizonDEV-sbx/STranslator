import AppKit
import ImageIO
import UniformTypeIdentifiers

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
        guard Self.isValidAppID(game.id) else { throw BridgeError.message(L("ID gioco non valido: %@", game.id)) }
        guard !launcher.path.contains("/AppTranslocation/") else {
            throw BridgeError.message(L("Sposta STranslator nella cartella Applicazioni e riaprilo per creare i collegamenti."))
        }
        guard shortcuts()[game.id] == nil else { return }
        guard let folder = shortcutFolders.first(where: { fm.isWritableFile(atPath: $0.path) }) else {
            throw BridgeError.message(L("Non posso scrivere nella cartella Applicazioni."))
        }
        // Mai sopra un'altra app con lo stesso nome, per esempio la versione Mac del gioco.
        let name = Self.fileName(game.name, fallback: game.id)
        guard let destination = [name, "\(name) (Steam Windows)", "\(name) (\(game.id))"]
            .map({ folder.appendingPathComponent($0 + ".app") }).first(where: { !fm.fileExists(atPath: $0.path) }) else {
            throw BridgeError.message(L("In Applicazioni esiste già un'app di nome %@.", name))
        }

        let work = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: folder, create: true)
        defer { try? fm.removeItem(at: work) }
        let app = work.appendingPathComponent("gioco.app")
        let resources = app.appendingPathComponent("Contents/Resources"), macOS = app.appendingPathComponent("Contents/MacOS")
        try fm.createDirectory(at: resources, withIntermediateDirectories: true)
        try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
        try Data(game.id.utf8).write(to: app.appendingPathComponent(Self.marker))

        func quote(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let script = macOS.appendingPathComponent("avvia")
        try """
        #!/bin/bash
        # Creato da STranslator: avvia il gioco Steam \(game.id).
        for app in \(quote(launcher.path)) /Applications/STranslator.app; do
          [ -x "$app/Contents/MacOS/STranslator" ] && exec "$app/Contents/MacOS/STranslator" --launch \(game.id) --alert
        done
        exec /usr/bin/osascript -e 'on run a' -e 'display alert (item 1 of a) message (item 2 of a)' -e 'end run' \(quote(L("STranslator non trovato"))) \(quote(L("Rimetti STranslator nella cartella Applicazioni per avviare questo gioco.")))

        """.write(to: script, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        writeDefaultIcon(for: game.id, launcher: launcher, to: resources.appendingPathComponent("AppIcon.icns"))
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

    /// Cambia il nome del collegamento. Non sovrascrive mai un'altra app.
    func renameShortcut(for appID: String, to name: String) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let app = shortcuts()[appID], !name.isEmpty else { return }
        let destination = app.deletingLastPathComponent().appendingPathComponent(Self.fileName(name, fallback: appID) + ".app")
        if destination.lastPathComponent != app.lastPathComponent {
            // Cambiare solo maiuscole e minuscole indica lo stesso file.
            let sameFile = destination.lastPathComponent.lowercased() == app.lastPathComponent.lowercased()
            guard sameFile || !FileManager.default.fileExists(atPath: destination.path) else {
                throw BridgeError.message(L("In Applicazioni esiste già un'app di nome %@.", destination.deletingPathExtension().lastPathComponent))
            }
            guard rename(app.path, destination.path) == 0 else {
                throw BridgeError.message(L("Non riesco a rinominare il collegamento: %@.", String(cString: strerror(errno))))
            }
        }
        try updateShortcut(destination, ["CFBundleName": name, "CFBundleDisplayName": name])
    }

    /// Usa un'immagine scelta dall'utente, oppure la copertina del gioco se `image` è nil.
    func setShortcutIcon(for appID: String, image: URL?, launcher: URL = Bundle.main.bundleURL) throws {
        guard let app = shortcuts()[appID] else { return }
        // Nome nuovo a ogni cambio: macOS conserva in memoria le icone in base al nome del file.
        let name = "Icona-\(UUID().uuidString.prefix(8))", old = shortcutIcon(for: app)
        let file = app.appendingPathComponent("Contents/Resources/\(name).icns")
        if let image {
            guard Self.writeIcon(from: image, to: file) else {
                try? FileManager.default.removeItem(at: file)
                throw BridgeError.message(L("Non riesco a leggere questa immagine. Usa un file PNG, JPEG, HEIC, WebP, ICO o ICNS."))
            }
        } else { writeDefaultIcon(for: appID, launcher: launcher, to: file) }
        try updateShortcut(app, ["CFBundleIconFile": name])
        if let old { try? FileManager.default.removeItem(at: old) }
    }

    func shortcutIcon(for app: URL) -> URL? {
        guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              let name = info["CFBundleIconFile"] as? String else { return nil }
        return app.appendingPathComponent("Contents/Resources/\(name).icns")
    }

    private func updateShortcut(_ app: URL, _ values: [String: Any]) throws {
        let file = app.appendingPathComponent("Contents/Info.plist")
        guard var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Any] else {
            throw BridgeError.message(L("Il collegamento è danneggiato: rimuovilo e crealo di nuovo."))
        }
        info.merge(values) { _, new in new }
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: file, options: .atomic)
        // Fa rileggere nome e icona a Finder, Dock e Spotlight.
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: app.path)
        LSRegisterURL(app as CFURL, true)
        NSWorkspace.shared.noteFileSystemChanged(app.path)
    }

    static func isValidAppID(_ id: String) -> Bool { !id.isEmpty && id.allSatisfy { $0.isASCII && $0.isNumber } }

    static func fileName(_ name: String, fallback: String) -> String {
        let parts = name.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters))
        let clean = parts.joined(separator: "-").trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespaces))
        return clean.isEmpty ? L("Gioco %@", fallback) : String(clean.prefix(60))
    }

    static let coverNames = ["library_600x900.jpg", "library_capsule.jpg"]

    /// Prima immagine disponibile tra quelle che Steam conserva per il gioco, a volte in sottocartelle.
    func artwork(for appID: String, _ names: [String]) -> URL? {
        let cache = steamDir.appendingPathComponent("appcache/librarycache/\(appID)")
        let files = (FileManager.default.enumerator(at: cache, includingPropertiesForKeys: nil)?.allObjects as? [URL]) ?? []
        return names.lazy.compactMap { name in files.first { $0.lastPathComponent == name } }.first
    }

    /// Copertina che Steam ha già salvato sul disco, altrimenti l'icona di STranslator.
    private func writeDefaultIcon(for appID: String, launcher: URL, to file: URL) {
        if let cover = artwork(for: appID, Self.coverNames + ["library_header.jpg", "header.jpg"]), Self.writeIcon(from: cover, to: file) { return }
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.copyItem(at: launcher.appendingPathComponent("Contents/Resources/AppIcon.icns"), to: file)
    }

    /// Immagini con trasparenza: usate intere. Le altre: ritagliate al centro in un quadrato con angoli arrotondati.
    static func writeIcon(from picture: URL, to file: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(picture as CFURL, nil) else { return false }
        // ICO e ICNS contengono più dimensioni: serve la più grande.
        let images = (0..<min(CGImageSourceGetCount(source), 32)).compactMap { index -> CGImage? in
            CGImageSourceCreateThumbnailAtIndex(source, index, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2048] as CFDictionary)
        }
        let sizes = [512, 256, 128, 32, 16]
        guard let image = images.max(by: { $0.width < $1.width }),
              let output = CGImageDestinationCreateWithURL(file as CFURL, UTType.icns.identifier as CFString, sizes.count, nil) else { return false }
        let whole = hasTransparentCorner(image)
        for size in sizes {
            guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            let s = CGFloat(size) / 1024
            let area = whole ? CGRect(x: 0, y: 0, width: size, height: size) : CGRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
            let w = CGFloat(image.width), h = CGFloat(image.height)
            let scale = whole ? min(area.width / w, area.height / h) : max(area.width / w, area.height / h)
            context.interpolationQuality = .high
            if !whole {
                context.addPath(CGPath(roundedRect: area, cornerWidth: 185 * s, cornerHeight: 185 * s, transform: nil))
                context.clip()
            }
            context.draw(image, in: CGRect(x: area.midX - w * scale / 2, y: area.midY - h * scale / 2, width: w * scale, height: h * scale))
            guard let icon = context.makeImage() else { return false }
            CGImageDestinationAddImage(output, icon, nil)
        }
        return CGImageDestinationFinalize(output)
    }

    private static func hasTransparentCorner(_ image: CGImage) -> Bool {
        var pixel: [UInt8] = [0, 0, 0, 0]
        guard let corner = image.cropping(to: CGRect(x: 0, y: 0, width: 1, height: 1)),
              let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        context.draw(corner, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        context.flush()
        return pixel[3] < 250
    }
}
