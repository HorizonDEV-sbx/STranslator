import Foundation
import Security

// MARK: - Aggiornamento dell'app dalle release di GitHub

struct Release: Equatable {
    let version: String
    let url: URL
    let sha256: String
}

/// Cerca una versione più recente, la scarica, la controlla e sostituisce l'app.
/// La copia aperta continua a funzionare: la nuova versione parte al riavvio.
struct Updater {
    var feed = URL(string: "https://api.github.com/repos/HorizonDEV-sbx/STranslator/releases/latest")!
    /// Si scarica solo da qui, qualunque indirizzo indichi la risposta.
    var downloads = "https://github.com/HorizonDEV-sbx/STranslator/releases/download/"
    var app = Bundle.main.bundleURL
    var current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    static func isNewer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }

    /// nil se l'app è già aggiornata.
    func check() async throws -> Release? {
        var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw BridgeError.message(L("GitHub ha risposto con errore %@. Riprova più tardi.", String(http.statusCode)))
        }
        guard let release = try parse(data) else { throw BridgeError.message(L("La risposta di GitHub non è quella attesa.")) }
        return Self.isNewer(release.version, than: current) ? release : nil
    }

    func parse(_ data: Data) throws -> Release? {
        struct Response: Decodable {
            struct Asset: Decodable { let name: String, browser_download_url: URL, digest: String? }
            let tag_name: String, assets: [Asset]
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        let version = response.tag_name.hasPrefix("v") ? String(response.tag_name.dropFirst()) : response.tag_name
        guard version.range(of: "^[0-9]+(\\.[0-9]+)*$", options: .regularExpression) != nil,
              let asset = response.assets.first(where: { $0.name == "STranslator-\(version).zip" }),
              asset.browser_download_url.absoluteString.hasPrefix(downloads),
              let digest = asset.digest, digest.range(of: "^sha256:[0-9a-f]{64}$", options: .regularExpression) != nil else { return nil }
        return Release(version: version, url: asset.browser_download_url, sha256: String(digest.dropFirst(7)))
    }

    func install(_ release: Release) async throws {
        let fm = FileManager.default
        guard app.pathExtension == "app", !app.path.contains("/AppTranslocation/"),
              fm.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            throw BridgeError.message(L("Sposta STranslator nella cartella Applicazioni e riaprilo per poterlo aggiornare."))
        }
        // Sullo stesso disco dell'app, così la sostituzione è un'unica operazione.
        let work = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? fm.removeItem(at: work) }
        let zip = work.appendingPathComponent("aggiornamento.zip"), folder = work.appendingPathComponent("nuova")
        try await Downloader(destination: zip) { _ in }.start(release.url)
        guard try Bridge.sha256(of: zip) == release.sha256 else {
            throw BridgeError.message(L("Verifica di sicurezza fallita: l'aggiornamento scaricato non corrisponde a quello pubblicato."))
        }
        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-x", "-k", zip.path, folder.path]
            ditto.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do { try ditto.run() } catch { ditto.terminationHandler = nil; continuation.resume(throwing: error) }
        }
        let new = folder.appendingPathComponent("STranslator.app")
        guard status == 0, isValid(new, version: release.version) else {
            throw BridgeError.message(L("L'aggiornamento scaricato non è valido: STranslator non è stato modificato."))
        }
        try Task.checkCancellation()
        _ = try fm.replaceItemAt(app, withItemAt: new)
    }

    private func isValid(_ bundle: URL, version: String) -> Bool {
        guard let data = try? Data(contentsOf: bundle.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == "local.stranslator.app",
              info["CFBundleShortVersionString"] as? String == version else { return false }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(bundle as CFURL, [], &code) == errSecSuccess, let code else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures), nil) == errSecSuccess
    }

    /// Riapre l'app appena questo processo termina. Chi chiama deve poi chiudere l'app.
    func reopenAfterExit() throws {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open \"$2\"", "sh",
                           String(ProcessInfo.processInfo.processIdentifier), app.path]
        try shell.run()
    }
}
