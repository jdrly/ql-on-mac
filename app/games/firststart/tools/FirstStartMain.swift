// FirstStart: the program a native game's bundle shows before the game when its data is not
// there yet, or when Option is held at opening (glmt/host: the launcher's `window` line). It
// asks which game files to play with, gets them through the game's script, and on Play becomes
// the game by an exec in place (applauncher_handover.h).
//
// It lives in the game's bundle: Contents/MacOS/FirstStart, with in Contents/Resources
//   first-start.conf   game=quake (or quake2), script=<the game's script> and, where the
//                      bundle carries the shared backend, backend=<qom.zsh> for "Get It from
//                      Steam"; both paths from Resources
//   Fonts/, Art/       the kit's typeface and the game's two pictures
// FIRSTSTART_GAME, FIRSTSTART_SCRIPT and FIRSTSTART_BACKEND (absolute paths) stand in for the
// file, for a test.
//
// FirstStart --render <folder>: every state of the window for both games as PNGs, without
// showing anything; a picture is named after its frame in the design file (not published).
//
// FirstStart --drive steam|folder|free: without a window, what a press on Play does with that
// source chosen: the script's `use`, its status followed, and then the hand-over. When it works
// this process is the launcher from there on; it comes back, with exit code 3 and the reason,
// only when it did not. With `folder`, FIRSTSTART_FOLDER is the folder Choose… would have
// given, and it is looked at first.
// FirstStart --drive old: Download on Steam beside a QL on Mac 0.1.0 install: the question and its
// answers, and the download going on by itself after "Start with a New Steam".
// FirstStart --drive get: what a press on Download on Steam does, to its end: exit 0 when the
// choices are back with Steam's copy the game's source, 3 with the reason otherwise.
// Both for test-handover.zsh.

import AppKit
import SwiftUI

@MainActor
enum FirstStartSetup {
  static func model() -> FirstStartModel {
    let resources = Bundle.main.resourceURL ?? URL(fileURLWithPath: ".")
    let conf = (try? String(contentsOf: resources.appendingPathComponent("first-start.conf"), encoding: .utf8)).map(Backend.values) ?? [:]
    let environment = ProcessInfo.processInfo.environment
    let game = NativeGame.named(environment["FIRSTSTART_GAME"] ?? conf["game"] ?? "") ?? .quake
    func path(_ variable: String, _ key: String) -> URL? {
      if let path = environment[variable], path.hasPrefix("/") { return URL(fileURLWithPath: path) }
      if let path = conf[key], !path.isEmpty { return resources.appendingPathComponent(path) }
      return nil
    }
    let script = path("FIRSTSTART_SCRIPT", "script")
    let model = FirstStartModel(game: game, script: script, backend: path("FIRSTSTART_BACKEND", "backend"))
    if script == nil { model.problem = "This copy of \(game.name) has no first-start.conf: the window cannot fetch anything." }
    return model
  }
}

final class FirstStartDelegate: NSObject, NSApplicationDelegate {
  // closing the window is quitting: nothing else of the app is on screen. Play never closes it
  // (the exec takes it away), so this cannot end the app before the game starts.
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct FirstStartApp: App {
  @NSApplicationDelegateAdaptor(FirstStartDelegate.self) private var delegate
  @StateObject private var model = FirstStartSetup.model()

  var body: some Scene {
    Window(model.game.name, id: "first-start") {
      FirstStartWindow(model: model)
        .underTitleBar()
        .containerBackground(model.game.theme.bg, for: .window)
        .preferredColorScheme(.dark)
        .onAppear { model.start() }
    }
    .windowStyle(.hiddenTitleBar)
    .windowResizability(.contentSize)
    .windowBackgroundDragBehavior(.enabled)
    .commands {
      CommandGroup(replacing: .newItem) {}
    }
  }
}

@main
enum FirstStartMain {
  @MainActor static func main() {
    let arguments = CommandLine.arguments
    if let i = arguments.firstIndex(of: "--render"), i + 1 < arguments.count {
      FirstStartRender.run(into: URL(fileURLWithPath: arguments[i + 1]))
    } else if let i = arguments.firstIndex(of: "--drive"), i + 1 < arguments.count {
      FirstStartDrive.run(source: arguments[i + 1])
    } else {
      Kit.registerFonts()
      FirstStartApp.main()
    }
  }
}

@MainActor
enum FirstStartRender {
  static func run(into folder: URL) {
    NSApplication.shared.setActivationPolicy(.prohibited)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    guard Kit.registerFonts() else { fail("the display face (\(Kit.displayFont)) is not in \(Kit.resources.path)/Fonts") }

    // per game: the frames' ids, the sample folder and the sample amounts the frames use
    let games: [(NativeGame, [String], String, (Int, Int), (Int, Int))] = [
      (.quake, ["Flsxz", "F4XKP2", "FCKEu", "xyUv0", "IzeS5", "Kzg0o"], "/Volumes/QUAKE/id1", (38, 95), (212, 468)),
      (.quake2, ["jL181", "zsLkp", "pCM3L", "iUSYM", "pw0ip", "C6gaKF"], "/Volumes/QUAKE2/baseq2", (210, 525), (21, 39)),
    ]
    var count = 0
    for (game, ids, sampleFolder, steamMB, freeMB) in games {
      for file in [game.header.hero.file, game.header.logo.file] where Kit.art(file) == nil {
        fail("\(file) is not in \(Kit.resources.path)/Art")
      }
      // statuses as the real script prints them (read from scripts/q1.zsh on 2026-11-24)
      let absent = ["ready": "0", "source": "", "steam": "absent", "folder_state": "none", "free": "absent", "busy": ""]
      let installing = absent.merging(["steam": "installing", "steam_bytes": String(steamMB.0 << 20), "steam_total": String(steamMB.1 << 20)]) { $1 }
      let found = absent.merging(["steam": "found"]) { $1 }
      let downloading = ["free": "downloading", "free_bytes": String(freeMB.0 << 20), "free_total": String(freeMB.1 << 20), "busy": "use-free"]
      // a folder that was chosen and taken: the script makes it the game's source at once
      let taken = absent.merging(["folder": sampleFolder, "folder_state": "ok", "folder_message": "\(game.folderFile) found.",
                                   "free": "ready", "ready": "1", "source": "folder"]) { $1 }
      typealias M = FirstStartModel
      let states: [(String, FirstStartModel)] = [
        // the design's frames
        ("\(ids[0])-steams-copy-found", M(game: game, status: found)),
        ("\(ids[1])-not-in-steam-yet", M(game: game, status: absent)),
        ("\(ids[2])-getting-it-from-steam", M(game: game, status: installing, gettingFromSteam: true)),
        ("\(ids[3])-a-folder-chosen", M(game: game, status: taken)),
        ("\(ids[4])-the-free-version-first-download", M(game: game, status: absent.merging(downloading) { $1 }, choice: .free, playing: .free)),
        // the four of the frame "Other states", each as the whole window
        ("\(ids[5])-1-folder-without-the-file",
         M(game: game, status: absent.merging(["folder": "/Users/you/Downloads", "folder_state": "missing",
                                               "folder_message": "No \(game.folderFile) in that folder."]) { $1 }, choice: .folder)),
        ("\(ids[5])-2-steam-is-installing", M(game: game, status: installing)),
        ("\(ids[5])-3-a-download-failed",
         M(game: game, status: absent.merging(["free": "failed", "free_message": "The download stopped. Check the network connection."]) { $1 }, choice: .free)),
        ("\(ids[5])-4-opened-again-in-use", M(game: game, status: found.merging(["source": "steam", "ready": "1", "free": "ready"]) { $1 }, openedOn: .steam)),
        // states without a frame
        ("x-\(game.id)-getting-wine-first", M(game: game, status: absent.merging(["steam": "no-engine"]) { $1 }, gettingFromSteam: true)),
        ("x-\(game.id)-waiting-for-the-sign-in", M(game: game, status: absent, gettingFromSteam: true)),
        ("x-\(game.id)-steams-files-being-copied", M(game: game, status: found.merging(downloading) { $1 }, gettingFromSteam: true)),
        ("x-\(game.id)-a-chosen-folder-fetches-the-free-files",
         M(game: game, status: absent.merging(["folder": sampleFolder, "folder_state": "ok", "folder_message": "\(game.folderFile) found."]) { $1 }
            .merging(downloading) { $1 }, choice: .folder)),
        ("x-\(game.id)-the-free-version-chosen", M(game: game, status: absent, choice: .free)),
        ("x-\(game.id)-free-in-use", M(game: game, status: absent.merging(["free": "ready", "source": "free", "ready": "1"]) { $1 }, openedOn: .free)),
        ("x-\(game.id)-a-wrong-file-in-the-folder",
         M(game: game, status: absent.merging(["folder": "/Users/you/Downloads", "folder_state": "missing",
                                               "folder_message": "That \(game.folderFile) is not the full game's."]) { $1 }, choice: .folder)),
        ("x-\(game.id)-steam-not-in-this-build",
         M(game: game, status: absent, problem: "Getting \(game.name) from Steam is not in this build yet. Use a folder with \(game.folderFile), or \(game.freeTitle.lowercased()).")),
        // QL on Mac 0.1.0 has a Steam of its own: the question before Download on Steam (the pack's frame CLXwa, in this width)
        ("x-\(game.id)-ql-on-mac-found", M(game: game, status: absent, oldInstall: true)),
        ("x-\(game.id)-ql-on-mac-found-a-new-steam-chosen", { let m = M(game: game, status: absent, oldInstall: true)
                                                               m.old.way = .newSteam
                                                               return m }()),
        ("x-\(game.id)-could-not-start", M(game: game, status: found, problem: "\(game.name) could not be started: No such file or directory.")),
      ]
      for (name, model) in states {
        KitPicture.write(FirstStartWindow(model: model), background: game.theme.bg, to: folder.appendingPathComponent("\(name).png"))
        count += 1
      }
    }
    print("rendered \(count) pictures into \(folder.path)")
  }

  private static func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("FirstStart: \(message)\n".utf8))
    exit(1)
  }
}

@MainActor
enum FirstStartDrive {
  static func run(source name: String) {
    NSApplication.shared.setActivationPolicy(.prohibited)
    let model = FirstStartSetup.model()
    model.start()
    guard wait(15, until: { model.loaded }) else {
      print("not handed over: the script gave no status")
      exit(2)
    }
    if name == "old" { old(model) }
    if name == "get" {
      model.choice = .steam
      model.getFromSteam()
      // (the backend is asked first whether QL on Mac has a Steam of its own: the download begins a moment later)
      let began = wait(15, until: { model.gettingFromSteam || model.problem != nil || model.old.isOpen }) && model.gettingFromSteam
      _ = wait(40, until: { (!model.gettingFromSteam && model.readyOn == .steam) || model.problem != nil })
      if began, model.problem == nil, model.readyOn == .steam, model.playing == nil {
        print("back at the choices: Steam's copy is the game's source")
        exit(0)
      }
      print("not fetched: \(model.problem ?? "the steps did not come to their end in 40 s")")
      exit(3)
    }
    guard let source = FirstStartModel.Source(rawValue: name) else {
      print("the source is steam, folder, free or get")
      exit(64)
    }
    model.choice = source
    if source == .folder, let folder = ProcessInfo.processInfo.environment["FIRSTSTART_FOLDER"] {
      var looked = false
      model.look(at: folder) { looked = true }
      _ = wait(15, until: { looked })
      print("looked at the folder: \(model.folderState), \(model.folderMessage)")
      fflush(stdout)   // (the exec that follows takes what is still in the buffer with it)
    }
    guard model.canPlay else {
      print("not handed over: Play is not available with this source as it is")
      exit(4)
    }
    model.play()
    // the exec takes this process away: what follows runs only if it did not happen
    _ = wait(30, until: { model.problem != nil })
    print("not handed over: \(model.problem ?? "nothing happened in 30 s")")
    exit(3)
  }

  // Download on Steam beside a QL on Mac 0.1.0 install that has a Steam of its own (the stand-in
  // backend's status says so): the question first, each of its answers, and after "Start with a
  // New Steam" the download goes on by itself, to its end. One line per check; exit 0 when all hold.
  private static func old(_ model: FirstStartModel) -> Never {
    var failures = 0
    func check(_ what: String, _ holds: Bool) {
      print((holds ? "ok    " : "FAIL  ") + what)
      if !holds { failures += 1 }
    }
    var opened = 0
    model.old.open = { opened += 1; return false }   // (nothing opens: a real QL on Mac may be on this Mac)
    model.choice = .steam
    check("nothing is asked before the button is pressed", !model.old.isOpen)
    model.getFromSteam()
    check("Download on Steam asks the backend first, and the question opens", wait(15, until: { model.old.isOpen }) && !model.checkingOld)
    check("nothing has started, and the download waits behind the question", !model.gettingFromSteam && model.old.somethingWaits)
    model.old.openOldApp()
    check("Open QL on Mac: asked of macOS once; not found here, and the window says so",
          opened == 1 && (model.old.problem ?? "").contains("was not found") && !model.gettingFromSteam)
    model.old.notNow()
    check("Not Now: the choices are back, nothing started, nothing waits", !model.old.isOpen && !model.gettingFromSteam && !model.old.somethingWaits)
    model.getFromSteam()
    check("Download on Steam again asks again", wait(15, until: { model.old.isOpen }) && !model.gettingFromSteam)
    model.old.way = .newSteam
    model.old.startWithNewSteam()
    check("Start with a New Steam: the download that waited goes on by itself", model.gettingFromSteam && !model.old.isOpen)
    _ = wait(40, until: { (!model.gettingFromSteam && model.readyOn == .steam) || model.problem != nil })
    check("to its end: back at the choices, Steam's copy is the game's source\(model.problem.map { " (\($0))" } ?? "")",
          model.problem == nil && model.readyOn == .steam && model.playing == nil && !model.gettingFromSteam)
    model.choice = .steam
    check("with Steam's copy found nothing would make a Steam any more: Play is the action", model.steam == "found" && model.canPlay)
    print(failures == 0 ? "old: all hold" : "old: \(failures) FAILED")
    exit(failures == 0 ? 0 : 5)
  }

  private static func wait(_ seconds: TimeInterval, until done: () -> Bool) -> Bool {
    let limit = Date().addingTimeInterval(seconds)
    while !done() {
      if Date() > limit { return false }
      RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    }
    return true
  }
}
