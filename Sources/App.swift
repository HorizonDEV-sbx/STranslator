import AppKit
import SwiftUI

@main
enum Main {
    static func main() async {
        // Uso da script: STranslator --launch [AppID] [--alert], STranslator --update
        let arguments = CommandLine.arguments
        if arguments.contains("--update") { await update(); return }
        guard let index = arguments.firstIndex(of: "--launch") else { STranslatorApp.main(); return }
        do {
            let next = arguments.indices.contains(index + 1) ? arguments[index + 1] : nil
            try await Bridge().launch(appID: next == "--alert" ? nil : next)
        } catch {
            if arguments.contains("--alert") { alert(error.localizedDescription) }
            fail(error)
        }
    }

    private static func update() async {
        do {
            let updater = Updater()
            guard let release = try await updater.check() else { print(L("STranslator %@ è aggiornato.", updater.current)); return }
            try await updater.install(release)
            print(L("Installata la versione %@.", release.version))
        } catch { fail(error) }
    }

    private static func fail(_ error: Error) -> Never {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        exit(1)
    }

    /// Per i collegamenti in Applicazioni, che non hanno una finestra.
    private static func alert(_ message: String) {
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApplication.shared.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("Il gioco non è stato avviato")
        alert.informativeText = message
        alert.runModal()
    }
}

struct STranslatorApp: App {
    @StateObject private var model = Model()
    var body: some Scene {
        Window("STranslator", id: "main") {
            ContentView().environmentObject(model).frame(minWidth: 760, minHeight: 540)
        }
        .defaultSize(width: 980, height: 700)
        .commands {
            CommandGroup(after: .appInfo) {
                Button(L("Cerca aggiornamenti…")) { model.selection = .settings; model.checkForUpdates() }.disabled(model.updating || !model.ready)
            }
            CommandGroup(replacing: .appSettings) {
                Button(L("Impostazioni…")) { model.selection = .settings }.keyboardShortcut(",").disabled(!model.ready)
            }
        }
    }
}
