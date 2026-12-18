import Foundation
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
let real = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications/STranslator/SteamWindows.app/Contents/SharedSupport/wine/lib/wine/x86_64-windows/winegstreamer.dll")
if (try? VideoFix.sha256(Data(contentsOf: real))) == VideoFix.originalSHA {
    try fm.removeItem(at: dll); try fm.copyItem(at: real, to: dll)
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

check(!b.isRunning, "nessun processo attivo")
let fake = b.wrapper.appendingPathComponent("Contents/SharedSupport/wine/wineserver")
try sh("echo 'int sleep(int);int main(){sleep(60);}' > '\(src.path)/s.c'; clang -w '\(src.path)/s.c' -o '\(fake.path)'")
let proc = Process(); proc.executableURL = fake; try proc.run(); usleep(300_000)
check(b.isRunning && !b.isOtherWineRunning, "processo proprio rilevato")
check(Bridge(root: tmp.appendingPathComponent("altro")).isOtherWineRunning, "altro Wine rilevato")
proc.terminate(); proc.waitUntilExit()
print("TUTTI I TEST SUPERATI")
