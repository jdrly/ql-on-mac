// q4-render <folder>: every state of Quake 4's window as a PNG, and its stage in the pack,
// drawn without showing anything. The states are fixed, with the values the design's frames
// use, and a picture is named after the frame of the design file (not published) it belongs beside
// ("nEZ9K-..." is frame nEZ9K; "x-" has no frame). Built and run by app/games/q4/render.zsh.
// There is no Quake 4 app yet: this is how the window is looked at until there is.
//
// q4-render --drive <folder> install | ready | mod: the window's model against the shared
// backend in a sandbox (Drive.swift beside this file; app/games/q4/test-window.zsh runs it).

import AppKit
import SwiftUI

@main
enum RenderMain {
  @MainActor static func main() {
    let arguments = CommandLine.arguments
    if let i = arguments.firstIndex(of: "--drive"), i + 2 < arguments.count {
      QuakeFourDrive.run(into: URL(fileURLWithPath: arguments[i + 1]), scenario: arguments[i + 2])
    }
    let folder = URL(fileURLWithPath: arguments.count > 1 ? arguments[1] : ".")
    NSApplication.shared.setActivationPolicy(.prohibited)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    guard Kit.registerFonts() else { fail("the display face (\(Kit.displayFont)) is not in \(Kit.resources.path)/Fonts") }
    for file in [QuakeFourArt.heroFile, QuakeFourArt.logoFile] where Kit.art(file) == nil {
      fail("\(file) is not in \(Kit.resources.path)/Art")
    }

    let display = ["display_pixels": "3840x2160", "display_points": "1920x1080"]
    // Quake Live's app has been here: the engine, the bottle and Steam are shared
    let shared = display.merging(["engine": "ok", "bottle": "ok", "steam": "ok", "shared": "Quake Live", "steam_login": "yes"]) { $1 }
    let ready = shared.merging(["components": "ok", "game": "ok", "retina": "on", "retina_applied": "on", "session": "none",
                                "game_running": "no"]) { $1 }
    let mod = ready.merging(["q4max": "0.82", "lighting": "ambient"]) { $1 }
    let server = mod.merging(["opens": "server", "map": "q4dm7", "maps": "q4dm1,q4dm7,q4dm8", "bots": "1", "tick": "240"]) { $1 }
    let running = server.merging(["session": "running"]) { $1 }
    let updates = AppUpdates(version: "0.1.0", available: true, automatic: true, setAutomatic: { _ in }, check: {})
    func model(_ status: [String: String], operation: GameOperation? = nil, stepIndex: Int = 0, progress: ByteProgress? = nil,
               failure: String? = nil, launchProblem: LaunchProblem? = nil, modError: String? = nil,
               settingError: (key: String, message: String)? = nil) -> QuakeFourModel {
      QuakeFourModel(appName: "Quake 4 on Mac", previewStatus: status, operation: operation, stepIndex: stepIndex, progress: progress,
                     failure: failure, launchProblem: launchProblem, modError: modError, settingError: settingError)
    }

    let states: [(String, QuakeFourModel, Bool)] = [
      // the design's frames
      ("GGWIu-install-beside-quake-live", model(shared), false),
      ("k22cN-ready-q4max-not-added", model(ready), false),
      ("tBXnm-ready-q4max-the-menu", model(mod), false),
      ("nEZ9K-ready-q4max-my-own-server", model(server), false),
      ("V49fQ-starting", model(running.merging(["launch": "game"]) { $1 }), false),
      ("N8LGd-running", model(running.merging(["game_running": "yes"]) { $1 }), false),
      ("JolP9-app-settings-open", model(mod.merging(["lighting": "perlight"]) { $1 }), true),
      // the four of the frame "Q4Max, other states" (IXjKM), each as the whole window
      ("IXjKM-1-adding", model(ready.merging(["q4max": "adding"]) { $1 }), false),
      ("IXjKM-2-not-the-file", model(ready, modError: "That file does not match the q4max082.zip ModDB publishes. Download it again and add it once more."), false),
      ("IXjKM-3-q4max-off", model(mod.merging(["q4max_on": "off", "opens": "server"]) { $1 }), false),
      ("IXjKM-4-per-light", model(mod.merging(["lighting": "perlight"]) { $1 }), false),
      // states without a frame
      ("x-install-nothing-here", model(display), false),
      // QL on Mac 0.1.0 is on this Mac with a Steam of its own, and nothing is shared yet
      // (the pack's frame CLXwa, in this window's width)
      ("x-ql-on-mac-found", model(display.merging(["old_ql": "yes"]) { $1 }), false),
      ("x-ql-on-mac-found-a-new-steam-chosen", { let m = model(display.merging(["old_ql": "yes"]) { $1 })
                                                 m.old.way = .newSteam
                                                 return m }(), false),
      ("x-installing", model(shared, operation: .install, stepIndex: 2), false),
      ("x-install-failed", model(shared, stepIndex: 5, failure: "Steam did not start. Details are in the logs."), false),
      ("x-waiting-for-the-download", model(shared.merging(["components": "ok", "game": "downloading", "game_bytes": String(1740 << 20),
                                                           "game_total": String(2810 << 20), "session": "running"]) { $1 }), false),
      ("x-starting-steam", model(running.merging(["launch": "steam"]) { $1 }), false),
      ("x-launch-problem", model(running, launchProblem: .stalled), false),
      ("x-restarting-steam", model(running.merging(["launch": "steamretry"]) { $1 }), false),
      ("x-steam-did-not-come-up", model(mod, launchProblem: .stuck), false),
      ("x-tick-90", model(server.merging(["tick": "90", "bots": "3", "warmup": "on"]) { $1 }), false),
      ("x-lighting-refused", model(running.merging(["game_running": "yes"]) { $1 },
                                   settingError: ("lighting", "Quit Quake 4 first: it writes its config when it exits, and the switch would be lost.")), false),
      ("x-not-the-zip-the-backends-words", model(ready, modError: "That file is not q4max082.zip (its MD5 is 0cc175b9c0f1b6a831c399e269772661). Nothing was unpacked."), false),
      ("x-shared-parts-here-game-not-in-steam", model(shared.merging(["components": "ok"]) { $1 }), false),
    ]
    for (name, model, open) in states {
      KitPicture.write(QuakeFourWindow(model: model, updates: updates, appSettingsOpen: open), background: Theme.q4.bg,
                       to: folder.appendingPathComponent("\(name).png"))
    }

    let stages: [(String, QuakeFourModel)] = [
      ("stage-TOoyu-ready-my-own-server", model(server)),
      ("stage-x-the-menu", model(mod)),
      ("stage-x-q4max-not-added", model(ready)),
      ("stage-x-running", model(running.merging(["game_running": "yes"]) { $1 })),
    ]
    for (name, model) in stages {
      KitPicture.write(QuakeFourStage(model: model, retinaNote: "For Quake Live and Quake 4."), background: Theme.pack.bg,
                       to: folder.appendingPathComponent("\(name).png"))
    }
    print("rendered \(states.count + stages.count) pictures into \(folder.path)")
  }

  private static func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("q4-render: \(message)\n".utf8))
    exit(1)
  }
}
