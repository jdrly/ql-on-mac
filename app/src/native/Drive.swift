// The window's model against the shared backend (scripts/qom.zsh), without a window and without
// a click, in a sandbox: QOM_ROOT and QOM_TEST_ENGINE have to be set, with the stand-ins of
// scripts/test-platform.zsh (an engine whose "wine" only writes down what it was asked). The
// backend is the bundle's own. app/scripts/test-window.zsh runs the scenarios and changes the
// sandbox between them as Steam and the person would:
//   move      a QL on Mac 0.1.0 install is in the sandbox (as the update from 0.1.0 finds it):
//             nothing but the move is offered, an install is refused, the move waits for a Wine
//             that still runs, then runs by itself through its four steps; Steam, the login,
//             the game and the settings are in the shared folder afterwards
//   install   nothing installed: the first status, Download on Steam to its end, the wait for
//             Steam's download
//   ready     the game is in Steam: the settings through the backend and back, a whole start
//             stage by stage, the question before Steam is quit under a running game, the
//             app's window said open and closed, quitting the app, a start that fails, Uninstall
// Every check is a line in drive-<scenario>.txt, every stage a picture. No Wine starts and no
// question is put on screen: the model's alerts are answered here.

import AppKit
import SwiftUI

@MainActor
enum Drive {
  private static var folder = URL(fileURLWithPath: ".")
  private static var lines: [String] = []
  private static var failures = 0
  private static let updates = AppUpdates(version: "0.2.0", available: false, automatic: false, setAutomatic: { _ in }, check: {})

  static func run(into folder: URL, scenario: String) -> Never {
    NSApplication.shared.setActivationPolicy(.prohibited)
    Drive.folder = folder
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let environment = ProcessInfo.processInfo.environment
    guard Kit.registerFonts(), let root = environment["QOM_ROOT"], root.hasPrefix("/"),
          let engine = environment["QOM_TEST_ENGINE"], engine.hasPrefix("/"), PlatformGame.testRoot == nil else {
      check("the fonts are there, QOM_ROOT and QOM_TEST_ENGINE are set, and the bundle carries no folder of its own (this only ever runs in a sandbox)", false)
      end(scenario)
    }
    setenv("QOM_TEST_RUNNING", "", 1)
    let model = QuakeLivePlatformModel(appName: appName, script: QLApp.script)
    QLApp.own(model)
    if scenario == "place" { place() }
    switch scenario {
    case "move": move(model, root: root)
    case "install": install(model)
    case "ready": ready(model, root: root)
    default: check("the scenario is place, move, install or ready", false)
    }
    end(scenario)
  }

  // Where the app may run from: the verdict by the path alone
  private static func place() -> Never {
    let temporary = "/var/folders/ab/cdef/T/"
    // (the third: whether the volume is one that cannot be written, as a mounted disk image is)
    for (path, readOnly, verdict) in [
      ("/Applications/QL on Mac.app", false, AppPlace.fine),
      ("/Users/someone/Applications/QL on Mac.app", false, .fine),
      ("/Users/someone/Downloads/QL on Mac.app", false, .fine),
      ("/Volumes/Another Disk/Applications/QL on Mac.app", false, .fine),
      ("/private/var/folders/ab/cdef/T/AppTranslocation/0A1B2C3D-0000-0000-0000-000000000000/d/QL on Mac.app", true, .translocated),
      ("/Volumes/QL on Mac 0.2.0/QL on Mac.app", true, .diskImage),
      ("/private/tmp/somewhere/QL on Mac.app", false, .temporary),
      ("/var/folders/ab/cdef/T/unpacked/QL on Mac.app", false, .temporary),
    ] as [(String, Bool, AppPlace)] {
      check("\(path)\(readOnly ? " (a volume that cannot be written)" : ""): \(verdict)",
            AppPlace.verdict(for: path, temporary: temporary, readOnly: readOnly) == verdict)
    }
    check("the app's own tool, where it runs now, is on a volume that can be written", !AppPlace.onReadOnlyVolume(Bundle.main.bundlePath))
    check("a place that is fine says nothing; every other has a sentence that names the app and Applications",
          AppPlace.fine.message(appName: appName) == nil
          && [AppPlace.translocated, .diskImage, .temporary].allSatisfy { ($0.message(appName: appName) ?? "").contains(appName) && ($0.message(appName: appName) ?? "").contains("Applications") })
    end("place")
  }

  // MARK: The move of a 0.1.0 install

  private static func move(_ model: QuakeLivePlatformModel, root: String) {
    let old = root + "/old/QL on Mac", shared = root + "/support"
    let steam = shared + "/bottle/drive_c/Program Files (x86)/Steam"
    // some Wine still runs when the app starts: 0.1.0's Steam on its way out after the update
    setenv("QOM_TEST_RUNNING", "other", 1)
    model.start()
    check("the first status came", wait(30) { model.loaded })
    check("a 0.1.0 install is there and nothing is shared: a move is owed, and the window shows it in the place of everything else",
          model.moveOwed && model.showsMove && model.phase == .setup)
    check("some Wine still runs: the move waits for it and has not started", settles { model.moveWaitsForWine && model.operation == nil }
          && FileManager.default.fileExists(atPath: old + "/bottle/system.reg"))
    picture("drive-move-1-waiting-for-steam-to-quit", model)
    model.moveWaitLimit = 2
    check("after its limit of waiting the window says what to quit, and still starts nothing",
          wait(15) { model.moveWaitedLong } && model.operation == nil)
    picture("drive-move-1b-waited-long", model)
    // nothing else may make a bottle while the move is owed
    model.run(.install)
    model.run(.repair)
    RunLoop.current.run(until: Date().addingTimeInterval(1))
    check("an install or a repair is refused while the move is owed: nothing started, nothing was made in the shared folder",
          model.operation == nil && model.failure == nil && !FileManager.default.fileExists(atPath: shared + "/bottle/system.reg"))
    // (the other apps' question about such an install: this app never draws it, and no install waits behind it)
    check("the app asks nothing about the old install: it is its own", !model.asksOldInstall && !model.old.somethingWaits)
    // that Wine has quit: the move starts by itself
    var steps: [Int] = []
    setenv("QOM_TEST_RUNNING", "", 1)
    let began = wait(20) { model.operation == .move }
    check("the Wine that was in the way has quit: the move starts by itself", began)
    picture("drive-move-2-moving", model)
    let ended = wait(180) {
      if model.stepIndex > 0 && steps.last != model.stepIndex { steps.append(model.stepIndex) }
      return model.operation == nil
    }
    check("the move ended", ended)
    check("without a failure\(model.failure.map { ": \($0)" } ?? "")", model.failure == nil)
    check("the window followed its steps up to the fourth (seen: \(steps))", steps.last == 4 && steps == steps.sorted())
    check("Steam, its login and the game are in the shared folder, and the old bottle is gone from where it was",
          FileManager.default.fileExists(atPath: steam + "/config/loginusers.vdf")
          && FileManager.default.fileExists(atPath: steam + "/steamapps/common/Quake Live/quakelive_steam.exe")
          && !FileManager.default.fileExists(atPath: old + "/bottle"))
    check("the backend says so: no move is owed, Quake Live is installed, and the window shows Play",
          wait(20) { !model.moveOwed && !model.showsMove && model.phase == .ready })
    check("the settings came with it: 125 fps, Retina off, Steam kept after the game", wait(10) { model.fps == 125 && !model.retina && !model.quitSteamWithGame })
    check("never by wineboot -u, which would start Steam", !text(shared + "/calls.log").contains("wineboot -u") && text(shared + "/calls.log").contains("wineboot --init"))
    picture("drive-move-3-moved-ready-to-play", model)
    // 0.1.0's folder is left whole but for its bottle, and nothing of it is used any more
    var revealed: [String] = []
    model.reveal = { revealed.append($0.path) }
    check("the old folder still has its engine: nothing of it was removed", FileManager.default.fileExists(atPath: old + "/engine"))
    if model.status["old_ql_folder"] != nil {
      check("the window says the old folder is no longer used, with its size once that is measured",
            model.oldFolder?.path == old && wait(20) { model.oldFolderBytes != nil } && model.oldFolderLine.contains("no longer used"))
      model.showOldFolder()
      check("Show in Finder is asked for that folder, and nothing is removed", revealed == [old] && FileManager.default.fileExists(atPath: old + "/engine"))
      picture("drive-move-4-the-old-folder-line", model)
    } else {
      lines.append("note  the backend does not say yet that the old folder is no longer used (old_ql_folder): its line is not checked")
    }
    // the next start of the app: nothing is moved again
    let again = QuakeLivePlatformModel(appName: appName, script: QLApp.script)
    QLApp.own(again)
    again.start()
    check("the app started again: no move is owed and none starts", wait(30) { again.loaded } && settles { !again.moveOwed && again.operation == nil && again.phase == .ready })
  }

  // MARK: A first install

  private static func install(_ model: QuakeLivePlatformModel) {
    model.start()
    check("the first status came", wait(30) { model.loaded })
    check("nothing is installed and there is no older install: the window shows Download on Steam, no step done",
          model.phase == .setup && !model.showsMove && !model.steps.contains { $0.there })
    picture("drive-1-install", model)
    var steps: [Int] = []
    model.run(.install)
    check("the install runs", model.operation == .install)
    let ended = wait(180) {
      if model.stepIndex > 0 && steps.last != model.stepIndex { steps.append(model.stepIndex) }
      return model.operation == nil
    }
    check("the install ended", ended)
    check("without a failure\(model.failure.map { ": \($0)" } ?? "")", model.failure == nil)
    check("the window followed its steps up to the fifth (seen: \(steps))", steps.last == 5 && steps == steps.sorted())
    check("then the window waits for Steam's download", wait(15) { model.phase == .waitingForGame })
    check("and shows the 250 of 1,000 bytes Steam has", wait(15) { model.gameDownload == ByteProgress(done: 250, total: 1000) })
    picture("drive-2-waiting-for-the-download", model)
  }

  // MARK: The installed game

  private static func ready(_ model: QuakeLivePlatformModel, root: String) {
    let steam = root + "/support/bottle/drive_c/Program Files (x86)/Steam"
    model.start()
    check("the first status came", wait(30) { model.loaded })
    check("the game is installed: the window shows Play", model.phase == .ready && !model.starting && !model.gameRunning)
    check("the settings are the defaults: 250, Retina on, Steam quits with the game", model.fps == 250 && model.retina && model.quitSteamWithGame)
    check("Steam remembers no login: no row for Steam in the background", !model.steamSignedIn)
    picture("drive-3-ready", model)

    // each setting, through the backend and back
    for (key, value, holds) in [
      ("fps", "125", { model.fps == 125 }), ("retina", "off", { !model.retina }), ("quitsteam", "off", { !model.quitSteamWithGame }),
      ("steambg", "off", { !model.steamInBackground }),
    ] as [(String, String, () -> Bool)] {
      check("\(key) \(value): the backend took it and the status says so", change(model, key, value) && holds())
    }
    let own = text(root + "/support/settings/quakelive.conf"), shared = text(root + "/support/settings/shared.conf")
    check("the frame cap is in Quake Live's file, the shared settings in the shared file",
          own.contains("fps=125") && !own.contains("retina") && shared.contains("retina=off") && shared.contains("quitsteam=off"))
    picture("drive-4-settings-changed", model)
    for (key, value) in [("fps", "250"), ("retina", "on"), ("quitsteam", "on"), ("steambg", "on")] { _ = change(model, key, value) }
    check("and back to the defaults", model.fps == 250 && model.retina && model.quitSteamWithGame && model.steamInBackground)

    // a whole start: Play, then what the backend reads, stage by stage
    model.play()
    check("Play was taken", wait(20) { !model.launching } && model.playError == nil)
    check("Starting Steam", wait(10) { model.launchStage == "steam" })
    picture("drive-5-starting-steam", model)
    setenv("QOM_TEST_RUNNING", "session steam", 1)
    check("Steam is up and waits for the sign-in", wait(10) { model.launchStage == "signin" && model.sessionRunning })
    picture("drive-6-waiting-for-the-sign-in", model)
    log(steam + "/logs/bootstrap_log.txt", "[2099-01-01 00:00:00] Downloading update (1,024 of 40,960 KB)...")
    check("Steam updates itself", wait(10) { model.launchStage == "steamupdate" })
    log(steam + "/logs/bootstrap_log.txt", "[2099-01-01 00:00:05] Verifying installation...")
    check("and is done with that", wait(10) { model.launchStage == "signin" })
    log(steam + "/logs/connection_log.txt", "[2099-01-01 00:00:10] [Logged On, 4, 7] [U:1:1] RecvMsgClientLogOnResponse() : processing complete")
    check("Steam is signed in: Starting Quake Live", wait(10) { model.launchStage == "game" })
    log(steam + "/logs/content_log.txt", "[2099-01-01 00:00:11] AppID 282440 state changed : Update Required,Update Queued,Update Running,")
    check("Steam updates the game first", wait(10) { model.launchStage == "update" })
    picture("drive-7-steam-updates-the-game", model)
    log(steam + "/logs/content_log.txt", "[2099-01-01 00:00:40] AppID 282440 state changed : Fully Installed,App Running,")
    check("the update is through", wait(10) { model.launchStage == "game" })
    setenv("QOM_TEST_RUNNING", "session steam quakelive", 1)
    check("the game's process is there, its picture not yet", wait(10) { model.gameRunning && model.launchStage == "game" })
    picture("drive-8-starting-the-game", model)
    log(root + "/logs/glmt-quakelive_steam.log", "glmt: Metal device")
    check("glmt has written: Quake Live Is Running", wait(10) { model.gameRunning && !model.starting })
    check("and no problem is shown", model.launchProblem == nil && model.playError == nil)
    picture("drive-9-running", model)

    // Quit Steam under a running game: the backend asks, the window puts the question
    var asked: [String] = []
    model.ask = { question in asked.append(question); return false }
    model.stopSteam()
    check("Quit Steam under a running game: the backend's question reaches the person", wait(15) { !asked.isEmpty && !model.stopping })
    check("the question names the game", asked.first == "Quake Live is running. Quit Steam anyway?")
    model.refresh()
    check("a no leaves Steam and the game", wait(10) { model.sessionRunning && model.gameRunning })

    // the app's window, for Steam's life; and quitting the app, which asks nothing while no
    // long command runs and leaves Steam to the backend's rule
    model.appOpened(appWindowName)
    model.refresh()
    check("the app's window is said open", wait(15) { (model.status["apps_open"] ?? "").split(separator: " ").contains(Substring(appWindowName)) })
    var replies: [Bool] = []
    var quitAsked: [String] = []
    model.askQuit = { question in quitAsked.append(question); return false }
    model.quit(app: appWindowName) { replies.append($0) }
    check("quitting the app while the game runs: no question, the window said closed, the app may quit", wait(40) { replies == [true] } && quitAsked.isEmpty)
    model.refresh()
    check("the game and Steam are still there: the backend keeps Steam for a running game",
          wait(15) { (model.status["apps_open"] ?? "").isEmpty } && model.sessionRunning && model.gameRunning)

    // The game has quit on its own, with the app gone: Steam is the backend's to quit, by the
    // step its own watcher of a start runs then (after-game). The test's Wine starts no watcher,
    // so that step is run here as the watcher would run it.
    setenv("QOM_TEST_RUNNING", "session steam", 1)
    model.refresh()
    RunLoop.current.run(until: Date().addingTimeInterval(4))
    check("a game that has gone: the window does not quit Steam itself", !model.stopping && model.sessionRunning)
    var after = ""
    model.command(["after-game", "quakelive"]) { output, _ in after = output.isEmpty ? "nothing" : output }
    check("the backend's step after a game, with no app open: Steam is quit", wait(40) { !after.isEmpty } && after.contains("@done quit"))
    setenv("QOM_TEST_RUNNING", "", 1)
    model.refresh()
    check("Steam is gone, Play is back", wait(15) { !model.sessionRunning && !model.gameRunning && !model.starting })

    // a start whose session ends before the game comes
    model.play()
    check("Play again", wait(20) { !model.launching } && model.playError == nil)
    check("no session after twelve seconds: the window says Steam quit before the game", wait(30) { model.launchProblem == .failed })
    check("and Play is there to try again", !model.starting && !model.gameRunning)
    picture("drive-10-steam-quit-before-the-game", model)

    // A Steam that does not come up (the backend's own test has the stalling Steam): what the
    // window makes of the backend's two words, on a model without a backend.
    let probe = QuakeLivePlatformModel(appName: appName, previewStatus: Render.ready)
    probe.apply(Render.ready.merging(["session": "running", "launch": "steamretry"]) { $1 })
    check("launch=steamretry: a start is still under way and nothing is called a problem",
          probe.starting && probe.launchStage == "steamretry" && probe.launchProblem == nil)
    probe.apply(Render.ready.merging(["launch": "steamstuck"]) { $1 })
    check("launch=steamstuck: no start is under way, and the window says Steam did not come up",
          !probe.starting && probe.launchStage.isEmpty && probe.launchProblem == .stuck)
    probe.apply(Render.ready)
    check("the backend says it once: it stays in the window after the next status", probe.launchProblem == .stuck)
    picture("drive-10b-steam-did-not-come-up", probe)

    // quitting the app while a long command runs asks first
    model.run(.repair)
    check("a repair runs", model.operation == .repair)
    model.quit(app: appWindowName) { replies.append($0) }
    check("quitting the app while it runs asks first, and a no leaves it running", quitAsked.count == 1 && replies == [true, false] && model.operation == .repair)
    check("the repair ended", wait(120) { model.operation == nil } && model.failure == nil)

    // Uninstall (without its question: that is an alert): the game goes, the shared parts stay
    model.run(.uninstall)
    check("Uninstall ended", wait(120) { model.operation == nil })
    check("the window is back at Download on Steam", wait(15) { model.phase == .setup })
    check("with the shared parts marked as here", model.steps.filter { $0.there }.map(\.id) == [1, 2, 3, 4])
    picture("drive-11-uninstalled", model)
  }

  // MARK: Helpers

  // one setting through the backend; true when the backend took it
  private static func change(_ model: QuakeLivePlatformModel, _ key: String, _ value: String) -> Bool {
    _ = wait(15) { !model.settingBusy }
    model.set(key, value)
    guard wait(15, until: { !model.settingBusy }) else { return false }
    model.refresh()
    RunLoop.current.run(until: Date().addingTimeInterval(1.2))
    return model.settingError == nil && model.status[key] == value
  }

  // a status later: the model asked again and what is checked holds
  private static func settles(_ holds: () -> Bool) -> Bool {
    RunLoop.current.run(until: Date().addingTimeInterval(0.5))
    return wait(20, until: holds)
  }

  private static func text(_ path: String) -> String { (try? String(contentsOfFile: path, encoding: .utf8)) ?? "" }

  private static func end(_ name: String) -> Never {
    lines.append(failures == 0 ? "\(lines.filter { $0.hasPrefix("ok") }.count) passed, 0 failed" : "\(failures) FAILED")
    let text = lines.joined(separator: "\n") + "\n"
    try? text.write(to: folder.appendingPathComponent("drive-\(name).txt"), atomically: true, encoding: .utf8)
    print(text, terminator: "")
    exit(failures == 0 ? 0 : 1)
  }

  private static func check(_ what: String, _ holds: Bool) {
    lines.append((holds ? "ok    " : "FAIL  ") + what)
    if !holds { failures += 1 }
  }

  private static func wait(_ seconds: TimeInterval, until done: () -> Bool) -> Bool {
    let limit = Date().addingTimeInterval(seconds)
    while !done() {
      if Date() > limit { return false }
      RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    }
    return true
  }

  private static func picture(_ name: String, _ model: QuakeLivePlatformModel) {
    KitPicture.write(QuakeLiveWindow(model: model, updates: updates), background: Theme.ql.bg, to: folder.appendingPathComponent("\(name).png"))
  }

  private static func log(_ path: String, _ line: String) {
    let url = URL(fileURLWithPath: path)
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let old = (try? Data(contentsOf: url)) ?? Data()
    try? (old + Data((line + "\r\n").utf8)).write(to: url)
  }
}
