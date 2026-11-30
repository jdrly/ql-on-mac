// QLonMac --render <folder>: every state of the window as a PNG, without showing anything.
// No backend runs: the states are fixed, with the numbers the design's frames use, so that a
// picture can be laid beside the frame of the design file (not published) it is named after
// ("l8szxF-ready.png" is frame l8szxF). States the design has no frame for start with "x-".
// The pack's stage of the game is drawn too ("stage-").
//
// QLonMac --window-check <folder>: the real window, once, in the fixed Ready state and with no
// backend, drawn into a PNG with its measures beside it; then the app quits. For what a
// picture without a window cannot show: where macOS puts the window's buttons, and that the
// window is as high as its content.

import AppKit
import SwiftUI

@MainActor
enum Render {
  static let display = ["display_pixels": "3840x2160", "display_points": "1920x1080"]
  static let installed = display.merging(["engine": "ok", "components": "ok", "bottle": "ok", "steam": "ok"]) { $1 }
  static let ready = installed.merging(["game": "ok", "fps": "250", "retina": "on", "retina_applied": "on", "session": "none",
                                        "game_running": "no", "steam_login": "yes"]) { $1 }

  static func run(into folder: URL) {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    guard Kit.registerFonts() else { fail("the display face (\(Kit.displayFont)) is not in \(Kit.resources.path)/Fonts") }
    for file in [QuakeLiveArt.heroFile, QuakeLiveArt.logoFile] where Kit.art(file) == nil {
      fail("\(file) is not in \(Kit.resources.path)/Art")
    }

    let running = ready.merging(["session": "running"]) { $1 }
    let noFeed = AppUpdates(version: "0.2.0", available: false, automatic: false, setAutomatic: { _ in }, check: {})
    let withFeed = AppUpdates(version: "0.2.0", available: true, automatic: true, setAutomatic: { _ in }, check: {})
    let megabyte: Int64 = 1 << 20
    // this app's model: it moves a 0.1.0 install and asks nothing about one
    func M(_ status: [String: String], loaded: Bool = true, operation: GameOperation? = nil, stepIndex: Int = 0,
           progress: ByteProgress? = nil, failure: String? = nil, playError: String? = nil, launchProblem: LaunchProblem? = nil,
           launching: Bool = false, stopping: Bool = false, moveByButton: Bool = false) -> QuakeLivePlatformModel {
      let model = QuakeLivePlatformModel(appName: appName, previewStatus: status, loaded: loaded, operation: operation, stepIndex: stepIndex,
                                         progress: progress, failure: failure, playError: playError, launchProblem: launchProblem,
                                         launching: launching, stopping: stopping)
      QLApp.own(model)
      model.moveStartsByItself = !moveByButton
      return model
    }
    // a 0.1.0 install as the update finds it: its own bottle, nothing in the shared folder
    let old = display.merging(["engine": "none", "components": "none", "bottle": "none", "steam": "none", "old_ql": "yes", "wine_running": "no"]) { $1 }

    let states: [(String, QuakeLivePlatformModel, AppUpdates)] = [
      // the design's frames
      ("hsfMV-install", M(display.merging(["engine": "none"]) { $1 }), withFeed),
      ("BjMBy-installing", M(display, operation: .install, stepIndex: 1, progress: ByteProgress(done: 62 * megabyte, total: 126 * megabyte)), withFeed),
      ("sKbRg-install-failed", M(display, stepIndex: 4, failure: "Steam's installer could not be downloaded. Check the network connection."), withFeed),
      ("qGlsL-waiting", M(installed.merging(["game": "downloading", "game_bytes": String(258 * megabyte),
                                             "game_total": String(843 * megabyte), "session": "running"]) { $1 }), withFeed),
      ("l8szxF-ready", M(ready), withFeed),
      ("n7drr-starting", M(running.merging(["launch": "signin"]) { $1 }), withFeed),
      ("LFScB-waiting-for-sign-in", M(running.merging(["launch": "signin", "steam_login": "no"]) { $1 }), withFeed),
      ("q2ilm-steam-updates-the-game", M(running.merging(["launch": "update", "game": "downloading",
                                                          "game_bytes": String(212 * megabyte), "game_total": String(342 * megabyte)]) { $1 }), withFeed),
      ("WO97Q-running", M(running.merging(["game_running": "yes"]) { $1 }), withFeed),
      ("RXOhf-launch-problem", M(running, launchProblem: .stalled), withFeed),
      ("u0Nj2I-retina-waits-for-steam", M(running.merging(["retina": "off"]) { $1 }), withFeed),
      // the four of the frame "Settings, other states" (YubTC), each as the whole window
      ("YubTC-1-display-not-scaled", M(ready.merging(["display_points": "3840x2160"]) { $1 }), withFeed),
      ("YubTC-2-no-remembered-login", M(ready.merging(["steam_login": "no"]) { $1 }), withFeed),
      ("YubTC-3-no-update-feed", M(ready), noFeed),
      ("YubTC-4-steam-quit-before-the-game", M(ready, launchProblem: .failed), withFeed),
      // states without a frame
      ("x-loading", M([:], loaded: false), withFeed),
      ("x-repairing", M(installed, operation: .repair, stepIndex: 2), withFeed),
      ("x-waiting-steam-closed", M(installed.merging(["game": "downloading", "session": "none"]) { $1 }), withFeed),
      ("x-waiting-opening-steam", M(installed.merging(["game": "downloading", "session": "none"]) { $1 }, launching: true), withFeed),
      ("x-waiting-quitting-steam", M(installed.merging(["game": "downloading", "session": "running"]) { $1 }, stopping: true), withFeed),
      ("x-play-asked", M(ready, launching: true), withFeed),
      ("x-starting-steam", M(running.merging(["launch": "steam"]) { $1 }), withFeed),
      ("x-steam-updates-itself", M(running.merging(["launch": "steamupdate"]) { $1 }), withFeed),
      // Steam did not come up: started a second time, and given up when that is the same
      ("x-restarting-steam", M(running.merging(["launch": "steamretry"]) { $1 }), withFeed),
      ("x-steam-did-not-come-up", M(ready, launchProblem: .stuck), withFeed),
      ("x-starting-the-game", M(running.merging(["launch": "game", "game_running": "yes"]) { $1 }), withFeed),
      ("x-quitting-steam", M(running, stopping: true), withFeed),
      ("x-play-error", M(ready, playError: "Quit Steam first: this version's files go into the engine before the game starts."), withFeed),
      ("x-frame-cap-125", M(ready.merging(["fps": "125"]) { $1 }), withFeed),
      ("x-shared-parts-here-from-another-game", M(installed.merging(["game": "none", "shared": "Quake 4"]) { $1 }), withFeed),
      // after the update from 0.1.0: the move of Steam and Quake Live (no frame in the design)
      ("x-move-about-to-start", M(old), withFeed),
      ("x-move-waiting-for-steam-to-quit", M(old.merging(["wine_running": "yes"]) { $1 }), withFeed),
      ("x-move-waited-long", { let m = M(old.merging(["wine_running": "yes"]) { $1 }); m.moveWaitLimit = 0; m.apply(m.status); return m }(), withFeed),
      ("x-move-moving", M(old, operation: .move, stepIndex: 1), withFeed),
      ("x-move-wine-downloading", M(old.merging(["old_ql": "moving", "bottle": "ok", "steam": "ok"]) { $1 }, operation: .move, stepIndex: 2,
                                    progress: ByteProgress(done: 62 * megabyte, total: 126 * megabyte)), withFeed),
      ("x-move-updating-the-environment", M(old.merging(["old_ql": "moving", "bottle": "ok", "steam": "ok", "engine": "ok", "components": "ok"]) { $1 },
                                            operation: .move, stepIndex: 4), withFeed),
      ("x-move-failed", M(old.merging(["old_ql": "moving", "bottle": "ok", "steam": "ok", "engine": "ok", "components": "ok"]) { $1 }, stepIndex: 4,
                          failure: "Wine could not update the bottle. Details are in the logs."), withFeed),
      ("x-move-behind-a-button", M(old, moveByButton: true), withFeed),
      // 0.1.0's folder that nothing uses any more: after a move, or beside a shared Steam of another making
      ("x-old-folder-no-longer-used", { let m = M(ready.merging(["old_ql": "no", "old_ql_folder": "/Users/you/Library/Application Support/QL on Mac"]) { $1 })
                                        m.oldFolderBytes = 3_600_000_000
                                        return m }(), withFeed),
      ("x-old-folder-not-measured-yet", M(ready.merging(["old_ql": "no", "old_ql_folder": "/Users/you/Library/Application Support/QL on Mac"]) { $1 }), withFeed),
    ]
    for (name, model, updates) in states {
      KitPicture.write(QuakeLiveWindow(model: model, updates: updates), background: Theme.ql.bg,
                       to: folder.appendingPathComponent("\(name).png"))
    }

    // the game as the pack shows it (the stage of frame tSFPm), and the same while it starts
    func S(_ status: [String: String], launchProblem: LaunchProblem? = nil) -> QuakeLivePlatformModel {
      QuakeLivePlatformModel(appName: appName, previewStatus: status, launchProblem: launchProblem)
    }
    let stages: [(String, QuakeLivePlatformModel)] = [
      ("stage-tSFPm-ready", S(ready)),
      ("stage-x-starting", S(running.merging(["launch": "signin"]) { $1 })),
      ("stage-x-waiting-for-sign-in", S(running.merging(["launch": "signin", "steam_login": "no"]) { $1 })),
      ("stage-x-steam-updates-the-game", S(running.merging(["launch": "update", "game": "downloading",
                                                            "game_bytes": String(212 * megabyte), "game_total": String(342 * megabyte)]) { $1 })),
      ("stage-x-running", S(running.merging(["game_running": "yes"]) { $1 })),
      ("stage-x-launch-problem", S(running, launchProblem: .stalled)),
    ]
    for (name, model) in stages {
      KitPicture.write(QuakeLiveStage(model: model, retinaNote: "For Quake Live and Quake 4."), background: Theme.pack.bg,
                       to: folder.appendingPathComponent("\(name).png"))
    }
    print("rendered \(states.count + stages.count) pictures into \(folder.path)")
    exit(0)
  }

  private static func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("render: \(message)\n".utf8))
    exit(1)
  }
}

@MainActor
enum WindowCheck {
  nonisolated static let asked = CommandLine.arguments.contains("--window-check")

  static func schedule() {
    let arguments = CommandLine.arguments
    guard let i = arguments.firstIndex(of: "--window-check"), i + 1 < arguments.count else { return }
    let folder = URL(fileURLWithPath: arguments[i + 1])
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
      MainActor.assumeIsolated { run(into: folder) }
    }
  }

  private static func run(into folder: URL) {
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var lines: [String] = []
    defer {
      try? lines.joined(separator: "\n").appending("\n").write(to: folder.appendingPathComponent("window-check.txt"), atomically: true, encoding: .utf8)
      exit(0)
    }
    guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }), let content = window.contentView else {
      lines.append("no window")
      return
    }
    let frameView = content.superview ?? content
    lines.append("window frame \(window.frame.size.width) x \(window.frame.size.height)")
    lines.append("content view \(content.frame.size.width) x \(content.frame.size.height)")
    lines.append("content layout rect \(window.contentLayoutRect)")
    lines.append("safe area top \(content.safeAreaInsets.top)")
    lines.append("full size content view \(window.styleMask.contains(.fullSizeContentView))")
    lines.append("backing scale \(window.backingScaleFactor)")
    for (name, kind) in [("close", NSWindow.ButtonType.closeButton), ("minimise", .miniaturizeButton), ("zoom", .zoomButton)] {
      guard let button = window.standardWindowButton(kind) else { continue }
      let rect = button.convert(button.bounds, to: nil)
      // from the window's top left corner, as the design measures
      lines.append("\(name) button x \(rect.minX) y \(window.frame.height - rect.maxY) size \(rect.width) x \(rect.height)")
    }
    if let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) {
      frameView.cacheDisplay(in: frameView.bounds, to: rep)
      try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("window-check.png"))
      lines.append("picture \(rep.pixelsWide) x \(rep.pixelsHigh)")
    }
    // The window has to follow its content: three more states of other heights, one after
    // the other, each with the height the content asks for beside the window's.
    let model = QLApp.model
    let updates = AppUpdates(version: "0", available: false, automatic: false, setAutomatic: { _ in }, check: {})
    let changes: [(String, () -> Void)] = [
      ("a start that stalled", { model.launchProblem = .stalled }),
      ("waiting for Steam's download", { model.launchProblem = nil; model.status["game"] = "downloading" }),
      ("ready again", { model.status["game"] = "ok" }),
    ]
    for (name, change) in changes {
      change()
      RunLoop.current.run(until: Date().addingTimeInterval(0.8))
      let wanted = NSHostingView(rootView: QuakeLiveWindow(model: model, updates: updates).fixedSize()).fittingSize.height
      lines.append("\(name): window \(window.frame.size.height), content \(wanted)")
    }
  }
}
