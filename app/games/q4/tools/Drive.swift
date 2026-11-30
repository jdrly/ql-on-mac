// The Quake 4 window's model against the shared backend (scripts/qom.zsh), without a window and
// without a click, in a sandbox: QOM_ROOT and QOM_TEST_ENGINE have to be set, with the stand-ins
// of scripts/test-platform.zsh (an engine whose "wine" only writes down what it was asked).
// QOM_SCRIPT names the backend. app/games/q4/test-window.zsh runs the three scenarios and
// changes the sandbox between them as Steam and the person would:
//   old       a QL on Mac 0.1.0 install is found: the question, Not Now, Open QL on Mac (a stand-in:
//             nothing opens), Start with a New Steam and the install that waited
//   install   the first status, Install to its end, the wait for Steam's download
//   ready     the game is in Steam, Q4Max is not: the settings through the backend and back,
//             the lighting switch written and refused, a file that is not Q4Max
//   mod       Q4Max is there: its lines, a server of one's own, a whole start stage by stage,
//             the question before Steam is quit under a running game, the app's window said
//             open and closed, a start that fails, Uninstall
// Every check is a line in drive-<scenario>.txt, every stage a picture. No Wine starts.

import AppKit
import SwiftUI

@MainActor
enum QuakeFourDrive {
  private static var folder = URL(fileURLWithPath: ".")
  private static var lines: [String] = []
  private static var failures = 0
  private static let updates = AppUpdates(version: "0.1.0", available: false, automatic: false, setAutomatic: { _ in }, check: {})

  static func run(into folder: URL, scenario: String) -> Never {
    NSApplication.shared.setActivationPolicy(.prohibited)
    QuakeFourDrive.folder = folder
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let environment = ProcessInfo.processInfo.environment
    guard Kit.registerFonts(), let root = environment["QOM_ROOT"], root.hasPrefix("/"), environment["QOM_TEST_ENGINE"] != nil,
          let script = environment["QOM_SCRIPT"], script.hasPrefix("/") else {
      check("the fonts are there, and QOM_ROOT, QOM_TEST_ENGINE and QOM_SCRIPT are set (this only ever runs in a sandbox)", false)
      end(scenario)
    }
    setenv("QOM_TEST_RUNNING", "", 1)
    let model = QuakeFourModel(appName: "Quake 4 on Mac", script: URL(fileURLWithPath: script))
    model.start()
    check("the first status came", wait(30) { model.loaded })
    switch scenario {
    case "old": old(model)
    case "install": install(model)
    case "ready": ready(model, root: root)
    case "mod": mod(model, root: root)
    default: check("the scenario is old, install, ready or mod", false)
    }
    end(scenario)
  }

  // A QL on Mac 0.1.0 install is in the sandbox (its bottle, not moved) and nothing is shared
  // yet: the window asks which way to go before it makes a second Steam.
  private static func old(_ model: QuakeFourModel) {
    var opened = 0
    var found = true
    model.old.open = { opened += 1; return found }
    check("QL on Mac 0.1.0 is found, nothing is shared: the window asks in Install's place", model.old.there && model.asksOldInstall && model.phase == .setup)
    picture("drive-old-1-the-question", model)
    model.old.notNow()
    check("Not Now: Install is back", !model.asksOldInstall && model.phase == .setup && model.operation == nil)
    model.run(.install)
    check("Download on Steam then asks again, and nothing has started", model.asksOldInstall && model.operation == nil && model.old.somethingWaits)
    model.old.openOldApp()
    check("Open QL on Mac: asked of macOS once, nothing else done", opened == 1 && model.old.problem == nil && model.operation == nil && model.asksOldInstall)
    found = false
    model.old.openOldApp()
    check("QL on Mac not found on this Mac: the window says so", opened == 2 && (model.old.problem ?? "").contains("was not found"))
    model.old.way = .newSteam
    picture("drive-old-2-a-new-steam-chosen", model)
    model.old.startWithNewSteam()
    check("Start with a New Steam: the install that waited starts", model.operation == .install && !model.asksOldInstall && model.old.problem == nil)
    check("it ends without a failure\(model.failure.map { ": \($0)" } ?? "")", wait(180) { model.operation == nil } && model.failure == nil)
    check("a Steam of the shared folder is there now: the question is gone for good", wait(15) { model.status["bottle"] == "ok" } && !model.old.there && !model.asksOldInstall)
    check("and the window waits for Steam's download", wait(15) { model.phase == .waitingForGame })
    picture("drive-old-3-installed-beside-it", model)
  }

  private static func install(_ model: QuakeFourModel) {
    check("nothing is installed: the window shows Install, no step done", model.phase == .setup && !model.steps.contains { $0.there })
    picture("drive-1-install", model)
    var steps: [Int] = []
    model.run(.install)
    check("Install runs", model.operation == .install)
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

  private static func ready(_ model: QuakeFourModel, root: String) {
    check("the game is installed: the window shows Play", model.phase == .ready && !model.starting && !model.gameRunning)
    check("Q4Max is not there: Play opens the menu, and a server of one's own is not offered", model.mod == .none && model.opens == .menu && !model.modOn)
    picture("drive-3-ready-without-q4max", model)

    // each setting, through the backend and back
    for (key, value, holds) in [
      ("tick", "90", { model.tick == 90 && model.framesPerSecond == 91 }), ("bots", "2", { model.bots == 2 }),
      ("warmup", "on", { model.warmup }), ("retina", "off", { !model.retina }), ("quitsteam", "off", { !model.quitSteamWithGame }),
    ] as [(String, String, () -> Bool)] {
      check("\(key) \(value): the backend took it and the status says so", change(model, key, value) && holds())
    }
    let own = (try? String(contentsOfFile: root + "/support/settings/quake4.conf", encoding: .utf8)) ?? ""
    let shared = (try? String(contentsOfFile: root + "/support/settings/shared.conf", encoding: .utf8)) ?? ""
    check("the game's settings are in its own file, the shared ones in the shared file",
          own.contains("tick=90") && !own.contains("retina") && shared.contains("retina=off") && shared.contains("quitsteam=off"))
    for (key, value) in [("tick", "240"), ("bots", "0"), ("warmup", "off"), ("retina", "on"), ("quitsteam", "on")] { _ = change(model, key, value) }

    // the lighting: without a saved config the switch is the setting; under a running game it is refused
    check("lighting per light: taken", change(model, "lighting", "perlight") && model.lighting == .perLight)
    setenv("QOM_TEST_RUNNING", "session steam quake4", 1)
    model.set("lighting", "ambient")
    check("lighting under a running game: refused, and the row has the backend's reason",
          wait(15) { model.settingError?.key == "lighting" } && (model.settingError?.message ?? "").hasPrefix("Quit Quake 4 first"))
    model.refresh()
    check("and the switch is back at per light", wait(10) { model.lighting == .perLight })
    picture("drive-4-lighting-refused", model)
    setenv("QOM_TEST_RUNNING", "", 1)
    check("with the game gone the switch works", change(model, "lighting", "ambient") && model.lighting == .ambient && model.settingError == nil)

    // a file that is not the mod
    let wrong = URL(fileURLWithPath: root + "/not-q4max.zip")
    try? Data("not a zip".utf8).write(to: wrong)
    model.addMod(wrong)
    check("a wrong file: the row turns while the backend looks at it", model.mod == .adding)
    check("then it is refused with the backend's reason", wait(20) { !model.addingMod } && (model.modError ?? "").contains("is not q4max082.zip"))
    check("and Q4Max is still not there", wait(10) { model.mod == .none })
    picture("drive-5-not-the-mod", model)
  }

  private static func mod(_ model: QuakeFourModel, root: String) {
    let steam = root + "/support/bottle/drive_c/Program Files (x86)/Steam"
    check("Q4Max is there and on: version 0.82", model.mod == .added(version: "0.82") && model.modOn)
    check("the maps are the ones the game's files hold", model.maps == ["q4dm1", "q4dm7"])
    check("Play opens a server of one's own", change(model, "opens", "server") && model.opens == .server)
    check("on another map", change(model, "map", "q4dm1") && model.map == "q4dm1")
    picture("drive-6-my-own-server", model)
    check("Q4Max off: only the menu again", change(model, "q4max_on", "off") && !model.modOn && model.opens == .menu)
    check("Q4Max on again: the server is still chosen", change(model, "q4max_on", "on") && model.opens == .server)

    // a whole start: Play, then what the backend reads, stage by stage
    model.play()
    check("Play was taken", wait(20) { !model.launching } && model.playError == nil)
    check("Starting Steam", wait(10) { model.launchStage == "steam" })
    setenv("QOM_TEST_RUNNING", "session steam", 1)
    check("Steam is up and waits for the sign-in", wait(10) { model.launchStage == "signin" && model.sessionRunning })
    log(steam + "/logs/connection_log.txt", "[2099-01-01 00:00:10] [Logged On, 4, 7] [U:1:1] RecvMsgClientLogOnResponse() : processing complete")
    check("Steam is signed in: Starting Quake 4", wait(10) { model.launchStage == "game" })
    log(steam + "/logs/content_log.txt", "[2099-01-01 00:00:11] AppID 2210 state changed : Update Required,Update Queued,Update Running,")
    check("Steam updates the game first", wait(10) { model.launchStage == "update" })
    log(steam + "/logs/content_log.txt", "[2099-01-01 00:00:40] AppID 2210 state changed : Fully Installed,App Running,")
    check("the update is through", wait(10) { model.launchStage == "game" })
    setenv("QOM_TEST_RUNNING", "session steam quake4", 1)
    check("the game's process is there, its picture not yet", wait(10) { model.gameRunning && model.launchStage == "game" })
    picture("drive-7-starting", model)
    log(root + "/logs/glmt-quake4.log", "glmt: Metal device")
    check("glmt has written: Quake 4 Is Running", wait(10) { model.gameRunning && !model.starting })
    picture("drive-8-running", model)

    // Quit Steam under a running game: the backend asks, the window puts the question
    var asked: [String] = []
    model.ask = { question in asked.append(question); return false }
    model.stopSteam()
    check("Quit Steam under a running game: the backend's question reaches the person", wait(15) { !asked.isEmpty && !model.stopping })
    check("the question names the game", asked.first == "Quake 4 is running. Quit Steam anyway?")
    model.refresh()
    check("a no leaves Steam and the game", wait(10) { model.sessionRunning && model.gameRunning })
    setenv("QOM_TEST_RUNNING", "session quake4", 1)
    model.ask = { _ in true }
    var quit = false
    model.stopSteam(force: false) { quit = true }
    check("a yes quits it", wait(40) { quit && !model.stopping })
    setenv("QOM_TEST_RUNNING", "", 1)
    model.refresh()
    check("and Play is back", wait(15) { !model.sessionRunning && !model.gameRunning && !model.starting })

    // the game has quit on its own: the backend sees to Steam, the window does not
    setenv("QOM_TEST_RUNNING", "session steam", 1)
    model.refresh()
    RunLoop.current.run(until: Date().addingTimeInterval(4))
    check("a game that has gone: the window does not quit Steam itself", !model.stopping && model.sessionRunning)

    // the app's window, for Steam's life
    model.appOpened("quake4")
    model.refresh()
    check("the app's window is said open", wait(15) { (model.status["apps_open"] ?? "").split(separator: " ").contains("quake4") })
    var closed = false
    setenv("QOM_TEST_RUNNING", "session", 1)
    model.appClosed("quake4") { closed = true }
    check("and closed", wait(40) { closed })
    setenv("QOM_TEST_RUNNING", "", 1)
    model.refresh()
    check("with no app's window open any more", wait(15) { (model.status["apps_open"] ?? "").isEmpty })

    // a start whose session ends before the game comes
    model.play()
    check("Play again", wait(20) { !model.launching } && model.playError == nil)
    check("no session after twelve seconds: the window says Steam quit before the game", wait(30) { model.launchProblem == .failed })
    picture("drive-9-steam-quit-before-the-game", model)

    // Uninstall (without its question: that is an alert): the game goes, the shared parts stay
    model.run(.uninstall)
    check("Uninstall ended", wait(120) { model.operation == nil })
    check("the window is back at Install", wait(15) { model.phase == .setup })
    check("with the shared parts marked as here", model.steps.filter { $0.there }.map(\.id) == [1, 2, 3, 4])
    picture("drive-10-uninstalled", model)
  }

  // MARK: Helpers

  // one setting through the backend; true when the backend took it
  private static func change(_ model: QuakeFourModel, _ key: String, _ value: String) -> Bool {
    _ = wait(15) { !model.settingBusy }
    model.set(key, value)
    guard wait(15, until: { !model.settingBusy }) else { return false }
    model.refresh()
    RunLoop.current.run(until: Date().addingTimeInterval(1.2))
    return model.settingError == nil && model.status[key] == value
  }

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

  private static func picture(_ name: String, _ model: QuakeFourModel) {
    KitPicture.write(QuakeFourWindow(model: model, updates: updates), background: Theme.q4.bg,
                     to: folder.appendingPathComponent("\(name).png"))
  }

  private static func log(_ path: String, _ line: String) {
    let url = URL(fileURLWithPath: path)
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let old = (try? Data(contentsOf: url)) ?? Data()
    try? (old + Data((line + "\r\n").utf8)).write(to: url)
  }
}
