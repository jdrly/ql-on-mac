// QL on Mac: the Quake Live launcher's app. Its window is Quake Live's on the launcher kit
// (app/kit, app/games/ql), on the shared backend (scripts/qom.zsh, docs/platform.md); this file
// is what is the app's own: its name, the one window, what quitting does, the updater's menu
// item, and that this is the app whose update moves a 0.1.0 install.
//
// The backend is the bundle's own, and only that: Contents/Resources/qom.zsh with what it needs
// beside it (Quake Live's game file, the engine's components). Nothing in the environment can
// point the app at another one.

import AppKit
import SwiftUI

let appName = "QL on Mac"
let appBundleID = "cz.jandrly.qlonmac"
// the name this app's window goes by at the backend (which keeps Steam while an app's window is open)
let appWindowName = "quakelive"

@MainActor
enum QLApp {
  static var script: URL {
    (Bundle.main.resourceURL ?? URL(fileURLWithPath: "/")).appendingPathComponent("qom.zsh")
  }

  // The app's one model. With --window-check it is a fixed state: no backend runs.
  static let model: QuakeLivePlatformModel = {
    let model = WindowCheck.asked
      ? QuakeLivePlatformModel(appName: appName, previewStatus: Render.ready)
      : QuakeLivePlatformModel(appName: appName, script: script)
    QLApp.own(model)
    return model
  }()

  // What makes a Quake Live model this app's: it moves a 0.1.0 install (its own, of before the
  // update), and so it never asks the question the other apps ask about such an install.
  static func own(_ model: QuakeLivePlatformModel) {
    model.movesOldInstall = true
    model.asksAboutOldInstall = false
  }
}

struct MainView: View {
  @ObservedObject var model: QuakeLivePlatformModel
  @ObservedObject var updates: Updates

  var body: some View {
    QuakeLiveWindow(model: model, updates: updates.shown)
  }
}

// MARK: - The app

final class AppDelegate: NSObject, NSApplicationDelegate {
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

  // From a place macOS empties or made up for one launch the app does nothing but say so
  func applicationDidFinishLaunching(_ notification: Notification) {
    if !WindowCheck.asked, !AppPlace.checkAtStart(appName: appName) { NSApp.terminate(nil) }
  }

  // Quitting: the model decides (it asks about an install or a move that is under way) and tells
  // the backend that this app's window is gone. What becomes of Steam is the backend's rule:
  // it quits unless a game still runs or Steam downloads.
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    let model = QLApp.model
    guard !model.isPreview, model.loaded else { return .terminateNow }
    model.quit(app: appWindowName) { yes in NSApp.reply(toApplicationShouldTerminate: yes) }
    return .terminateLater
  }
}

struct QLonMacApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
  @ObservedObject private var model = QLApp.model
  @StateObject private var updates = Updates(appName: appName, bundleID: appBundleID)

  var body: some Scene {
    // No title bar: the game's picture goes to the window's top edge, under the window's
    // buttons, and the whole header drags the window. Dark whatever the system's appearance
    // is: the design has one.
    Window(appName, id: "main") {
      MainView(model: model, updates: updates)
        .underTitleBar()
        .containerBackground(Theme.ql.bg, for: .window)
        .preferredColorScheme(.dark)
        .onAppear {
          guard AppPlace.verdict(for: Bundle.main.bundlePath) == .fine || PlatformGame.testRoot != nil || WindowCheck.asked else { return }
          model.start()
          model.appOpened(appWindowName)
        }
    }
    .windowStyle(.hiddenTitleBar)
    .windowResizability(.contentSize)
    .windowBackgroundDragBehavior(.enabled)
    .defaultPosition(WindowCheck.asked ? .bottomTrailing : .center)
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
      Render.run(into: URL(fileURLWithPath: arguments[i + 1]))
    } else if let i = arguments.firstIndex(of: "--drive"), i + 2 < arguments.count {
      Drive.run(into: URL(fileURLWithPath: arguments[i + 1]), scenario: arguments[i + 2])
    } else if arguments.contains("--backend") {
      // which backend this copy would run, and under which folder (for a test of the bundle:
      // nothing else happens)
      print(QLApp.script.path)
      print("root=\(PlatformGame.testRoot ?? "")")
    } else {
      Kit.registerFonts()
      WindowCheck.schedule()
      QLonMacApp.main()
    }
  }
}
