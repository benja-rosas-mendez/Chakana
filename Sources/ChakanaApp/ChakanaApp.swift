import AFPClient
import AppKit
import SwiftUI

@main
struct ChakanaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("Chakana", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 900, minHeight: 520)
        }
        .commands { ChakanaCommands(model: model) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Lets the app take focus when it is run straight from `swift run`, outside its bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct ChakanaCommands: Commands {
    @ObservedObject var model: AppModel

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button(localized("Connect to Time Capsule…", es: "Conectar al Time Capsule…")) {
                model.showConnect = true
            }
            .keyboardShortcut("k", modifiers: .command)
            Divider()
            Button(localized("Copy to Other Pane", es: "Copiar al otro panel")) { model.prepareCopy() }
                .keyboardShortcut(.f5, modifiers: [])
            Button(localized("Rename…", es: "Renombrar…")) { model.prepareRename() }
                .keyboardShortcut(.f6, modifiers: .shift)
            Button(localized("New Folder…", es: "Nueva carpeta…")) { model.prepareNewFolder() }
                .keyboardShortcut(.f7, modifiers: [])
            Button(localized("Delete…", es: "Borrar…")) { model.prepareDelete() }
                .keyboardShortcut(.f8, modifiers: [])
        }
        CommandGroup(after: .toolbar) {
            Button(localized("Refresh", es: "Actualizar")) { model.refreshBoth() }
                .keyboardShortcut("r", modifiers: .command)
            Button(localized("Show Hidden Files", es: "Mostrar archivos ocultos")) { model.toggleHidden() }
                .keyboardShortcut(".", modifiers: [.command, .shift])
        }
    }
}

extension KeyEquivalent {
    static let f5 = KeyEquivalent(Character(UnicodeScalar(UInt32(NSF5FunctionKey))!))
    static let f6 = KeyEquivalent(Character(UnicodeScalar(UInt32(NSF6FunctionKey))!))
    static let f7 = KeyEquivalent(Character(UnicodeScalar(UInt32(NSF7FunctionKey))!))
    static let f8 = KeyEquivalent(Character(UnicodeScalar(UInt32(NSF8FunctionKey))!))
}
