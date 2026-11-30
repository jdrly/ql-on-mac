// The pack: Quake, Quake II, Quake 4 and Quake Live in one window, on the shared backend
// (scripts/qom.zsh, docs/platform.md). This is the window's state: which games are there and how
// far each is, the one that is selected, an install that runs, and what is shared by all of them
// (Steam, the display, updates).
//
// One status is asked for all four games and handed on: the two Steam games' own models
// (QuakeFourModel, QuakeLivePlatformModel) are fed from it and keep no timer of their own. The
// two native games' panels are the first-start window's model on the shared backend
// (FirstStartModel, in the pack), asked again only while they are on screen or at work. An
// install of several games is the pack's (all four, or the ones missing), so that there is one
// of it at a time and one place that shows it. One Steam game alone is installed by its own
// model, in its own stage; one native game alone by its panel, from the source chosen there.

import AppKit
import Combine
import SwiftUI

@MainActor
final class PackModel: ObservableObject {
  enum Game: String, CaseIterable, Identifiable {
    case quake, quake2, quake4, quakelive

    var id: String { rawValue }
    var title: String {
      switch self {
      case .quake: return "Quake"
      case .quake2: return "Quake II"
      case .quake4: return "Quake 4"
      case .quakelive: return "Quake Live"
      }
    }
    var theme: Theme {
      switch self {
      case .quake: return .q1
      case .quake2: return .q2
      case .quake4: return .q4
      case .quakelive: return .ql
      }
    }
    // Steam installs and starts it in the Wine bottle; the other two are Mac programs
    var inSteam: Bool { self == .quake4 || self == .quakelive }
    // what its free data is called once it is there
    var freeName: String { self == .quake ? "Shareware" : "Demo" }
    var native: NativeGame? { self == .quake ? .quake : self == .quake2 ? .quake2 : nil }
  }

  // What a game's box says
  enum BoxState: Equatable {
    case notInstalled
    case installing              // an install of the pack's is at it
    case waitingForSteam         // its turn in Steam has not come, or the person has not confirmed it there
    case downloading(ByteProgress?)
    case free                    // a native game on its free data
    case installed
    case running
  }

  // One row of the install's list, as the design has five of them
  struct InstallRow: Identifiable {
    let id: Int
    let title: String
    let detail: String
    let state: StepState
    let progress: ByteProgress?
  }

  let appName: String
  let script: URL
  let isPreview: Bool
  let quake4: QuakeFourModel
  let quakeLive: QuakeLivePlatformModel
  let quake: FirstStartModel
  let quake2: FirstStartModel

  @Published var shared: [String: String] = [:]          // the status lines that are no game's
  @Published var lines: [Game: [String: String]] = [:]   // each game's own
  @Published var loaded = false
  @Published var selected: Game?
  @Published var settingsOpen = false
  @Published var installing: [Game] = []    // the games the running install is for; empty when none runs
  @Published var pagesOpened: Set<Game> = []   // Steam games whose install page an install of this window opened
  @Published var installStep = 0            // the backend's step, from 1
  @Published var installProgress: ByteProgress?
  @Published var failure: String?           // why the last install ended
  @Published var failedGames: [Game] = []   // and which games it was for
  @Published var busyWith: [Game: String] = [:]   // a game being repaired or uninstalled: what its box says
  @Published var problem: String?           // a short command that failed
  @Published var launching = false          // Steam's window was asked for
  @Published var stopping = false
  let old = OldInstallGate()                // the question about a QL on Mac 0.1.0 install (kit: OldInstall.swift)
  private var watching: Set<AnyCancellable> = []

  // How the backend's questions are put to the person: alerts. (A test puts its own answers here.)
  var ask: (_ title: String, _ text: String, _ yes: String) -> Bool = { title, text, yes in
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = title
    alert.informativeText = text
    alert.addButton(withTitle: yes)
    alert.addButton(withTitle: "Cancel")
    return alert.runModal() == .alertFirstButtonReturn
  }

  private var process: Process?
  private var lastError: String?
  private var cancelAsked = false   // the running install was told to stop from here
  private var timer: Timer?
  private var refreshing = false
  private var again = false     // a status was asked for while one was under way: ask once more after it
  private var ticks = 0

  init(appName: String, script: URL) {
    self.appName = appName
    self.script = script
    isPreview = false
    quake4 = QuakeFourModel(appName: appName, script: script)
    quakeLive = QuakeLivePlatformModel(appName: appName, script: script)
    quake = FirstStartModel(game: .quake, pack: script)
    quake2 = FirstStartModel(game: .quake2, pack: script)
    quake4.feeder = { [weak self] in self?.refresh() }
    quakeLive.feeder = { [weak self] in self?.refresh() }
    quake.changed = { [weak self] in self?.refresh() }
    quake2.changed = { [weak self] in self?.refresh() }
    wire()
    tellShared()
  }

  // Whose the shared parts are too, for a Steam game's install steps ("Already here, shared with
  // ..."): the other Steam game if it is in the bottle, and with Quake or Quake II there as well
  // "the other games". With no other Steam game the parts are just "Already here".
  private func tellShared() {
    let nativeThere = [Game.quake, .quake2].contains { (lines[$0]?["game"] ?? "none") != "none" }
    for (own, other) in [(quake4 as PlatformGame, Game.quakelive), (quakeLive, .quake4)] {
      let otherThere = (lines[other]?["game"] ?? "none") != "none"
      own.sharedWith = !otherThere ? nil : nativeThere ? "the other games" : other.title
    }
  }

  // The four games' models inside this one: what they show of shared things is the pack's to
  // say, a change in one of them is a change of the window, and the question about a QL on Mac
  // 0.1.0 install is asked here, once, not by each game.
  private func wire() {
    old.thereNow = { [weak self] in self.map { OldInstallGate.there(in: $0.shared) } ?? false }
    old.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &watching)
    for (game, own) in [(Game.quake4, quake4 as PlatformGame), (.quakelive, quakeLive)] {
      own.asksAboutOldInstall = false
      // the game's own Download on Steam and Try Again go through the pack's gate as its box does:
      // one job at a time, and the question first
      own.mayInstall = { [weak self] in
        guard let self else { return true }
        return self.canInstall && self.steamMayBeMade { [weak self] in self?.install([game]) }
      }
      own.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &watching)
    }
    for (game, panel) in [(Game.quake, quake), (.quake2, quake2)] {
      // (after the question its Download on Steam goes on, back on the game's stage)
      panel.mayUseSteam = { [weak self, weak panel] in
        self?.steamMayBeMade {
          self?.selected = game
          panel?.getFromSteam()
        } ?? true
      }
      panel.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &watching)
    }
  }

  // A fixed state, for the renders: `status` is what `qom.zsh status` prints for all games
  // and `sources` what `qom.zsh source <game>` prints for the two native games
  init(appName: String, previewStatus status: [String: String], sources: [Game: [String: String]] = [:], selected: Game? = nil,
       installing: [Game] = [], installStep: Int = 0, installProgress: ByteProgress? = nil, failure: String? = nil,
       settingsOpen: Bool = false) {
    self.appName = appName
    script = URL(fileURLWithPath: "/dev/null")
    isPreview = true
    let parts = PackModel.split(status)
    quake4 = QuakeFourModel(appName: appName, previewStatus: parts.shared.merging(parts.games[.quake4] ?? [:]) { $1 })
    quakeLive = QuakeLivePlatformModel(appName: appName, previewStatus: parts.shared.merging(parts.games[.quakelive] ?? [:]) { $1 })
    quake = FirstStartModel(game: .quake, status: sources[.quake] ?? [:], inPack: true,
                            running: parts.games[.quake]?["game_running"] == "yes")
    quake2 = FirstStartModel(game: .quake2, status: sources[.quake2] ?? [:], inPack: true,
                             running: parts.games[.quake2]?["game_running"] == "yes")
    shared = parts.shared
    lines = parts.games
    loaded = true
    self.selected = selected
    if failure != nil { failedGames = installing; self.installing = [] } else { self.installing = installing }
    wire()
    tellShared()
    self.installStep = installStep
    self.installProgress = installProgress
    self.failure = failure
    self.settingsOpen = settingsOpen
  }

  // MARK: What the window asks

  func state(of game: Game) -> BoxState {
    let own = lines[game] ?? [:]
    if own["game_running"] == "yes" { return .running }
    switch own["game"] ?? "none" {
    case "ok", "full": return .installed
    case "free": return .free
    case "downloading":
      guard let done = Int64(own["game_bytes"] ?? ""), let total = Int64(own["game_total"] ?? ""), total > 0 else { return .downloading(nil) }
      return .downloading(ByteProgress(done: min(done, total), total: total))
    default:
      // a native game's free data on its way (its script says how far while it fetches)
      if !game.inSteam, let fetch = fetch(of: game) { return .downloading(fetch) }
      // a Steam game that its own stage installs: the steps first, then Steam's page
      if let own = steam(game) {
        if own.operation == .install { return .installing }
        if own.phase == .waitingForGame { return .waitingForSteam }
      }
      if installing.contains(game) { return game.inSteam ? .waitingForSteam : .installing }
      // its page in Steam was opened here and Steam is still up: the person has it in hand
      return pagesOpened.contains(game) && sessionRunning ? .waitingForSteam : .notInstalled
    }
  }

  private func fetch(of game: Game) -> ByteProgress? {
    let own = lines[game] ?? [:]
    guard let done = Int64(own["free_bytes"] ?? ""), let total = Int64(own["free_total"] ?? ""), total > 0 else { return nil }
    return ByteProgress(done: min(done, total), total: total)
  }

  func native(_ game: Game) -> FirstStartModel? { game == .quake ? quake : game == .quake2 ? quake2 : nil }
  func steam(_ game: Game) -> PlatformGame? { game == .quake4 ? quake4 : game == .quakelive ? quakeLive : nil }

  func installed(_ game: Game) -> Bool {
    switch state(of: game) {
    case .installed, .free, .running: return true
    default: return false
    }
  }

  // A native game's panel is fetching, copying or getting the game from Steam. The backend does
  // one such thing at a time (its lock refuses a second), so while this or an install runs the
  // window offers no other.
  var panelAtWork: Bool { [quake, quake2].contains { $0.fetching || $0.playing != nil || $0.gettingFromSteam } }
  var canInstall: Bool {
    installing.isEmpty && !panelAtWork && busyWith.isEmpty && quake4.operation == nil && quakeLive.operation == nil
  }

  // MARK: A QL on Mac 0.1.0 install (kit/Sources/OldInstall.swift)

  // The question takes the stage while no game is on it
  var showsOldInstall: Bool { loaded && selected == nil && installing.isEmpty && failure == nil && old.isOpen }
  // Quake Live is there, in the other app: its box says so until the person starts with a new Steam
  var quakeLiveInOldApp: Bool { old.wouldAsk && state(of: .quakelive) == .notInstalled }

  // Something is about to make a Steam in the shared folder. With QL on Mac 0.1.0's own Steam on
  // this Mac the question comes first (again, if it was put off): false, the question has the
  // stage, and `then` goes on if the answer is a new Steam.
  private func steamMayBeMade(then: @escaping () -> Void) -> Bool {
    if old.mayMakeSteam(then: then) { return true }
    selected = nil
    return false
  }

  // the games an install could still bring: nothing of theirs is there or on its way
  var missing: [Game] { Game.allCases.filter { state(of: $0) == .notInstalled } }
  var nothingInstalled: Bool { Game.allCases.allSatisfy { state(of: $0) == .notInstalled } }

  // The install's panel takes the stage while no game is picked, and for a picked game that
  // is not there while an install runs or has just failed. A game that is installed keeps its
  // stage through an install of the others: it can be played meanwhile.
  var showsInstall: Bool {
    guard let selected else { return true }
    return (!installing.isEmpty || failure != nil) && !installed(selected)
  }

  // A box was pressed
  func select(_ game: Game) {
    if failure != nil, installed(game) { dismissFailure() }
    selected = game
    settingsOpen = false
    native(game)?.refresh()
  }

  // the games the panel is about: the running or failed install's, else all that are missing
  var installGames: [Game] { !installing.isEmpty ? installing : failure != nil ? failedGames : missing }

  var installHeading: String {
    let games = installGames
    let all = games.count == Game.allCases.count
    if !installing.isEmpty {
      return all ? "Installing all four" : games.count == 1 ? "Installing \(games[0].title)" : "Installing the rest"
    }
    return all ? "All four, in one go" : games.count == 1 ? "\(games[0].title), on its own" : "The rest, in one go"
  }

  var installButton: String {
    let games = installGames
    return games.count == Game.allCases.count ? "Install All Four" : games.count == 1 ? "Install \(games[0].title)" : "Install the Rest"
  }

  // The design's five rows, each marked by what is really done, in the order the backend goes
  // through them (the graphics second, before the bottle and Steam; the design lists them
  // fourth). `at` says which of the backend's steps belongs to which row, and that is all of
  // the mapping: an install that also fetches Steam's copies of the native games would add its
  // steps there.
  //   backend: 1 Wine, 2 the graphics, 3 the bottle, 4 Steam, then a step per Steam game (its
  //   page in Steam), then a step per native game (its free data)
  var installRows: [InstallRow] {
    let games = installGames
    let steam = games.filter(\.inSteam), native = games.filter { !$0.inSteam }
    let hasSteam = !steam.isEmpty
    func at(_ row: Int) -> ClosedRange<Int>? {   // the backend's steps of a row, in this install
      let firstNative = (hasSteam ? 4 + steam.count : 0) + 1
      switch row {
      case 1: return hasSteam ? 1...1 : nil
      case 2: return hasSteam ? 3...4 : nil
      case 3: return hasSteam ? 5...(4 + steam.count) : nil
      case 4: return hasSteam ? 2...2 : nil
      default: return native.isEmpty ? nil : firstNative...(firstNative + native.count - 1)
      }
    }
    func there(_ row: Int) -> Bool {   // done before anything ran
      switch row {
      case 1: return shared["engine"] == "ok"
      case 2: return shared["bottle"] == "ok" && shared["steam"] == "ok"
      case 3: return hasSteam && steam.allSatisfy { (lines[$0]?["game"] ?? "none") != "none" }
      case 4: return shared["components"] == "ok"
      default: return !native.isEmpty && native.allSatisfy { (lines[$0]?["game"] ?? "none") != "none" }
      }
    }
    func state(_ row: Int) -> StepState {
      guard let steps = at(row) else { return there(row) ? .done : .pending }
      if !installing.isEmpty && installStep > 0 {
        return installStep > steps.upperBound ? .done : steps.contains(installStep) ? .current : there(row) ? .done : .pending
      }
      if failure != nil, installStep > 0 {
        return installStep > steps.upperBound ? .done : steps.contains(installStep) ? .failed : there(row) ? .done : .pending
      }
      return there(row) ? .done : .pending
    }
    let steamNames = PackModel.list(steam.map(\.title)), nativeNames = PackModel.list(native.map(\.title))
    // (in the order the backend goes through them: the graphics before the bottle and Steam)
    let rows: [(Int, String, String)] = [
      (1, "Wine, to run Windows programs", "126 MB download"),
      (4, "Graphics on Metal, tuned to each game", ""),
      (2, "A Windows environment and Steam, shared by all four", ""),
      (3, hasSteam ? "\(steamNames), in Steam" : "The games, in Steam",
       hasSteam ? (steam.count == 1 ? "You sign in and install it there" : "You sign in and install the ones you own") : ""),
      (5, native.isEmpty ? "Quake and Quake II as native apps" : "\(nativeNames) as \(native.count == 1 ? "a native app" : "native apps")",
       native.isEmpty ? "" : "Free to play at once, no Wine. A copy you own in Steam: choose it in the game's panel."),
    ]
    return rows.compactMap { id, title, detail in
      // a row that is no part of this install and is not there either says nothing: left out
      guard at(id) != nil || there(id) else { return nil }
      let now = state(id)
      // how far the running step is: the backend's own download, or a native game's free data
      let progress = now != .current ? nil : id == 5 ? native.compactMap { fetch(of: $0) }.first : installProgress
      return InstallRow(id: id, title: title, detail: failure != nil && now == .failed ? "" : detail, state: now, progress: progress)
    }
  }

  // "Quake", "Quake and Quake II", "Quake, Quake II and Quake 4"
  static func list(_ names: [String]) -> String {
    guard names.count > 1 else { return names.first ?? "" }
    return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
  }

  var sessionRunning: Bool { shared["session"] == "running" }
  var steamSignedIn: Bool { shared["steam_login"] == "yes" }
  var steamInBackground: Bool { shared["steambg"] != "off" }
  var quitSteamWithGame: Bool { shared["quitsteam"] != "off" }
  var anyGameRunning: Bool { Game.allCases.contains { state(of: $0) == .running } }
  var logsFolder: URL? { shared["logs"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) } }

  // MARK: Status

  // "quake4_game=ok" is Quake 4's "game=ok"; a line with no game's name in front is shared
  static func split(_ status: [String: String]) -> (shared: [String: String], games: [Game: [String: String]]) {
    var shared: [String: String] = [:]
    var games: [Game: [String: String]] = [:]
    let byLength = Game.allCases.sorted { $0.rawValue.count > $1.rawValue.count }
    for (key, value) in status {
      if let game = byLength.first(where: { key.hasPrefix($0.rawValue + "_") }) {
        games[game, default: [:]][String(key.dropFirst(game.rawValue.count + 1))] = value
      } else {
        shared[key] = value
      }
    }
    return (shared, games)
  }

  func start() {
    guard !isPreview else { return }
    refresh()
    quake.refresh()
    quake2.refresh()
    // every two seconds; every second while a game is being started; every ten while one draws
    // (a status is a handful of short processes, and that beside a game is what cost it frames)
    timer?.invalidate()
    timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      Task { @MainActor in
        guard let self else { return }
        self.ticks += 1
        let startingOne = self.quake4.starting || self.quake4.launching || self.quakeLive.starting || self.quakeLive.launching
        let installingOne = !self.installing.isEmpty || self.quake4.operation != nil || self.quakeLive.operation != nil
        let every = startingOne || installingOne ? 1 : self.anyGameRunning ? 10 : 2
        if self.ticks % every == 0 { self.refresh() }
        // a native game's panel: while it is on screen at that pace, while it fetches every second
        for game in [Game.quake, .quake2] {
          guard let panel = self.native(game) else { continue }
          let atWork = panel.fetching || panel.playing != nil || panel.gettingFromSteam
          if atWork || (self.selected == game && self.ticks % every == 0) { panel.refresh() }
        }
      }
    }
  }

  func refresh() {
    guard !isPreview else { return }
    // (a status that is under way may be from before what was just changed: one more after it,
    // or a switch would show the old value until the next tick, ten seconds beside a game)
    guard !refreshing else { again = true; return }
    refreshing = true
    let script = script
    let environment = PlatformGame.environment()
    Task {
      let values = Backend.values(await Backend.capture(script: script, arguments: ["status"], environment: environment))
      refreshing = false
      apply(values)
      if again {
        again = false
        refresh()
      }
    }
  }

  func apply(_ values: [String: String]) {
    guard !values.isEmpty else { return }
    let parts = PackModel.split(values)
    shared = parts.shared
    lines = parts.games
    tellShared()
    quake4.apply(parts.shared.merging(parts.games[.quake4] ?? [:]) { $1 })
    quakeLive.apply(parts.shared.merging(parts.games[.quakelive] ?? [:]) { $1 })
    quake.running = parts.games[.quake]?["game_running"] == "yes"
    quake2.running = parts.games[.quake2]?["game_running"] == "yes"
    pagesOpened = pagesOpened.filter { (parts.games[$0]?["game"] ?? "none") == "none" }
    let first = !loaded
    loaded = true
    // at its opening the window stands on the first game that is there
    if first, selected == nil { selected = Game.allCases.first { installed($0) } }
  }

  // MARK: Install (long: the window follows its lines)

  // Install in a game's box. A Steam game: its install starts, on its own stage. Quake or
  // Quake II: the game comes on the stage, where the person says which files to play with.
  func boxInstall(_ game: Game) {
    if game.inSteam { install([game]) } else { select(game) }
  }

  func install(_ games: [Game]) {
    guard canInstall, !games.isEmpty, !isPreview else { return }
    guard !games.contains(where: \.inSteam) || steamMayBeMade(then: { [weak self] in self?.install(games) }) else { return }
    // one Steam game alone: its own model installs it, and its stage shows the steps
    if games.count == 1, let own = steam(games[0]) {
      failure = nil
      failedGames = []
      selected = games[0]
      own.run(.install)
      return
    }
    installing = games
    // the panel with its steps takes the stage: one game's install stands on that game's box
    selected = games.count == 1 ? games[0] : nil
    failedGames = []
    installStep = 0
    installProgress = nil
    failure = nil
    problem = nil
    lastError = nil
    cancelAsked = false

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/zsh")
    process.arguments = [script.path, "install"] + games.map(\.rawValue)
    process.environment = PlatformGame.environment()
    process.standardInput = FileHandle.nullDevice
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    let reader = LineReader { [weak self] line in
      Task { @MainActor in
        guard let self else { return }
        if line.hasPrefix("@step ") {
          let parts = line.split(separator: " ")
          if parts.count >= 2, let n = Int(parts[1]) { self.installStep = n; self.installProgress = nil }
        } else if line.hasPrefix("@progress ") {
          let parts = line.split(separator: " ")
          if parts.count == 3, let done = Int64(parts[1]), let total = Int64(parts[2]), total > 0 {
            self.installProgress = ByteProgress(done: min(done, total), total: total)
          }
        } else if line.hasPrefix("@error ") {
          self.lastError = String(line.dropFirst(7))
        }
      }
    }
    pipe.fileHandleForReading.readabilityHandler = { handle in
      let data = handle.availableData
      if data.isEmpty {
        handle.readabilityHandler = nil
        reader.finish()
      } else {
        reader.feed(data)
      }
    }
    process.terminationHandler = { [weak self] finished in
      let code = finished.terminationStatus
      let cancelled = finished.terminationReason == .uncaughtSignal
      // a moment for the last lines to arrive from the pipe
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
        MainActor.assumeIsolated {
          guard let self else { return }
          // (stopped from here, by a signal, or by the backend's own word. The window's own
          // record comes first: a stop that lands while a native game's script runs has the
          // backend's "Cancelled" line in the log, not on the pipe.)
          let stopped = self.cancelAsked || cancelled || self.lastError == "Cancelled"
          self.process = nil
          self.installProgress = nil
          if code != 0 && !stopped {
            self.failure = self.lastError ?? "It stopped without saying why. The logs have the details."
            self.failedGames = self.installing
          } else {
            self.installStep = 0
            if code == 0 {
              self.pagesOpened.formUnion(games.filter(\.inSteam))
              self.quake.refresh()
              self.quake2.refresh()
              // what was installed is what the window now stands on: the first that can be played
              if self.selected == nil { self.selected = games.first { !$0.inSteam } ?? games.first }
              self.installStep = 0
            }
          }
          self.installing = []
          self.refresh()
        }
      }
    }
    do {
      try process.run()
      self.process = process
    } catch {
      installing = []
      failedGames = games
      failure = "The installer could not be started: \(error.localizedDescription)"
    }
  }

  // Cancel: the backend gets SIGTERM, ends what it started and keeps the steps that were done
  func cancelInstall() {
    guard let process else { return }
    cancelAsked = true
    Backend.stop(process)
  }

  func dismissFailure() {
    failure = nil
    failedGames = []
    installStep = 0
  }

  // MARK: Short commands

  private func command(_ arguments: [String], then: @escaping (_ output: String, _ error: String?) -> Void = { _, _ in }) {
    guard !isPreview else { return }
    let script = script
    let environment = PlatformGame.environment()
    Task {
      let result = await Backend.run(script: script, arguments: arguments, environment: environment)
      refresh()
      let failed = result.code != 0 || !result.output.contains("@done")
      then(result.output, failed ? (Backend.error(in: result.output) ?? "That did not work. The logs have the details.") : nil)
    }
  }

  // a shared setting: retina, steambg, quitsteam
  func set(_ key: String, _ value: String) {
    shared[key] = value
    problem = nil
    command(["set", key, value]) { [weak self] _, error in self?.problem = error }
  }

  func showSteam() {
    guard !launching else { return }
    launching = true
    problem = nil
    command(["steam"]) { [weak self] _, error in
      self?.launching = false
      self?.problem = error
    }
  }

  // Quit Steam: the backend asks before it ends a game or a download; a yes says "force"
  func stopSteam(force: Bool = false, then: @escaping () -> Void = {}) {
    guard !stopping else { then(); return }
    stopping = true
    command(force ? ["stop", "force"] : ["stop"]) { [weak self] output, _ in
      guard let self else { return }
      self.stopping = false
      let question = output.split(separator: "\n").first { $0.hasPrefix("@confirm ") }.map { String($0.dropFirst(9)) }
      if let question, !force, self.ask("Quit Steam?", question, "Quit Steam") {
        self.stopSteam(force: true, then: then)
      } else {
        then()
      }
    }
  }

  func showLogs() {
    guard let logsFolder else { return }
    try? FileManager.default.createDirectory(at: logsFolder, withIntermediateDirectories: true)
    NSWorkspace.shared.open(logsFolder)
  }

  // Repair: the shared parts, or with a game also Steam's check of its files
  func repair(_ game: Game? = nil) {
    if let game { busyWith[game] = "Repairing…" }
    problem = nil
    command(["repair"] + (game.map { [$0.rawValue] } ?? [])) { [weak self] _, error in
      if let game { self?.busyWith[game] = nil }
      self?.problem = error
    }
  }

  func uninstall(_ game: Game) {
    guard ask("Uninstall \(game.title)?", "\(game.title) is removed. Its configs are kept in \(appName)'s backups. Steam and the other games stay.", "Uninstall") else { return }
    busyWith[game] = "Uninstalling…"
    problem = nil
    command(["uninstall", game.rawValue]) { [weak self] _, error in
      guard let self else { return }
      self.busyWith[game] = nil
      self.problem = error
      if error == nil, self.selected == game { self.selected = Game.allCases.first { $0 != game && self.installed($0) } }
    }
  }

  func uninstallEverything() {
    guard ask("Uninstall all four games?", "Wine, Steam with its login and every game are removed. The games' configs and the logs are kept.", "Uninstall Everything") else { return }
    problem = nil
    command(["uninstall", "everything"]) { [weak self] _, error in
      self?.problem = error
      if error == nil { self?.selected = nil }
    }
  }

  // the pack's window, for Steam's life (the backend keeps Steam while an app's window is open)
  func windowOpened() { command(["app-open", "pack", String(ProcessInfo.processInfo.processIdentifier)]) }
  func windowClosed(then: @escaping () -> Void = {}) { command(["app-close", "pack"]) { _, _ in then() } }

  // The app is asked to quit. What becomes of Steam is the backend's rule, not a question of
  // this window: told that the window is gone, it quits Steam unless a game still runs or Steam
  // downloads. Only an install that is under way is asked about, because quitting stops it.
  // `reply` gets false when the person said no.
  func quit(reply: @escaping (Bool) -> Void) {
    guard !isPreview else { reply(true); return }
    let own = [quake4 as PlatformGame, quakeLive].filter { $0.operation == .install }
    if !installing.isEmpty || !own.isEmpty {
      guard ask("Quit while installing?", "The install stops. What is done is kept, and Install goes on from there the next time.", "Quit") else {
        reply(false)
        return
      }
      cancelInstall()
      own.forEach { $0.cancel() }
    }
    // (a native game's panel that is getting the game from Steam ends its own command too)
    for panel in [quake, quake2] where panel.gettingFromSteam { panel.cancel() }
    // the install's command has to be gone before the next one: the backend does one at a time
    Task {
      var waited = 0
      while (!installing.isEmpty || quake4.operation != nil || quakeLive.operation != nil) && waited < 100 {
        try? await Task.sleep(nanoseconds: 100_000_000)
        waited += 1
      }
      windowClosed { reply(true) }
    }
  }
}
