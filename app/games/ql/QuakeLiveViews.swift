// Quake Live on the launcher kit (app/kit): the game's art, its one setting of its own, and the
// two ways the kit's pieces for a Steam game (kit/Sources/SteamGame.swift) are put together.
// QuakeLiveWindow is the Quake Live launcher's whole window; QuakeLiveStage is the same game
// inside the pack's window. Both show a QuakeLivePlatformModel.
//
// The frames are "2 · Quake Live" and the stage of "5 · Quakes on Mac" in the design file (not published).

import AppKit
import SwiftUI

enum QuakeLiveArt {
  static let name = "Quake Live"
  static let heroFile = "ql-steam-library-hero.jpg"   // 1920 by 620
  static let logoFile = "ql-steam-logo.png"           // 640 by 161

  // The header: the picture drawn 686 wide behind a 480 by 176 box, the wordmark fitted into
  // 248 by 62 at its lower left.
  static let header = HeaderArt(
    name: name,
    hero: ArtPlacement(file: heroFile, box: CGRect(x: 0, y: 0, width: 480, height: 176),
                       image: CGRect(x: -34.272, y: -22.162, width: 685.92, height: 221.408)),
    logo: ArtPlacement(file: logoFile, box: CGRect(x: 20, y: 98, width: 248, height: 62)))

  // The stage: the same picture 1,204 wide behind 944 by 338
  static let stage = StageArt(
    name: name, logo: ArtPlacement(file: logoFile, box: CGRect(x: 0, y: 0, width: 214, height: 54)),
    backdrop: ArtPlacement(file: heroFile, box: CGRect(x: 0, y: 0, width: 944, height: 338),
                           image: CGRect(x: -72.289, y: -16.9, width: 1203.6, height: 388.7)))

  static let unofficial = "Unofficial. Not made, endorsed or supported by id Software or Bethesda. Quake Live is a trademark of id Software LLC."
}

// What Quake Live adds to a Steam game: its frame cap.
@MainActor
protocol QuakeLiveGame: SteamGame {
  var fps: Int { get }
}

// Quake Live on the shared backend (scripts/qom.zsh): in QL on Mac itself, and in the pack.
//
// QL on Mac is also the app whose update moves a 0.1.0 install: Steam with its login and Quake
// Live go from the app's own folder to the one all Quake games share (the backend's `move-ql`,
// docs/platform.md). `movesOldInstall` is on in that app only. While a move is owed nothing
// else is offered and nothing else may make a bottle: an install or a repair before the move
// would put a new, empty Steam where the old one belongs, and the old one could never follow.
@MainActor
final class QuakeLivePlatformModel: PlatformGame, QuakeLiveGame {
  var movesOldInstall = false
  // The move starts by itself at the app's start, once no Wine runs. (False: behind one button.)
  var moveStartsByItself = true

  init(appName: String, script: URL) {
    super.init(game: "quakelive", gameName: "Quake Live", appName: appName, script: script)
  }

  init(appName: String, previewStatus: [String: String], loaded: Bool = true, operation: GameOperation? = nil, stepIndex: Int = 0,
       progress: ByteProgress? = nil, failure: String? = nil, playError: String? = nil, launchProblem: LaunchProblem? = nil,
       launching: Bool = false, stopping: Bool = false) {
    super.init(game: "quakelive", gameName: "Quake Live", appName: appName, previewStatus: previewStatus, loaded: loaded,
               operation: operation, stepIndex: stepIndex, progress: progress, failure: failure, playError: playError,
               launchProblem: launchProblem, launching: launching, stopping: stopping)
  }

  var fps: Int { Int(status["fps"] ?? "") ?? 250 }

  // MARK: 0.1.0's folder, once nothing of it is used

  // After a finished move it still holds 0.1.0's engine; with a shared Steam already there and
  // 0.1.0's never moved it holds all of it. Nothing of it is removed by the app: the window says
  // that it is no longer used and shows it in Finder. The backend says when, and where it is.
  var oldFolder: URL? {
    guard movesOldInstall, !showsMove, let path = status["old_ql_folder"], path.hasPrefix("/") else { return nil }
    return URL(fileURLWithPath: path)
  }
  @Published var oldFolderBytes: Int64?   // measured once, in the background
  private var oldFolderMeasured = false
  var reveal: (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }   // (a test puts its own here)

  var oldFolderLine: String {
    guard let bytes = oldFolderBytes, bytes > 0 else { return "The old QL on Mac folder is no longer used." }
    // (as Finder counts: a thousand megabytes to the gigabyte)
    let size = bytes >= 1_000_000_000 ? String(format: "%.1f GB", Double(bytes) / 1_000_000_000) : "\(max(bytes / 1_000_000, 1)) MB"
    return "The old QL on Mac folder (\(size)) is no longer used."
  }

  func showOldFolder() {
    if let oldFolder { reveal(oldFolder) }
  }

  private func measureOldFolder() {
    guard !oldFolderMeasured, !isPreview, let folder = oldFolder else { return }
    oldFolderMeasured = true
    Task.detached(priority: .utility) {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: "/usr/bin/du")
      process.arguments = ["-sk", folder.path]
      let pipe = Pipe()
      process.standardOutput = pipe
      process.standardError = FileHandle.nullDevice
      guard (try? process.run()) != nil else { return }
      let data = pipe.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      let kilobytes = Int64(String(decoding: data, as: UTF8.self).split(whereSeparator: { $0 == "\t" || $0 == " " }).first ?? "") ?? 0
      await MainActor.run { self.oldFolderBytes = kilobytes * 1024 }
    }
  }

  // MARK: The move of a 0.1.0 install

  // The backend's word: `old_ql=yes` is an install whose bottle has not been moved, `moving`
  // one whose bottle is over and whose engine and update are not done. Either is owed, unless
  // a shared bottle of another making is in the way (then nothing can be moved, and the
  // backend would refuse).
  var moveOwed: Bool {
    guard movesOldInstall else { return false }
    switch status["old_ql"] {
    case "moving": return true
    case "yes": return status["bottle"] != "ok"
    default: return false
    }
  }
  // The window shows the move in the place of everything else
  var showsMove: Bool { movesOldInstall && loaded && (operation == .move || moveOwed) }
  // Some Wine still runs (0.1.0's Steam on its way out after the update): the move waits for it
  var moveWaitsForWine: Bool { moveOwed && operation == nil && status["wine_running"] == "yes" }
  // It has waited a minute: that is no Steam quitting. Any Wine of the Mac counts (another
  // program's too), and one that never ends has to be quit by the person.
  private var waitingSince: Date?
  var moveWaitLimit: TimeInterval = 60
  var moveWaitedLong: Bool { moveWaitsForWine && waitingSince.map { Date().timeIntervalSince($0) >= moveWaitLimit } ?? false }

  var moveSteps: [InstallStep] {
    [
      InstallStep(id: 1, title: "Steam and Quake Live, to the shared folder", detail: "Your Steam sign-in, the game and its configs are kept"),
      InstallStep(id: 2, title: "Wine, to run Windows programs", detail: ""),
      InstallStep(id: 3, title: "Graphics for Quake Live on Metal", detail: ""),
      InstallStep(id: 4, title: "The Windows environment, updated for this version", detail: ""),
    ]
  }

  func move() {
    guard moveOwed, operation == nil, status["wine_running"] != "yes" else { return }
    super.run(.move)
  }

  // Nothing but the move while one is owed
  override func run(_ operation: GameOperation) {
    if operation == .move { move(); return }
    if moveOwed, operation == .install || operation == .repair { return }
    super.run(operation)
  }

  override func apply(_ new: [String: String]) {
    super.apply(new)
    if moveWaitsForWine { if waitingSince == nil { waitingSince = Date() } } else { waitingSince = nil }
    measureOldFolder()
    // at the app's start, and again when the Wine that was in the way has gone. Not after a
    // failure: that waits for Try Again.
    if moveStartsByItself, moveOwed, failure == nil, !isPreview { move() }
  }
}

// MARK: - The launcher's window

// Three things can be on it: the install's steps, the wait for Steam's download of the game,
// and Play with the settings. The rare actions are in "More".
struct QuakeLiveWindow<Game: QuakeLiveGame>: View {
  @ObservedObject var model: Game
  let updates: AppUpdates

  var body: some View {
    LauncherWindow(art: QuakeLiveArt.header) {
      switch model.phase {
      case .loading:
        Color.clear.frame(height: 220)
      case .setup, .working:
        if let mover = model as? QuakeLivePlatformModel, mover.showsMove {
          QuakeLiveMove(model: mover)
        } else {
          GameInstall(model: model)
        }
      case .waitingForGame:
        GameWaiting(model: model)
      case .ready:
        GamePlay(model: model)
        Panel {
          QuakeLiveFrameCapRow(model: model)
          RetinaRow(model: model)
          SteamRows(model: model)
          UpdatesRow(updates: updates)
        }
      }
      LauncherFooter(text: QuakeLiveArt.unofficial) {
        if model.phase == .ready || model.phase == .waitingForGame {
          MenuButton(title: "More") { steamGameMenu(model) }
        }
      }
      if let mover = model as? QuakeLivePlatformModel, mover.oldFolder != nil {
        QuakeLiveOldFolder(model: mover)
      }
    }
    .theme(.ql)
  }
}

// MARK: - The move of a 0.1.0 install

// QL on Mac after its update from 0.1.0: Steam and Quake Live go to the folder the Quake games
// share, once. The steps, and under them what is under way, what it waits for, or what failed.
// (The design has no frame for this: it is the install's steps panel with the move's words.)
struct QuakeLiveMove: View {
  @ObservedObject var model: QuakeLivePlatformModel
  @Environment(\.theme) private var theme

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      VStack(alignment: .leading, spacing: 6) {
        Text("One step after the update")
          .kitText(15, .semibold)
          .foregroundStyle(theme.fg)
        Text("This version keeps Steam and Quake Live where all the Quake games share them. They are moved once, and nothing is downloaded again.")
          .kitText(12, line: 17)
          .foregroundStyle(theme.fg3)
          .fixedSize(horizontal: false, vertical: true)
      }
      Panel {
        ForEach(model.moveSteps) { step in
          StepRow(title: step.title, detail: step.detail, state: state(of: step),
                  progress: step.id == model.stepIndex && running ? model.progress.map { (done: $0.done, total: $0.total) } : nil,
                  failure: step.id == failedStep ? model.failure : nil)
        }
      }
      action
    }
  }

  private var running: Bool { model.operation == .move }
  // a failure shows at the step that was running; before any step, at the first
  private var failedStep: Int { model.failure == nil ? 0 : max(model.stepIndex, 1) }

  private func state(of step: InstallStep) -> StepState {
    if model.failure != nil { return step.id < failedStep ? .done : step.id == failedStep ? .failed : .pending }
    guard running else { return .pending }
    return step.id < model.stepIndex ? .done : step.id == model.stepIndex ? .current : .pending
  }

  @ViewBuilder
  private var action: some View {
    if running {
      BusyStatus(label: "Moving Steam and Quake Live…")
    } else if model.failure != nil {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 12) {
          PrimaryButton(title: "Try Again", icon: .retry) { model.move() }
          Button("Show Logs") { model.showLogs() }.secondaryButton(.tall)
        }
        VStack(spacing: 12) {
          PrimaryButton(title: "Try Again", icon: .retry) { model.move() }
          Button("Show Logs") { model.showLogs() }.secondaryButton(.large, fullWidth: true)
        }
      }
    } else if model.moveWaitsForWine {
      VStack(alignment: .leading, spacing: 12) {
        BusyStatus(label: "Waiting for Steam to Quit…")
        if model.moveWaitedLong {
          ProblemLine(message: "Something on this Mac still runs Wine: Steam, a game, or another Wine program. Quit it, and the move starts by itself.")
        } else {
          HintLine(text: "Steam or a game is still running. The move starts when it has quit.")
        }
      }
    } else if model.moveStartsByItself {
      BusyStatus(label: "Moving Steam and Quake Live…")
    } else {
      PrimaryButton(title: "Move and Continue", icon: .chevronRight) { model.move() }
        .keyboardShortcut(.defaultAction)
    }
  }
}

// 0.1.0's folder that nothing uses any more: one quiet line at the window's end, and where it is.
// Nothing here removes it.
struct QuakeLiveOldFolder: View {
  @ObservedObject var model: QuakeLivePlatformModel
  @Environment(\.theme) private var theme

  var body: some View {
    HStack(spacing: 10) {
      Text(model.oldFolderLine)
        .kitText(11, line: 15)
        .foregroundStyle(theme.fg3)
      Button("Show in Finder") { model.showOldFolder() }
        .buttonStyle(.plain)
        .kitText(11, .medium, line: 15)
        .foregroundStyle(theme.fg2)
      Spacer(minLength: 0)
    }
  }
}

// MARK: - The stage in the pack

// Play with its states on the left, the game's own two settings on the right. What is the
// app's (Steam, updates) is not here: the window around the stage has it.
//
// A game that is not installed: Download on Steam on the left, the install's steps on the right
// (the shared ones done where another game put them there); then the wait for Steam's download.
struct QuakeLiveStage<Game: QuakeLiveGame>: View {
  @ObservedObject var model: Game
  var retinaNote: String? = nil   // what else the Retina setting applies to, in a window of several games
  var menu: (() -> [KitMenuItem])? = nil   // the game's own menu, where the window around has one for it

  var body: some View {
    GameStage(art: QuakeLiveArt.stage) {
      switch model.phase {
      case .ready:
        GamePlay(model: model) {
          IconMenuButton(name: "More for Quake Live") { menu?() ?? steamGameMenu(model) }
        }
      case .setup, .working: GameInstallAction(model: model, compact: true)
      case .waitingForGame: GameWaitingAction(model: model)
      case .loading: EmptyView()
      }
    } settings: {
      switch model.phase {
      case .ready:
        Panel(fill: Theme.ql.bg) {
          QuakeLiveFrameCapRow(model: model)
          RetinaRow(model: model, note: retinaNote)
        }
      case .setup, .working: GameInstallSteps(model: model, fill: Theme.ql.bg)
      case .waitingForGame: GameStageWaiting(model: model, fill: Theme.ql.bg)
      case .loading: EmptyView()
      }
    }
    .theme(.ql)
  }
}

// MARK: - Quake Live's own setting

struct QuakeLiveFrameCapRow<Game: QuakeLiveGame>: View {
  @ObservedObject var model: Game

  var body: some View {
    SettingRow(label: "Frame cap", hint: "Steam Cloud carries this to your other computers.") {
      Segmented(name: "Frame cap", options: [.init(label: "125", value: 125), .init(label: "250", value: 250)],
                selection: Binding(get: { model.fps }, set: { model.set("fps", String($0)) }), segmentWidth: 48)
    }
  }
}
