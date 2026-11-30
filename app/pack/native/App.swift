// Quakes on Mac: the pack's app. Its window is the pack's on the launcher kit (app/kit,
// app/games/pack, and the four games' own folders); this file is what is the app's own: its
// name, the one window, what quitting does, and the updater's menu item.
//
// The backend is the bundle's own, and only that: Contents/Resources/qom.zsh with what it needs
// beside it (the games' files, the engine's components, the two native games' bundles in
// Games/). Nothing in the environment can point the app at another one.

import AppKit
import SwiftUI

let appName = "Quakes on Mac"
let appBundleID = "cz.jandrly.quakesonmac"

@MainActor
enum PackApp {
  // the backend this copy of the app carries
  static var script: URL {
    (Bundle.main.resourceURL ?? URL(fileURLWithPath: "/")).appendingPathComponent("qom.zsh")
  }

  static let model = PackModel(appName: appName, script: script)
}

final class AppDelegate: NSObject, NSApplicationDelegate {
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

  // Quitting: the model decides (it asks about an install that is under way) and tells the
  // backend that this app's window is gone. What becomes of Steam is the backend's rule.
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    PackApp.model.quit { yes in NSApp.reply(toApplicationShouldTerminate: yes) }
    return .terminateLater
  }
}

struct QuakesOnMacApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
  @ObservedObject private var model = PackApp.model
  @StateObject private var updates = Updates(appName: appName, bundleID: appBundleID)

  var body: some Scene {
    // No title bar: the header goes to the window's top edge, under the window's buttons, and
    // drags the window. Dark whatever the system's appearance is: the design has one.
    Window(appName, id: "main") {
      PackWindow(model: model, updates: updates.shown)
        .underTitleBar()
        .containerBackground(Theme.pack.bg, for: .window)
        .preferredColorScheme(.dark)
        .onAppear {
          model.start()
          model.windowOpened()
        }
    }
    .windowStyle(.hiddenTitleBar)
    .windowResizability(.contentSize)
    .windowBackgroundDragBehavior(.enabled)
    .defaultPosition(.center)
    .commands {
      CommandGroup(replacing: .newItem) {}
      CommandGroup(after: .appInfo) {
        Button("Check for Updates…") { updates.check() }
          .disabled(!updates.available)
      }
    }
  }
}

@main
enum Main {
  @MainActor static func main() {
    let arguments = CommandLine.arguments
    if let i = arguments.firstIndex(of: "--render"), i + 1 < arguments.count {
      PackRender.run(into: URL(fileURLWithPath: arguments[i + 1]))
    } else if let i = arguments.firstIndex(of: "--drive"), i + 2 < arguments.count {
      PackDrive.run(into: URL(fileURLWithPath: arguments[i + 1]), scenario: arguments[i + 2], script: PackApp.script)
    } else if arguments.contains("--backend") {
      // which backend this copy would run (for a test of the bundle: nothing else happens)
      print(PackApp.script.path)
    } else {
      Kit.registerFonts()
      QuakesOnMacApp.main()
    }
  }
}
