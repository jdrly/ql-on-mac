// Every state of the pack's window as a PNG, drawn without showing anything. The states are
// fixed, with the values the design's frames use, and a picture is named after the frame of
// the design file (not published) it belongs beside ("tSFPm-..." is frame tSFPm; "x-" has no frame).
// Two programs have it: pack-render (tools/RenderMain.swift, built by app/games/pack/render.zsh)
// and the app itself (--render).

import AppKit
import SwiftUI

@MainActor
enum PackRender {
  static func run(into folder: URL) -> Never {
    NSApplication.shared.setActivationPolicy(.prohibited)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    guard Kit.registerFonts() else { fail("the display face (\(Kit.displayFont)) is not in \(Kit.resources.path)/Fonts") }
    for file in PackArt.files where Kit.art(file) == nil {
      fail("\(file) is not in \(Kit.resources.path)/Art")
    }

    typealias Game = PackModel.Game
    let megabyte: Int64 = 1 << 20
    // what `qom.zsh status` prints: the shared lines, then each game's with its name in front
    func status(_ shared: [String: String], _ games: [Game: [String: String]]) -> [String: String] {
      var all = shared
      for (game, lines) in games {
        for (key, value) in lines { all["\(game.rawValue)_\(key)"] = value }
      }
      return all
    }
    let display = ["display_pixels": "3840x2160", "display_points": "1920x1080", "games": "quake quake2 quake4 quakelive"]
    let nothing = display.merging(["engine": "none", "components": "none", "bottle": "none", "steam": "none", "session": "none"]) { $1 }
    let shared = display.merging(["engine": "ok", "components": "ok", "bottle": "ok", "steam": "ok", "steam_login": "yes", "session": "none",
                                  "retina": "on", "retina_applied": "on", "steambg": "on", "quitsteam": "on"]) { $1 }
    let none = ["game": "none", "game_running": "no"]
    let free = ["kind": "native", "game": "free", "game_running": "no", "bundle": "yes", "source": "free"]
    let full = ["kind": "native", "game": "full", "game_running": "no", "bundle": "yes", "source": "steam", "steam_copy": "yes"]
    let live = ["kind": "wine", "game": "ok", "game_running": "no", "fps": "250"]
    let four = ["kind": "wine", "game": "ok", "game_running": "no", "q4max": "0.82", "lighting": "ambient", "opens": "server", "map": "q4dm7",
                "maps": "q4dm1,q4dm7,q4dm8", "bots": "1", "tick": "240"]
    let fourOnItsWay = ["kind": "wine", "game": "downloading", "game_running": "no", "game_bytes": String(1740 * megabyte),
                        "game_total": String(2810 * megabyte)]
    // what `qom.zsh source <game>` prints
    let onSteam = ["ready": "1", "source": "steam", "steam": "found", "free": "ready", "folder_state": "none"]
    let onFree = ["ready": "1", "source": "free", "steam": "absent", "free": "ready", "folder_state": "none"]
    let nothingChosen = ["ready": "0", "source": "", "steam": "absent", "free": "absent", "folder_state": "none"]
    let all = status(shared, [.quake: full, .quake2: full, .quake4: four, .quakelive: live])
    let some = status(shared.merging(["session": "running"]) { $1 }, [.quake: none, .quake2: free, .quake4: fourOnItsWay, .quakelive: live])
    let bothSources: [Game: [String: String]] = [.quake: onSteam, .quake2: onSteam]
    let updates = AppUpdates(version: "0.1.0", available: true, automatic: true, setAutomatic: { _ in }, check: {})
    func model(_ status: [String: String], sources: [Game: [String: String]] = [:], selected: Game? = nil, installing: [Game] = [],
               step: Int = 0, progress: ByteProgress? = nil, failure: String? = nil, settings: Bool = false) -> PackModel {
      PackModel(appName: "Quakes on Mac", previewStatus: status, sources: sources, selected: selected, installing: installing,
                installStep: step, installProgress: progress, failure: failure, settingsOpen: settings)
    }
    let first = status(nothing, [.quake: none, .quake2: none, .quake4: none, .quakelive: none])
    // an install of all four at its seventh step of eight: Quake's free data
    let fetching = status(shared.merging(["session": "running"]) { $1 },
                          [.quake: none.merging(["busy": "use-free", "free_bytes": String(38 * megabyte), "free_total": String(95 * megabyte)]) { $1 },
                           .quake2: none, .quake4: none, .quakelive: none])

    let states: [(String, PackModel)] = [
      // the design's frames
      ("pYetK-first-start", model(first)),
      ("JRrML-installing", model(fetching, installing: Game.allCases, step: 7)),
      ("tSFPm-quake-live-selected", model(some, sources: [.quake2: onFree], selected: .quakelive)),
      ("GBY6E-quake-4-selected", model(all, sources: bothSources, selected: .quake4)),
      ("gEk81-quake-selected", model(all, sources: bothSources, selected: .quake)),
      ("MiZvw-quake-ii-running", model(status(shared, [.quake: full, .quake2: full.merging(["game_running": "yes"]) { $1 }, .quake4: four, .quakelive: live]),
                                       sources: bothSources, selected: .quake2)),
      ("P3p4n-settings-open", model(some, sources: [.quake2: onFree], selected: .quakelive, settings: true)),
      ("uh64m-quake-4-selected-not-installed",
       model(status(shared.merging(["components": "none"]) { $1 }, [.quake: full, .quake2: full, .quake4: none.merging(["kind": "wine"]) { $1 }, .quakelive: live]),
             sources: bothSources, selected: .quake4)),
      ("WxuPn-quake-selected-not-installed",
       model(status(shared, [.quake: none.merging(["kind": "native", "bundle": "yes"]) { $1 }, .quake2: full, .quake4: four, .quakelive: live]),
             sources: [.quake: nothingChosen, .quake2: onSteam], selected: .quake)),
      ("CLXwa-ql-on-mac-0-1-0-found", model(first.merging(["old_ql": "yes"]) { $1 })),
      // (the frame's two menus are the system's own and are not in a picture)
      ("SMmBO-menus-not-drawn", model(all, sources: bothSources, selected: .quakelive)),
      // states without a frame
      ("x-loading", { let m = model([:]); m.loaded = false; return m }()),
      ("x-installing-wine", model(first, installing: Game.allCases, step: 1, progress: ByteProgress(done: 62 * megabyte, total: 126 * megabyte))),
      ("x-installing-steam-pages", model(status(shared.merging(["session": "running"]) { $1 }, [.quake: none, .quake2: none, .quake4: fourOnItsWay, .quakelive: none]),
                                         installing: Game.allCases, step: 6)),
      ("x-install-failed", model(first, installing: Game.allCases, step: 4, failure: "Steam's installer could not be downloaded. Check the network connection.")),
      ("x-installing-the-rest", model(some, sources: [.quake2: onFree], installing: [.quake], step: 1)),
      ("x-installing-quake-4-alone", model(status(shared, [.quake: full, .quake2: full, .quake4: none, .quakelive: live]), sources: bothSources,
                                           selected: .quake4, installing: [.quake4], step: 5)),
      ("x-quake-ii-on-the-demo", model(some, sources: [.quake2: onFree], selected: .quake2)),
      ("x-quake-steam-chosen-not-there", { let m = model(status(shared, [.quake: free, .quake2: free, .quake4: four, .quakelive: live]),
                                                         sources: [.quake: onFree, .quake2: onFree], selected: .quake)
                                           m.quake.choice = .steam
                                           return m }()),
      ("x-quake-getting-it-from-steam", { let m = model(status(shared.merging(["session": "running"]) { $1 }, [.quake: free, .quake2: free, .quake4: four, .quakelive: live]),
                                                        sources: [.quake: onFree.merging(["steam": "installing", "steam_bytes": String(38 * megabyte),
                                                                                         "steam_total": String(95 * megabyte)]) { $1 }, .quake2: onFree],
                                                        selected: .quake)
                                          m.quake.choice = .steam
                                          m.quake.gettingFromSteam = true
                                          return m }()),
      ("x-quake-a-folder-without-the-file", model(all, sources: [.quake: onSteam.merging(["folder": "/Volumes/QUAKE/id1", "folder_state": "missing",
                                                                                       "folder_message": "No pak1.pak in that folder."]) { $1 },
                                                                 .quake2: onSteam], selected: .quake)),
      ("x-quake-live-starting", model(status(shared.merging(["session": "running"]) { $1 },
                                             [.quake: full, .quake2: full, .quake4: four, .quakelive: live.merging(["launch": "signin"]) { $1 }]),
                                      sources: bothSources, selected: .quakelive)),
      ("x-quake-not-installed-the-shareware-chosen", { let m = model(some, sources: [.quake: nothingChosen, .quake2: onFree], selected: .quake)
                                                       m.quake.choice = .free
                                                       return m }()),
      ("x-quake-live-not-installed", model(status(shared, [.quake: full, .quake2: full, .quake4: four, .quakelive: none.merging(["kind": "wine"]) { $1 }]),
                                           sources: bothSources, selected: .quakelive)),
      ("x-quake-4-being-installed", { let m = model(status(shared.merging(["components": "none"]) { $1 },
                                                           [.quake: full, .quake2: full, .quake4: none.merging(["kind": "wine"]) { $1 }, .quakelive: live]),
                                                    sources: bothSources, selected: .quake4)
                                      m.quake4.operation = .install
                                      m.quake4.stepIndex = 2
                                      return m }()),
      ("x-quake-4-waiting-for-steam", model(status(shared.merging(["session": "running"]) { $1 }, [.quake: full, .quake2: full, .quake4: fourOnItsWay, .quakelive: live]),
                                            sources: bothSources, selected: .quake4)),
      ("x-ql-on-mac-found-a-new-steam-chosen", { let m = model(first.merging(["old_ql": "yes"]) { $1 })
                                                 m.old.way = .newSteam
                                                 return m }()),
      ("x-ql-on-mac-found-not-now", { let m = model(first.merging(["old_ql": "yes"]) { $1 })
                                      m.old.notNow()
                                      return m }()),
      ("x-a-command-failed", { let m = model(all, sources: bothSources, selected: .quakelive)
                               m.problem = "Quit Steam first: it holds the game's files."
                               return m }()),
      ("x-no-remembered-login-settings", model(status(shared.merging(["steam_login": "no"]) { $1 }, [.quake: full, .quake2: full, .quake4: four, .quakelive: live]),
                                               sources: bothSources, selected: .quakelive, settings: true)),
    ]
    for (name, model) in states {
      KitPicture.write(PackWindow(model: model, updates: updates), background: Theme.pack.bg, to: folder.appendingPathComponent("\(name).png"))
    }
    print("rendered \(states.count) pictures into \(folder.path)")
    exit(0)
  }

  private static func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("render: \(message)\n".utf8))
    exit(1)
  }
}
