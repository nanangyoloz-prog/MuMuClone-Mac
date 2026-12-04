import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var onWillTerminate: (@MainActor () -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let cleanup = onWillTerminate {
            MainActor.assumeIsolated {
                cleanup()
            }
        }
        EngineClient.stopAllSync()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct MuMuCloneApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var client = EngineClient()
    @StateObject private var remapper = ShortcutRemapper()

    var body: some Scene {
        WindowGroup("MuMuClone-Mac") {
            ContentView(client: client, remapper: remapper)
                .onAppear {
                    appDelegate.onWillTerminate = { [weak remapper] in
                        remapper?.stop()
                    }
                }
        }
        .defaultSize(width: 1060, height: 700)
        .commands {
            CommandMenu("Clipboard") {
                Button("Paste dari Mac ke Emulator") {
                    if let inst = client.selectedInstance {
                        client.pasteFromMac(inst)
                    }
                }
                .keyboardShortcut("v", modifiers: [.command, .shift])
                .disabled(client.isBusy || client.selectedInstance?.running != true)

                Button("Kirim Clipboard Mac ke Emulator") {
                    if let inst = client.selectedInstance {
                        client.pushClipboardToAndroid(inst)
                    }
                }
                .keyboardShortcut("b", modifiers: [.command, .shift])
                .disabled(client.isBusy || client.selectedInstance?.running != true)

                Button("Salin Clipboard Emulator ke Mac") {
                    if let inst = client.selectedInstance {
                        client.pullClipboardFromAndroid(inst)
                    }
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(client.isBusy || client.selectedInstance?.running != true)
            }
        }
    }
}
