import AppKit
// Prova l'intero flusso con componenti finti, in una cartella temporanea: nessun download.
func check(_ ok: @autoclosure () throws -> Bool, _ name: String) rethrows {
    guard try ok() else { print("FALLITO: \(name)"); exit(1) }
    print("ok: \(name)")
}
func sh(_ script: String) throws {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/bash"); p.arguments = ["-ec", script]
    try p.run(); p.waitUntilExit(); if p.terminationStatus != 0 { throw BridgeError.message("sh") }
}
let fm = FileManager.default
let tmp = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(UUID().uuidString)
let src = tmp.appendingPathComponent("src"), root = tmp.appendingPathComponent("root con spazi")
try sh("""
mkdir -p '\(src.path)'/{t/Template-X.app/Contents/{MacOS,SharedSupport},e/wswine.bundle}; cd '\(src.path)'
plutil -create xml1 t/Template-X.app/Contents/Info.plist
plutil -insert CFBundleVersion -string keep t/Template-X.app/Contents/Info.plist
echo 'wine finto' > e/wswine.bundle/version
cat > t/Template-X.app/Contents/MacOS/Sikarugir <<'S'
#!/bin/bash
C="$(cd "$(dirname "$0")/.." && pwd)"
case "$1" in
 WSS-wineprefixcreate) mkdir -p "$C/drive_c/Program Files" "$C/drive_c/Program Files (x86)" "$C/drive_c/users/u"; ln -s "$HOME/Documents" "$C/drive_c/users/u/Documents";;
 "") [ "$(plutil -extract 'Program Flags' raw "$C/Info.plist")" = /S ] && [ -f "$C/drive_c$(plutil -extract 'Program Name and Path' raw "$C/Info.plist")" ] || exit 3; mkdir -p "$C/drive_c/Program Files (x86)/Steam/steamapps"; touch "$C/drive_c/Program Files (x86)/Steam/steam.exe";;
esac
S
chmod +x t/Template-X.app/Contents/MacOS/Sikarugir
tar -cJf t.tar.xz -C t Template-X.app; tar -cJf e.tar.xz -C e wswine.bundle; printf MZxx > SteamSetup.exe
""")
func component(_ file: String, hash: String? = nil) throws -> Component {
    let url = src.appendingPathComponent(file)
    return Component(name: file, url: url, sha256: try hash ?? Bridge.sha256(of: url), bytes: 1000)
}
func plist(_ b: Bridge) throws -> [String: Any] {
    try PropertyListSerialization.propertyList(from: Data(contentsOf: b.wrapper.appendingPathComponent("Contents/Info.plist")), format: nil) as! [String: Any]
}

let bad = Bridge(root: tmp.appendingPathComponent("bad"), template: try component("t.tar.xz", hash: "00"), wine: try component("e.tar.xz"), steam: try component("SteamSetup.exe"))
do { try await bad.install { _, _ in }; check(false, "hash errato rifiutato") } catch {
    check(error.localizedDescription.contains("sicurezza") && !bad.isAssembled, "hash errato rifiutato")
    check(try! fm.contentsOfDirectory(atPath: bad.downloads.path).isEmpty, "file non verificato eliminato")
}

let b = Bridge(root: root, template: try component("t.tar.xz"), wine: try component("e.tar.xz"), steam: try component("SteamSetup.exe"))
try await b.install { _, _ in }
check(b.isReady, "installazione completa")
try check((try plist(b)["Program Name and Path"] as? String)?.hasSuffix("Steam.exe") == true && plist(b)["Program Flags"] as? String == "", "avvio impostato su Steam")
check(fm.fileExists(atPath: b.wrapper.appendingPathComponent("Contents/SharedSupport/wine/version").path), "motore al suo posto")
let docs = b.driveC.appendingPathComponent("users/u/Documents")
check((try? fm.destinationOfSymbolicLink(atPath: docs.path)) == nil, "Documenti isolati")
check(fm.fileExists(atPath: fm.homeDirectoryForCurrentUser.appendingPathComponent("Documents").path), "Documenti reali intatti")
try check(try plist(b)["D3DMETAL"] as? Int == 1 && plist(b)["CFBundleVersion"] as? String == "keep", "configurazione unita")
try await b.install { _, _ in }
check(b.isReady, "reinstallazione ripetibile")

try b.apply(Profile(renderer: .dxmt, hud: true, metalFX: true), flags: "-applaunch 10")
let p = try plist(b)
check(p["D3DMETAL"] as? Int == 0 && p["DXVK"] as? Int == 0 && p["METAL_HUD"] as? Int == 1
      && p["CLI Custom Commands"] as? String == "" && p["Program Flags"] as? String == "-applaunch 10", "profilo DXMT")
var settings = Settings(); settings.games["10"] = Profile(renderer: .dxvk)
try b.save(settings)
check(b.loadSettings().profile(for: "10").renderer == .dxvk && b.loadSettings().profile(for: "11").renderer == .d3dmetal, "profili per gioco")
let apps = b.steamDir.appendingPathComponent("steamapps")
try "\"AppState\"\n{\n\t\"appid\"\t\t\"10\"\n\t\"name\"\t\t\"Gioco di Prova\"\n}".write(to: apps.appendingPathComponent("appmanifest_10.acf"), atomically: true, encoding: .utf8)
check(b.installedGames() == [Game(id: "10", name: "Gioco di Prova")], "elenco giochi")
do { try await b.launch(appID: "10 -x"); check(false, "ID non valido rifiutato") } catch { check(error.localizedDescription.contains("ID"), "ID non valido rifiutato") }

// Correzione video: dati sintetici, file sconosciuto, DLL vero (copiato, se presente)
var synthetic = [UInt8](repeating: 0x90, count: 0x40000)
for o in VideoFix.offsets { synthetic.replaceSubrange(o - 2 ... o + 3, with: [0x41, 0xb8, 1, 0, 0, 0]) }
let on = try VideoFix.setting(Data(synthetic), to: 0)
try check(try VideoFix.setting(on, to: 1) == Data(synthetic) && on != Data(synthetic), "correzione video reversibile")
check((try? VideoFix.setting(on, to: 0)) == nil && (try? VideoFix.setting(Data(count: 16), to: 0)) == nil, "contenuto inatteso rifiutato")
let dll = b.gstreamerDLL
try fm.createDirectory(at: dll.deletingLastPathComponent(), withIntermediateDirectories: true)
try Data("sconosciuto".utf8).write(to: dll)
check(b.videoFixState == .unknown && (try? b.setVideoFix(true)) == nil && (try? String(contentsOf: dll, encoding: .utf8)) == "sconosciuto", "DLL sconosciuto non toccato")
let real = Bridge().gstreamerDLL
if let hash = try? VideoFix.sha256(Data(contentsOf: real)), [VideoFix.originalSHA, VideoFix.patchedSHA].contains(hash) {
    try fm.removeItem(at: dll); try fm.copyItem(at: real, to: dll)
    try b.setVideoFix(false)
    try b.setVideoFix(true)
    check(b.videoFixState == .patched, "DLL vero corretto")
    try b.prepareFixes(for: "4150720", profile: Profile())
    try b.setVideoFix(false)
    check(b.videoFixState == .original, "DLL vero ripristinato identico")
    try b.prepareFixes(for: "4150720", profile: Profile())
    check(b.videoFixState == .patched, "correzione automatica per Drunken Goddess Reflux")
} else { print("saltato: DLL vero non disponibile") }

// Correzione DLSS → MetalFX
try fm.createDirectory(at: b.systemRegistry.deletingLastPathComponent(), withIntermediateDirectories: true)
try "WINE REGISTRY Version 2\n".write(to: b.systemRegistry, atomically: true, encoding: .utf8)
try b.prepareFixes(for: nil, profile: Profile(renderer: .dxmt, metalFX: true))
check(!b.hasNGXPath, "NGXPath non aggiunto senza D3DMetal")
try b.prepareFixes(for: nil, profile: Profile(renderer: .d3dmetal, metalFX: true))
try b.ensureNGXPath()
let reg = try String(contentsOf: b.systemRegistry, encoding: .utf8)
check(reg.components(separatedBy: "nvlddmkm\\\\NGXCore]").count == 2 && reg.contains("\"NGXPath\"=\"C:\\\\Windows\\\\System32\""), "NGXPath aggiunto una volta")

// Componenti Microsoft
try "WINE REGISTRY Version 2\n\n[Software\\\\Wine\\\\DllOverrides] 1\n\"msvcp140\"=\"native,builtin\"\n".write(to: b.userRegistry, atomically: true, encoding: .utf8)
try b.prepareFixes(for: nil, profile: Profile()); try b.prepareFixes(for: nil, profile: Profile())
let user = try String(contentsOf: b.userRegistry, encoding: .utf8), system = try String(contentsOf: b.systemRegistry, encoding: .utf8)
check(RedistFix.libraries.allSatisfy { user.components(separatedBy: $0).count == 2 } && user.contains("[Software\\\\Wine\\\\DllOverrides]"), "librerie Microsoft preferite, scritte una volta")
check(system.components(separatedBy: "DirectX\\\\Jun2010]").count == 2 && system.contains("\"dxsetup\"=dword:00000001"), "DirectX segnato come installato una volta")

// Anti-cheat
let protected = apps.appendingPathComponent("common/Protetto")
try fm.createDirectory(at: protected.appendingPathComponent("Binaries/Win64/BattlEye"), withIntermediateDirectories: true)
try "\"AppState\"\n{\n\t\"appid\"\t\"271590\"\n\t\"name\"\t\"P\"\n\t\"installdir\"\t\"Protetto\"\n}".write(to: apps.appendingPathComponent("appmanifest_271590.acf"), atomically: true, encoding: .utf8)
check(b.antiCheat(for: "271590") == "BattlEye" && b.antiCheat(for: "10") == nil, "anti-cheat riconosciuto")
check(b.launchFlags("271590") == "-applaunch 271590", "anti-cheat attivo se non si sceglie altro")
settings.withoutAntiCheat = ["271590", "10"]; try b.save(settings)
check(b.launchFlags("271590") == "-applaunch 271590 -nobattleye" && b.launchFlags("10") == "-applaunch 10", "avvio senza anti-cheat solo dove è previsto")
let oldSettings = try JSONDecoder().decode(Settings.self, from: Data(#"{"games":{},"general":{"hud":true,"metalFX":false,"renderer":"dxmt"}}"#.utf8))
check(oldSettings.general.renderer == .dxmt && oldSettings.withoutAntiCheat == nil, "impostazioni delle versioni precedenti conservate")
try fm.removeItem(at: apps.appendingPathComponent("appmanifest_271590.acf"))

// Collegamenti ai giochi
let links = tmp.appendingPathComponent("Applicazioni finte"), stub = tmp.appendingPathComponent("L'app/STranslator.app")
try fm.createDirectory(at: links.appendingPathComponent("Gioco- di Prova.app"), withIntermediateDirectories: true)
try sh("mkdir -p \"$0\"".replacingOccurrences(of: "$0", with: stub.appendingPathComponent("Contents/MacOS").path))
try "#!/bin/bash\necho \"$@\" > \"\(tmp.path)/args\"\n".write(to: stub.appendingPathComponent("Contents/MacOS/STranslator"), atomically: true, encoding: .utf8)
try sh("chmod +x \"\(stub.path)/Contents/MacOS/STranslator\"")
b.shortcutFolders = [links]
let game = Game(id: "10", name: "Gioco: di Prova")
try b.addShortcut(for: game, launcher: stub); try b.addShortcut(for: game, launcher: stub)
let link = b.shortcuts()["10"]
check(b.shortcuts().count == 1 && link?.lastPathComponent == "Gioco- di Prova (Steam Windows).app", "collegamento creato una volta, senza toccare un'app omonima")
try sh("open -W \"\(link!.path)\"")
check((try? String(contentsOf: tmp.appendingPathComponent("args"), encoding: .utf8)) == "--launch 10 --alert\n", "il collegamento chiama STranslator con l'ID giusto")
try fm.removeItem(at: tmp.appendingPathComponent("args"))
check((try? b.addShortcut(for: Game(id: "1; rm", name: "x"), launcher: stub)) == nil, "collegamento con ID non valido rifiutato")
try b.renameShortcut(for: "10", to: "Il mio: gioco")
let renamed = b.shortcuts()["10"]!
func linkInfo(_ key: String) -> String? { NSDictionary(contentsOf: b.shortcuts()["10"]!.appendingPathComponent("Contents/Info.plist"))?[key] as? String }
check(renamed.lastPathComponent == "Il mio- gioco.app" && linkInfo("CFBundleDisplayName") == "Il mio: gioco", "collegamento rinominato")
try b.renameShortcut(for: "10", to: "IL MIO- GIOCO")
check(b.shortcuts()["10"]?.lastPathComponent == "IL MIO- GIOCO.app", "cambio di sole maiuscole")
check((try? b.renameShortcut(for: "10", to: "Gioco- di Prova")) == nil && b.shortcuts()["10"]?.lastPathComponent == "IL MIO- GIOCO.app", "nome già usato rifiutato")
let picture = URL(fileURLWithPath: "/System/Applications/Calculator.app/Contents/Resources/AppIcon.icns")
try b.setShortcutIcon(for: "10", image: picture, launcher: stub)
let firstIcon = b.shortcutIcon(for: b.shortcuts()["10"]!)!
check((NSImage(contentsOf: firstIcon)?.representations.map(\.pixelsWide).max() ?? 0) == 512, "icona personalizzata")
try Data("non un'immagine".utf8).write(to: tmp.appendingPathComponent("falsa.png"))
check((try? b.setShortcutIcon(for: "10", image: tmp.appendingPathComponent("falsa.png"), launcher: stub)) == nil
      && b.shortcutIcon(for: b.shortcuts()["10"]!) == firstIcon && fm.fileExists(atPath: firstIcon.path), "immagine non valida rifiutata, icona conservata")
let cover = b.steamDir.appendingPathComponent("appcache/librarycache/10/abc")
try fm.createDirectory(at: cover, withIntermediateDirectories: true)
try sh("sips -s format jpeg '\(picture.path)' --out '\(cover.path)/library_600x900.jpg' >/dev/null")
try b.setShortcutIcon(for: "10", image: nil, launcher: stub)
check(b.shortcutIcon(for: b.shortcuts()["10"]!) != firstIcon && !fm.fileExists(atPath: firstIcon.path)
      && fm.fileExists(atPath: b.shortcutIcon(for: b.shortcuts()["10"]!)!.path), "copertina ripristinata")
try sh("open -W \"\(b.shortcuts()["10"]!.path)\"")
check((try? String(contentsOf: tmp.appendingPathComponent("args"), encoding: .utf8)) == "--launch 10 --alert\n", "il collegamento modificato si apre ancora")

let shell = try String(contentsOf: b.shortcuts()["10"]!.appendingPathComponent("Contents/MacOS/avvia"), encoding: .utf8)
try shell.write(to: tmp.appendingPathComponent("avvia"), atomically: true, encoding: .utf8)
try sh("bash -n '\(tmp.path)/avvia'")

// Lingue
check(Localization.match(["it-IT"]) == "it" && Localization.match(["pt-PT"]) == "pt-BR" && Localization.match(["zh-Hans-CN", "en"]) == "zh-Hans"
      && Localization.match(["nl-NL", "de-AT"]) == "de" && Localization.match(["nl-NL"]) == "en" && Localization.match(["zh-Hant-TW"]) == "en", "scelta della lingua")
check(L("Gioca a %@", "100% %@") == "Gioca a 100% %@", "valori inseriti nei testi")

// Ambiente nascosto
check(b.wrapper.path.contains("/.ambiente/"), "nuova installazione nascosta")
for (version, place) in [("0.1.0", "SteamWindows.app"), ("0.3.0", ".ambiente/SteamWindows.app")] {
    let oldPlace = b.root.appendingPathComponent(place)
    try fm.moveItem(at: b.wrapper, to: oldPlace)
    check(b.isReady && b.wrapper.path == oldPlace.path, "ambiente della \(version) riconosciuto")
    try b.hideEnvironment()
    check(b.isReady && !fm.fileExists(atPath: oldPlace.path) && b.wrapper.path.hasSuffix("/.ambiente/Windows.app"), "ambiente della \(version) spostato")
}

check(Bridge.fileName("../a/b", fallback: "1") == "-a-b" && Bridge.fileName("...", fallback: "1") == "Gioco 1", "nomi di file sicuri")

// Aggiornamenti
check(Updater.isNewer("0.10.0", than: "0.9.1") && !Updater.isNewer("0.2.0", than: "0.2.0") && !Updater.isNewer("0.1.9", than: "0.2"), "confronto versioni")
func bundle(_ path: URL, _ version: String) throws {
    try sh("""
    mkdir -p "\(path.path)/Contents/MacOS"; cp /usr/bin/true "\(path.path)/Contents/MacOS/STranslator"
    plutil -create xml1 "\(path.path)/Contents/Info.plist"
    plutil -insert CFBundleIdentifier -string local.stranslator.app "\(path.path)/Contents/Info.plist"
    plutil -insert CFBundleExecutable -string STranslator "\(path.path)/Contents/Info.plist"
    plutil -insert CFBundleShortVersionString -string \(version) "\(path.path)/Contents/Info.plist"
    codesign --force -s - "\(path.path)" 2>/dev/null
    """)
}
let feedDir = tmp.appendingPathComponent("feed"), installed = tmp.appendingPathComponent("inst/STranslator.app")
try bundle(installed, "0.1.0"); try bundle(feedDir.appendingPathComponent("STranslator.app"), "0.3.0")
let zip = feedDir.appendingPathComponent("STranslator-0.3.0.zip")
try sh("cd '\(feedDir.path)'; ditto -c -k --keepParent STranslator.app '\(zip.lastPathComponent)'")
func installedVersion() -> String? { NSDictionary(contentsOf: installed.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String }
func feed(tag: String = "v0.3.0", url: String? = nil, digest: String) throws -> Data {
    try JSONSerialization.data(withJSONObject: ["tag_name": tag, "assets": [["name": "STranslator-0.3.0.zip", "browser_download_url": url ?? zip.absoluteString, "digest": digest]]])
}
let digest = "sha256:" + (try Bridge.sha256(of: zip))
var updater = Updater(feed: feedDir.appendingPathComponent("latest.json"), downloads: feedDir.absoluteString, app: installed, current: "0.1.0")
try feed(digest: digest).write(to: updater.feed)
try check(try updater.parse(feed(url: "https://example.com/STranslator-0.3.0.zip", digest: digest)) == nil
    && updater.parse(feed(tag: "v0.3.0; x", digest: digest)) == nil && updater.parse(feed(digest: "sha256:0")) == nil, "release non attendibile rifiutata")
let release = try await updater.check()!
func refused(_ r: Release) async -> Bool { do { try await updater.install(r); return false } catch { return installedVersion() == "0.1.0" } }
let badHash = await refused(Release(version: "0.3.0", url: release.url, sha256: String(repeating: "0", count: 64)))
check(badHash, "aggiornamento con hash errato rifiutato")
let badVersion = await refused(Release(version: "0.4.0", url: release.url, sha256: release.sha256))
check(badVersion, "aggiornamento con versione diversa rifiutato")
try sh("cd '\(feedDir.path)'; echo x > STranslator.app/Contents/MacOS/extra; ditto -c -k --keepParent STranslator.app alterato.zip")
let altered = feedDir.appendingPathComponent("alterato.zip")
let badSignature = await refused(Release(version: "0.3.0", url: altered, sha256: try Bridge.sha256(of: altered)))
check(badSignature, "aggiornamento con firma non valida rifiutato")
try await updater.install(release)
check(installedVersion() == "0.3.0", "aggiornamento installato")
updater.current = "0.3.0"
let none = try await updater.check()
check(none == nil, "nessun aggiornamento se già attuale")

check(!b.isRunning, "nessun processo attivo")
let fake = b.wrapper.appendingPathComponent("Contents/SharedSupport/wine/wineserver")
try sh("echo 'int sleep(int);int main(){sleep(60);}' > '\(src.path)/s.c'; clang -w '\(src.path)/s.c' -o '\(fake.path)'")
let proc = Process(); proc.executableURL = fake; try proc.run(); usleep(300_000)
check(b.isRunning && !b.isOtherWineRunning, "processo proprio rilevato")
check(Bridge(root: tmp.appendingPathComponent("altro")).isOtherWineRunning, "altro Wine rilevato")
proc.terminate(); proc.waitUntilExit()
print("TUTTI I TEST SUPERATI")
