// The pack's model against the shared backend (scripts/qom.zsh), without a window and without a
// click, in a sandbox: the stand-ins of scripts/test-platform.zsh (an engine whose "wine" only
// writes down what it was asked, a stand-in for nQuake's files and for Quake II's demo, and a
// stand-in for macOS's `open`). It refuses to run without every one of them: outside the sandbox
// an install would download, and Play would open a game on the display.
// app/games/pack/test-window.zsh runs the two scenarios and changes the sandbox between them as
// Steam and the person would:
//   first   nothing installed; Install All Four to its end, step by step; the two native games
//           there on their free data, the two Steam games downloading; Quake's panel: its
//           source, Play through the backend, a folder looked at (nothing written) and taken by
//           Play, Download on Steam up to Steam's page
//   ready   all four there: each game's stage, a shared setting and a game's own through the
//           backend and back, a whole start of Quake 4 stage by stage, the question before Steam is quit, the window
//           said open and closed, one game uninstalled and installed again alone, everything
//           uninstalled
//   old     a QL on Mac 0.1.0 install is found: the question, Not Now, Open QL on Mac (a stand-in:
//           nothing opens), Start with a New Steam and the install that waited, on the game's
//           own stage; then Quake installed from its panel
//   resume  the same, in a fresh sandbox: Quake's Download on Steam waits behind the question and
//           goes on by itself after "Start with a New Steam"
// Every check is a line in drive-<scenario>.txt, every stage a picture. No Wine starts and no
// question is put on screen: the model's alerts are answered here.

import AppKit
import SwiftUI

@MainActor
enum PackDrive {
  private static var folder = URL(fileURLWithPath: ".")
  private static var lines: [String] = []
  private static var failures = 0
  private static let updates = AppUpdates(version: "0.1.0", available: false, automatic: false, setAutomatic: { _ in }, check: {})
  private static var questions: [String] = []
  private static var answer = false

  // `script` is the backend to drive: an app hands in its bundle's own; without one QOM_SCRIPT names it
  static func run(into folder: URL, scenario: String, script own: URL? = nil) -> Never {
    NSApplication.shared.setActivationPolicy(.prohibited)
    PackDrive.folder = folder
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let environment = ProcessInfo.processInfo.environment
    func path(_ name: String) -> String? { environment[name].flatMap { $0.hasPrefix("/") ? $0 : nil } }
    guard Kit.registerFonts(), let root = path("QOM_ROOT"), path("QOM_TEST_ENGINE") != nil, path("QOM_TEST_STEAM") != nil,
          let script = own?.path ?? path("QOM_SCRIPT"), let open = path("QOM_TEST_OPEN"), path("Q1_NQUAKE_URL") != nil, path("Q1_NQUAKE_LIST") != nil,
          path("Q2_TEST_DEMO") != nil, let owned = path("PACK_TEST_OWNED"), let empty = path("PACK_TEST_EMPTY"),
          let total = Int64(environment["PACK_TEST_FREE_TOTAL"] ?? ""), let slowed = path("PACK_TEST_SLOWED") else {
      check("the fonts are there, and the sandbox's stand-ins are all named (QOM_ROOT, QOM_TEST_ENGINE, QOM_TEST_STEAM, QOM_SCRIPT, "
            + "QOM_TEST_OPEN, Q1_NQUAKE_URL, Q1_NQUAKE_LIST, Q2_TEST_DEMO, PACK_TEST_OWNED, PACK_TEST_EMPTY, PACK_TEST_FREE_TOTAL, "
            + "PACK_TEST_SLOWED): this only ever runs in a sandbox", false)
      end(scenario)
    }
    setenv("QOM_TEST_RUNNING", "", 1)
    // a test of an app's bundle says which bundle: the backend has to be that copy's own
    if let bundle = path("PACK_TEST_BUNDLE") {
      check("the backend is the bundle's own: \(script)", script == bundle + "/Contents/Resources/qom.zsh")
      check("the fonts and the art come from the bundle", Kit.resources.path == bundle + "/Contents/Resources" && PackArt.files.allSatisfy { Kit.art($0) != nil })
    }
    let model = PackModel(appName: "Quakes on Mac", script: URL(fileURLWithPath: script))
    model.ask = { title, _, _ in
      questions.append(title)
      return answer
    }
    model.quake4.ask = { question in
      questions.append(question)
      return answer
    }
    model.quakeLive.ask = model.quake4.ask
    model.start()
    check("the first status came", wait(30) { model.loaded })
    let opened = URL(fileURLWithPath: open).deletingLastPathComponent().appendingPathComponent("open.log").path
    switch scenario {
    case "first": first(model, root: root, opened: opened, owned: owned, empty: empty, total: total, slowed: slowed)
    case "ready": ready(model, root: root)
    case "old": old(model)
    case "resume": resume(model, root: root)
    default: check("the scenario is first, ready, old or resume", false)
    }
    end(scenario)
  }

  private typealias Game = PackModel.Game

  private static func first(_ model: PackModel, root: String, opened: String, owned: String, empty: String, total: Int64, slowed: String) {
    check("nothing is installed: the stage offers all four in one go",
          model.nothingInstalled && model.showsInstall && model.installGames == Game.allCases && model.installHeading == "All four, in one go")
    check("its five rows, none done", model.installRows.count == 5 && model.installRows.allSatisfy { $0.state == .pending })
    check("the rows stand in the backend's order", model.installRows.map(\.id) == [1, 4, 2, 3, 5])
    check("the backend has the app's parts: the components, both native games' bundles, all four games",
          (model.shared["components"] ?? "missing") != "missing" && model.lines[.quake]?["bundle"] == "yes" && model.lines[.quake2]?["bundle"] == "yes"
          && model.shared["games"] == "quake quake2 quake4 quakelive")
    picture("drive-1-first-start", model)
    model.windowOpened()
    check("the window is said open", settles { (model.shared["apps_open"] ?? "").contains("pack") })

    // Install All Four
    var steps: [Int] = []
    var current: [Int] = []   // the row that was the running one, as the steps went by
    model.install(Game.allCases)
    check("Install All Four runs", model.installing == Game.allCases && model.showsInstall)
    // The test has slowed the fetch of Quake's free data (a curl in front of curl), so that the
    // window can be caught in the middle of it: what the box and the fifth row show then are
    // the backend's own counts.
    var box: ByteProgress?
    var row: PackModel.InstallRow?
    let caught = wait(300) {
      if model.installStep > 0 && steps.last != model.installStep { steps.append(model.installStep) }
      if let now = model.installRows.first(where: { $0.state == .current })?.id, current.last != now { current.append(now) }
      if case .downloading(let progress?) = model.state(of: .quake), progress.done > 0, progress.done < progress.total {
        box = progress
        row = model.installRows.first { $0.id == 5 }
        return true
      }
      return model.installing.isEmpty
    }
    check("the fetch was slowed by the test (its curl was called for nQuake's files)", text(slowed).contains("--parallel"))
    check("the window was caught in the middle of Quake's free data (the box: \(box.map { "\($0.done) of \($0.total) bytes" } ?? "nothing"))", caught && box != nil)
    check("its total is the sum of the files' sizes in the list, \(total) bytes", box?.total == total)
    check("the fifth row is the running one and shows the same bytes", row?.state == .current && row?.progress == box)
    check("the window followed the backend's steps up to the seventh (seen: \(steps))", steps.last == 7 && steps == steps.sorted())
    check("and its rows one after the other, top to bottom (seen: \(current))",
          current.last == 5 && current == current.reduce(into: [Int]()) { if !$0.contains($1) { $0.append($1) } }
          && zip(current, current.dropFirst()).allSatisfy { [1, 4, 2, 3, 5].firstIndex(of: $0)! < [1, 4, 2, 3, 5].firstIndex(of: $1)! })
    picture("drive-2-quakes-free-data-on-its-way", model)

    // Quitting the app in the middle of that
    var replies: [Bool] = []
    answer = false
    questions = []
    model.quit { replies.append($0) }
    check("Quit while an install runs asks first, and a no leaves the app and the install as they are",
          wait(10) { !replies.isEmpty } && replies == [false] && questions == ["Quit while installing?"] && !model.installing.isEmpty)
    answer = true
    model.quit { replies.append($0) }
    check("a yes: the install is stopped, the backend is told the window is gone, and the app may quit",
          wait(30) { replies.count == 2 } && replies[1] && model.installing.isEmpty)
    check("a stopped install is no failure\(model.failure.map { " (failure: \($0))" } ?? "")\(model.problem.map { " (problem: \($0))" } ?? "")",
          model.failure == nil && model.problem == nil)
    check("the window is said closed", settles { !(model.shared["apps_open"] ?? "").contains("pack") })
    check("the game script's fetch went with it: nothing is said busy", settles { (model.lines[.quake]?["busy"] ?? "").isEmpty && model.shared["busy"] == "no" })
    check("Quake 4 and Quake Live are in Steam's hands already; Quake and Quake II are still missing", wait(20) { model.missing == [.quake, .quake2] })

    // The app again: the rest
    steps = []
    model.install(model.missing)
    check("Install the Rest runs for the two", model.installing == [.quake, .quake2] && model.installHeading == "Installing the rest")
    let ended = wait(300) {
      if model.installStep > 0 && steps.last != model.installStep { steps.append(model.installStep) }
      return model.installing.isEmpty
    }
    check("the install ended", ended)
    check("without a failure\(model.failure.map { ": \($0)" } ?? "")", model.failure == nil)
    check("in its two steps (seen: \(steps))", steps.last == 2 && steps == steps.sorted())
    check("Quake and Quake II are there on their free data", wait(20) { model.state(of: .quake) == .free && model.state(of: .quake2) == .free })
    check("Quake 4 and Quake Live download in Steam, with the 250 of 1,000 bytes Steam has",
          wait(20) { model.state(of: .quake4) == .downloading(ByteProgress(done: 250, total: 1000))
                     && model.state(of: .quakelive) == .downloading(ByteProgress(done: 250, total: 1000)) })
    check("the window stands on the first game that can be played: Quake", model.selected == .quake && !model.showsInstall)
    check("nothing is missing any more: no install is offered", model.missing.isEmpty)

    // Quake's panel
    let quake = model.quake
    check("Quake's panel has the game script's account: ready on the shareware, which is in use",
          wait(20) { quake.loaded && quake.readyOn == .free } && quake.inUse == .free && quake.choice == .free)
    picture("drive-3-installed-quake-on-the-shareware", model)
    quake.play()
    check("Play: the backend opened the game's app", wait(30) { !quake.opening && quake.playing == nil } && quake.problem == nil
          && text(opened).contains("ezQuake.app"))
    setenv("QOM_TEST_RUNNING", "quake", 1)
    model.refresh()
    check("Quake runs: its box and its stage say so", wait(15) { model.state(of: .quake) == .running && quake.running })
    picture("drive-4-quake-running", model)
    let before = text(opened)
    quake.play()
    quake.select(.steam)
    RunLoop.current.run(until: Date().addingTimeInterval(1))
    check("while it runs nothing of its panel can be pressed", text(opened) == before && quake.choice == .free && !quake.opening)
    setenv("QOM_TEST_RUNNING", "", 1)
    model.refresh()
    check("Quake has ended", wait(15) { model.state(of: .quake) == .free && !quake.running })

    // a folder is looked at, and only Play takes it
    let source = root + "/support/games/quake/source"
    var done = false
    quake.look(at: empty) { done = true }
    check("a folder without the file: the row says so, in the script's words",
          wait(20) { done } && quake.folderState == "missing" && quake.folderMessage == "No pak1.pak in that folder." && !quake.canPlay)
    done = false
    quake.look(at: owned) { done = true }
    check("a folder with pak1.pak: found, and Play is ready", wait(20) { done } && quake.folderState == "ok" && quake.choice == .folder && quake.canPlay)
    check("looking wrote nothing: the game is still on the shareware", text(source).hasPrefix("free") && quake.readyOn == .free)
    picture("drive-5-a-folder-looked-at", model)
    quake.play()
    check("Play takes the folder and then opens the game",
          wait(60) { quake.playing == nil && !quake.opening && !quake.fetching && quake.readyOn == .folder } && quake.problem == nil
          && text(source).hasPrefix("folder") && text(opened).split(separator: "\n").filter { $0.contains("ezQuake.app") }.count == 2)
    check("the box says Installed now: it is the whole game", wait(15) { model.state(of: .quake) == .installed })
    check("and the folder is the one in use", quake.inUse == .folder)

    // Download on Steam: up to Steam's page for the game
    quake.select(.steam)
    check("Steam's Quake chosen and not there: the action is Download on Steam", quake.choice == .steam && quake.steam != "found")
    quake.getFromSteam()
    check("Download on Steam runs", quake.gettingFromSteam)
    check("the backend asked Steam for Quake's page", wait(60) { text(root + "/support/calls.log").contains("steam://install/2310") })
    model.refresh()
    // (How far Steam is with it the panel reads from the game script's `steam=` line. Here that
    // line stays at "no-engine": the script's own look at the engine is the real one, which the
    // sandbox's stand-in does not pass. So only the backend's side is checked.)
    check("the backend's status has Steam's download of the copy", wait(20) { model.lines[.quake]?["copy"] == "downloading" }
          && model.lines[.quake]?["copy_bytes"] == "250")
    check("the panel shows the steps of it, one of them the running one", quake.steamSteps.filter { $0.state == .current }.count == 1)
    picture("drive-6-getting-quake-from-steam", model)
    RunLoop.current.run(until: Date().addingTimeInterval(1.5))
    quake.cancel()
    check("Cancel: back at the choices, the game as it was", wait(10) { !quake.gettingFromSteam } && quake.readyOn == .folder)
  }

  private static func ready(_ model: PackModel, root: String) {
    check("all four are there",
          model.state(of: .quake) == .installed && model.state(of: .quake2) == .free && model.state(of: .quake4) == .installed
          && model.state(of: .quakelive) == .installed && model.missing.isEmpty)
    check("the window opens on the first of them", model.selected == .quake && !model.showsInstall)
    picture("drive-7-all-four", model)

    // each Steam game's stage is its own model, fed from the pack's one status
    model.select(.quakelive)
    check("Quake Live's stage: Play", wait(10) { model.quakeLive.phase == .ready } && model.quakeLive.fps == 250)
    picture("drive-8-quake-live", model)
    model.quakeLive.set("fps", "125")
    check("its frame cap through the backend and back", wait(20) { !model.quakeLive.settingBusy } && settles { model.lines[.quakelive]?["fps"] == "125" && model.quakeLive.fps == 125 })
    model.quakeLive.set("fps", "250")
    _ = wait(20) { !model.quakeLive.settingBusy }
    model.select(.quake4)
    check("Quake 4's stage: Play", wait(10) { model.quake4.phase == .ready })
    picture("drive-9-quake-4", model)

    // what is shared
    model.settingsOpen = true
    model.set("quitsteam", "off")
    check("a shared setting through the backend and back, to every game's model",
          settles { model.shared["quitsteam"] == "off" && !model.quitSteamWithGame && !model.quake4.quitSteamWithGame && !model.quakeLive.quitSteamWithGame }
          && text(root + "/support/settings/shared.conf").contains("quitsteam=off") && model.problem == nil)
    picture("drive-10-settings", model)
    model.set("quitsteam", "on")
    check("and back on", settles { model.quitSteamWithGame })
    model.settingsOpen = false

    // the window, for Steam's life; and quitting with nothing under way asks nothing
    model.windowOpened()
    check("the window is said open", settles { (model.shared["apps_open"] ?? "").contains("pack") })
    var replies: [Bool] = []
    questions = []
    model.quit { replies.append($0) }
    check("Quit with nothing under way: no question, the window said closed, the app may quit",
          wait(20) { !replies.isEmpty } && replies == [true] && questions.isEmpty && settles { !(model.shared["apps_open"] ?? "").contains("pack") })

    // Play of a Steam game, through its own model fed from the pack's status: a whole start,
    // stage by stage as the backend reads it
    let steam = root + "/support/bottle/drive_c/Program Files (x86)/Steam"
    let four = model.quake4
    four.play()
    check("Play Quake 4 was taken", wait(20) { !four.launching } && four.playError == nil)
    check("its stage: Starting Steam", wait(15) { four.launchStage == "steam" })
    setenv("QOM_TEST_RUNNING", "session steam", 1)
    check("Steam is up and waits for the sign-in", wait(15) { four.launchStage == "signin" && four.sessionRunning && model.sessionRunning })
    log(steam + "/logs/connection_log.txt", "[2099-01-01 00:00:10] [Logged On, 4, 7] [U:1:1] RecvMsgClientLogOnResponse() : processing complete")
    check("Steam is signed in: Starting Quake 4", wait(15) { four.launchStage == "game" })
    picture("drive-11-quake-4-starting", model)
    setenv("QOM_TEST_RUNNING", "session steam quake4", 1)
    check("the game's process is there, its picture not yet: the stage still says starting", wait(15) { four.gameRunning && four.launchStage == "game" })
    log(root + "/logs/glmt-quake4.log", "glmt: Metal device")
    check("glmt has written: Quake 4 Is Running", wait(15) { four.gameRunning && !four.starting })
    check("Quake 4 runs: its box says Running", wait(15) { model.state(of: .quake4) == .running && model.anyGameRunning })
    check("the other Steam game's model has the same session", model.quakeLive.sessionRunning && !model.quakeLive.gameRunning)
    check("an install is still on offer for nothing, and nothing else is at work", model.missing.isEmpty && model.canInstall)
    check("its menu does not offer Repair or Uninstall then", packGameMenu(model, .quake4).filter { $0.title.hasPrefix("Repair") || $0.title.hasPrefix("Uninstall") }.allSatisfy { !$0.enabled })
    picture("drive-12-quake-4-running", model)
    answer = false
    questions = []
    model.stopSteam()
    check("Quit Steam under a running game: the backend's question reaches the person, and a no leaves Steam",
          wait(20) { !questions.isEmpty && !model.stopping } && questions == ["Quit Steam?"] && settles { model.sessionRunning })
    setenv("QOM_TEST_RUNNING", "", 1)
    model.refresh()
    check("the game and Steam are gone", wait(15) { !model.sessionRunning && model.state(of: .quake4) == .installed })

    // one game uninstalled, and installed again alone
    model.select(.quake2)
    answer = true
    questions = []
    model.uninstall(.quake2)
    check("Uninstall Quake II asks first", questions == ["Uninstall Quake II?"])
    check("then the game is gone and the window stands on another", wait(30) { model.state(of: .quake2) == .notInstalled && model.busyWith[.quake2] == nil }
          && model.selected != .quake2 && model.problem == nil && model.missing == [.quake2])
    var steps: [Int] = []
    model.install([.quake2])
    check("Install in its box: the stage shows that install", model.installing == [.quake2] && model.selected == .quake2 && model.showsInstall
          && model.installHeading == "Installing Quake II")
    let ended = wait(180) {
      if model.installStep > 0 && steps.last != model.installStep { steps.append(model.installStep) }
      return model.installing.isEmpty
    }
    check("it ended without a failure, in one step (seen: \(steps))", ended && model.failure == nil && steps == [1])
    check("Quake II is back on its demo, on the stage", wait(20) { model.state(of: .quake2) == .free } && model.selected == .quake2 && !model.showsInstall)
    check("its panel has the script's account again", wait(20) { model.quake2.readyOn == .free })
    picture("drive-13-quake-ii-again", model)

    // everything
    answer = false
    questions = []
    model.uninstallEverything()
    check("Uninstall asks, and a no changes nothing", questions == ["Uninstall all four games?"] && settles { model.missing.isEmpty })
    answer = true
    model.uninstallEverything()
    check("a yes: nothing is installed, and the stage offers all four again",
          wait(60) { model.nothingInstalled } && model.problem == nil && settles { model.showsInstall && model.selected == nil && model.installGames == Game.allCases })
    picture("drive-14-everything-uninstalled", model)
  }

  // A QL on Mac 0.1.0 install is in the sandbox (its bottle, not moved) and nothing is shared
  // yet: the question before a second Steam is made, a Steam game installed alone on its own
  // stage, and Quake installed from its panel.
  private static func old(_ model: PackModel) {
    var opened = 0
    var found = true
    model.old.open = { opened += 1; return found }
    check("QL on Mac 0.1.0 is found, nothing is shared: the question has the stage", model.old.there && model.showsOldInstall && model.selected == nil)
    check("Quake Live's box says it is in QL on Mac, and offers no install", model.quakeLiveInOldApp)
    picture("drive-15-ql-on-mac-found", model)
    model.old.notNow()
    check("Not Now: the stage offers all four again", !model.showsOldInstall && model.showsInstall && model.installGames == Game.allCases)
    // every way to an install of a Steam game asks again first: the game's own button on its stage
    model.select(.quake4)
    check("Quake 4 on the stage, not installed: its own Download on Steam is there", !model.showsOldInstall && model.quake4.phase == .setup)
    model.quake4.run(.install)
    check("Download on Steam on Quake 4's stage asks again first, and nothing has started",
          model.showsOldInstall && model.selected == nil && model.quake4.operation == nil && model.installing.isEmpty)
    model.old.notNow()
    // Quake's Download on Steam, which makes a Steam too
    model.select(.quake)
    check("Quake on the stage: Steam's copy is the chosen row, and it is not there", wait(20) { model.quake.loaded } && model.quake.choice == .steam && model.quake.steam != "found")
    model.quake.getFromSteam()
    check("Download on Steam on Quake's stage asks again first, and nothing has started",
          model.showsOldInstall && !model.quake.gettingFromSteam && model.selected == nil)
    model.old.notNow()
    // and Install in the game's box
    model.boxInstall(.quake4)
    check("Install in Quake 4's box asks again first, and nothing has started",
          model.showsOldInstall && model.selected == nil && model.quake4.operation == nil && model.installing.isEmpty)
    model.old.openOldApp()
    check("Open QL on Mac: asked of macOS once, nothing else done", opened == 1 && model.old.problem == nil && model.showsOldInstall && model.canInstall)
    found = false
    model.old.openOldApp()
    check("QL on Mac not found on this Mac: the window says so", opened == 2 && (model.old.problem ?? "").contains("was not found"))
    model.old.way = .newSteam
    model.old.startWithNewSteam()
    check("Start with a New Steam: the install that waited starts, on Quake 4's own stage",
          model.quake4.operation == .install && model.selected == .quake4 && !model.showsOldInstall && !model.showsInstall && model.old.problem == nil)
    check("its box says Installing, and no other install is on offer meanwhile", model.state(of: .quake4) == .installing && !model.canInstall)
    var steps: [Int] = []
    let ended = wait(180) {
      if model.quake4.stepIndex > 0 && steps.last != model.quake4.stepIndex { steps.append(model.quake4.stepIndex) }
      return model.quake4.operation == nil
    }
    check("it ends without a failure, through its five steps (seen: \(steps))", ended && model.quake4.failure == nil && steps.last == 5 && steps == steps.sorted())
    check("Steam has Quake 4's page: the stage waits for the download, the box shows Steam's bytes",
          wait(20) { model.quake4.phase == .waitingForGame && model.state(of: .quake4) == .downloading(ByteProgress(done: 250, total: 1000)) })
    check("a Steam of the shared folder is there now: the question is gone, and Quake Live's box offers its install",
          settles { !model.old.there && !model.quakeLiveInOldApp && model.state(of: .quakelive) == .notInstalled })
    picture("drive-16-quake-4-waits-for-steam", model)

    // Quake, not installed: its panel, and Install with the shareware chosen
    model.boxInstall(.quake)
    let quake = model.quake
    check("Install in Quake's box puts the game on the stage and starts nothing", model.selected == .quake && model.installing.isEmpty && !model.showsInstall)
    check("its panel has the script's account: nothing chosen, nothing in use", wait(20) { quake.loaded } && quake.readyOn == nil && quake.inUse == nil && quake.choice == .steam)
    picture("drive-17-quake-not-installed", model)
    quake.select(.free)
    quake.install()
    check("Install with the shareware chosen: the panel fetches it", quake.fetching)
    check("then Quake is there on the shareware, in use, with Play",
          wait(120) { model.state(of: .quake) == .free && !quake.fetching } && settles { quake.readyOn == .free && quake.inUse == .free } && quake.problem == nil)
    picture("drive-18-quake-installed-from-its-panel", model)
  }

  // A fresh sandbox with a QL on Mac 0.1.0 install beside it: Quake's Download on Steam waits
  // behind the question, and after "Start with a New Steam" it goes on by itself.
  private static func resume(_ model: PackModel, root: String) {
    let calls = root + "/support/calls.log"
    model.old.open = { false }   // (nothing opens)
    check("QL on Mac 0.1.0 is found, nothing is shared: the question has the stage", model.old.there && model.showsOldInstall)
    model.old.notNow()
    model.select(.quake)
    check("Quake on the stage, not installed: Steam's copy is the chosen row, and it is not there",
          wait(20) { model.quake.loaded } && model.quake.choice == .steam && model.quake.steam != "found" && !model.installed(.quake))
    model.quake.getFromSteam()
    check("Download on Steam asks first: the question has the stage, nothing has started, and the download waits behind it",
          model.showsOldInstall && model.selected == nil && !model.quake.gettingFromSteam && model.old.somethingWaits && !text(calls).contains("steam://install/2310"))
    model.old.way = .newSteam
    model.old.startWithNewSteam()
    check("Start with a New Steam: Quake is back on the stage and its Download on Steam goes on by itself",
          model.selected == .quake && model.quake.gettingFromSteam && !model.showsOldInstall && !model.old.somethingWaits)
    check("the backend made what Steam needs and asked Steam for Quake's page", wait(60) { text(calls).contains("steam://install/2310") })
    check("a Steam of the shared folder is there now: the question is gone", settles { !model.old.there && !model.quakeLiveInOldApp })
    picture("drive-19-quakes-download-on-steam-after-the-question", model)
    RunLoop.current.run(until: Date().addingTimeInterval(1.5))
    model.quake.cancel()
    check("Cancel: back at the choices, nothing chosen", wait(10) { !model.quake.gettingFromSteam } && model.quake.readyOn == nil)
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

  private static func log(_ path: String, _ line: String) {
    let url = URL(fileURLWithPath: path)
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let old = (try? Data(contentsOf: url)) ?? Data()
    try? (old + Data((line + "\r\n").utf8)).write(to: url)
  }

  private static func picture(_ name: String, _ model: PackModel) {
    KitPicture.write(PackWindow(model: model, updates: updates), background: Theme.pack.bg, to: folder.appendingPathComponent("\(name).png"))
  }
}
