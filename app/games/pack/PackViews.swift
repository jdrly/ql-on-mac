// The pack's window on the launcher kit: the four games as boxes, and under them the stage of
// the one that is selected, or the install's steps. What is shared by the games (Steam, updates)
// is behind Settings in the header; the rare actions are in More.
//
// The frames are "5 · Quakes on Mac" in the design file (not published).

import SwiftUI

enum PackArt {
  static let name = "Quakes on Mac"
  static let markFile = "pack-mark.png"   // the crescent in the four games' colours, 34 by 34 at 8x
  static let subtitle = "Quake, Quake II, Quake 4 and Quake Live on Apple Silicon"
  static let unofficial = "Unofficial. Not made, endorsed or supported by id Software or Bethesda. Quake, Quake II, Quake 4 and Quake Live are trademarks of id Software LLC."
  static let retinaNote = "For Quake Live and Quake 4."
  static let width: CGFloat = 1000
  static let side: CGFloat = 28
  static let boxWidth: CGFloat = 224   // four of them and three gaps of 16 in the body's 944

  // A game's picture in its box: Steam's library art, drawn larger than the box (224 by 104)
  static func box(_ game: PackModel.Game) -> ArtPlacement {
    let box = CGRect(x: 0, y: 0, width: boxWidth, height: 104)
    switch game {
    case .quake:
      return ArtPlacement(file: "q1-steam-library-hero.jpg", box: box, image: CGRect(x: -231.528, y: -67.184, width: 670.88, height: 216.632))
    case .quake2:
      return ArtPlacement(file: "q2-steam-library-hero.jpg", box: box, image: CGRect(x: -115.7, y: -20.592, width: 455.392, height: 147.056))
    case .quake4:
      return ArtPlacement(file: "q4-steam-library-hero.jpg", box: box, image: CGRect(x: -71.834, y: -7.124, width: 367.584, height: 118.768))
    case .quakelive:
      return ArtPlacement(file: "ql-steam-library-hero.jpg", box: box, image: CGRect(x: -88.376, y: -7.353, width: 455.392, height: 147.056))
    }
  }

  static var files: [String] {
    [markFile] + PackModel.Game.allCases.map { box($0).file }
      + ["q1-steam-logo.png", "q2-steam-logo.png", QuakeFourArt.logoFile, QuakeLiveArt.logoFile]
  }
}

// MARK: - The window

struct PackWindow: View {
  @ObservedObject var model: PackModel
  let updates: AppUpdates
  @Environment(\.theme) private var theme

  var body: some View {
    let pack = Theme.pack
    VStack(spacing: 0) {
      PackHeader(model: model)
      // the four games' colours, left to right as the boxes stand
      LinearGradient(stops: [
        .init(color: Theme.q1.accent, location: 0),
        .init(color: Theme.q2.accent, location: 0.34),
        .init(color: Theme.q4.accent, location: 0.67),
        .init(color: Theme.ql.accent, location: 1),
      ], startPoint: .leading, endPoint: .trailing)
        .frame(height: 2)
      VStack(alignment: .leading, spacing: 20) {
        HStack(spacing: 16) {
          ForEach(PackModel.Game.allCases) { game in
            PackBox(model: model, game: game)
          }
        }
        if let problem = model.problem {
          ProblemLine(message: problem) {
            Button("Show Logs") { model.showLogs() }.secondaryButton()
          }
        }
        if model.loaded {
          PackStage(model: model)
        } else {
          Color.clear.frame(height: 338)
        }
      }
      .padding(EdgeInsets(top: 22, leading: PackArt.side, bottom: 18, trailing: PackArt.side))
      Text(PackArt.unofficial)
        .kitText(11)
        .foregroundStyle(pack.fg3)
        .lineLimit(1)
        .padding(.vertical, 10)
        .padding(.horizontal, PackArt.side)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) { Rectangle().fill(pack.border).frame(height: 1) }
    }
    .frame(width: PackArt.width)
    .background(pack.bg)
    .foregroundStyle(pack.fg)
    .overlay {
      if model.settingsOpen {
        ZStack(alignment: .topLeading) {
          // a press anywhere else closes it
          Color.black.opacity(0.001)
            .contentShape(Rectangle())
            .onTapGesture { model.settingsOpen = false }
            .accessibilityHidden(true)
          PackSettings(model: model, updates: updates)
            .frame(width: 412)
            .offset(x: 564, y: 64)
        }
      }
    }
    .theme(.pack)
  }
}

// MARK: - The header

// The pack's mark and name, and on the right what concerns all four games
struct PackHeader: View {
  @ObservedObject var model: PackModel
  @Environment(\.kitChrome) private var chrome

  var body: some View {
    let theme = Theme.pack
    HStack(spacing: 14) {
      HStack(spacing: 16) {
        // the window's three buttons: the design's dots in a picture, room for macOS's own in a window
        TrafficLights().opacity(chrome == .picture ? 1 : 0)
        HStack(spacing: 12) {
          if let mark = Kit.art(PackArt.markFile) {
            Image(nsImage: mark).resizable().interpolation(.high).frame(width: 34, height: 34).accessibilityHidden(true)
          }
          VStack(alignment: .leading, spacing: 2) {
            Text(PackArt.name.uppercased()).kitDisplay().foregroundStyle(theme.fg).accessibilityAddTraits(.isHeader)
            Text(PackArt.subtitle).kitText(12).foregroundStyle(theme.fg3)
          }
        }
        .padding(.leading, 8)
      }
      Spacer(minLength: 0)
      HStack(spacing: 10) {
        // one install at a time; with nothing installed the stage itself offers all four
        if !model.missing.isEmpty && model.installing.isEmpty && !model.showsInstall {
          Button(model.missing.count == PackModel.Game.allCases.count ? "Install All Four" : "Install the Rest") {
            model.install(model.missing)
          }
          .secondaryButton()
          .disabled(!model.canInstall)
        }
        Button("Settings") { model.settingsOpen.toggle() }
          .secondaryButton()
        MenuButton(title: "More") { packMenu(model) }
      }
    }
    .padding(.leading, 20)
    .padding(.trailing, 24)
    .frame(height: 76)
    .background(theme.bgRaised)
    .theme(.pack)
  }
}

// What is shared by the games, in a panel that drops from Settings
struct PackSettings: View {
  @ObservedObject var model: PackModel
  let updates: AppUpdates

  var body: some View {
    let theme = Theme.pack
    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
    VStack(spacing: 0) {
      // (Steam in the background counts only once Steam remembers a login: before that its
      // window has to show for the person to sign in)
      if model.steamSignedIn {
        ToggleRow(label: "Steam in the background",
                  isOn: Binding(get: { model.steamInBackground }, set: { model.set("steambg", $0 ? "on" : "off") }))
        Rectangle().fill(theme.border).frame(height: 1)
      }
      ToggleRow(label: "Quit Steam with the game",
                isOn: Binding(get: { model.quitSteamWithGame }, set: { model.set("quitsteam", $0 ? "on" : "off") }))
      Rectangle().fill(theme.border).frame(height: 1)
      UpdatesRow(updates: updates)
    }
    .background(shape.fill(theme.menu))
    .clipShape(shape)
    .overlay(shape.strokeBorder(Color(rgba: 0xFFFFFF2E), lineWidth: 1))
    .shadow(color: Color(rgba: 0x000000A6), radius: 9, x: 0, y: 12)
    .theme(.pack)
  }
}

// The rare actions that are no single game's
@MainActor
func packMenu(_ model: PackModel) -> [KitMenuItem] {
  var items = [KitMenuItem(title: model.sessionRunning ? "Show Steam" : "Open Steam", enabled: model.shared["steam"] == "ok" && !model.launching) { model.showSteam() }]
  items.append(KitMenuItem(title: "Quit Steam", enabled: model.sessionRunning && !model.stopping) { model.stopSteam() })
  items.append(KitMenuItem(title: "Show Logs") { model.showLogs() })
  items.append(.divider)
  items.append(KitMenuItem(title: "Repair", enabled: !model.sessionRunning && model.installing.isEmpty && !model.nothingInstalled) { model.repair() })
  items.append(KitMenuItem(title: "Uninstall…", enabled: model.installing.isEmpty && !model.anyGameRunning) { model.uninstallEverything() })
  return items
}

// One game's own, beside its Play
@MainActor
func packGameMenu(_ model: PackModel, _ game: PackModel.Game) -> [KitMenuItem] {
  let free = model.installing.isEmpty && model.busyWith[game] == nil && model.state(of: game) != .running
  return [
    KitMenuItem(title: "Show Logs") { model.showLogs() },
    // (Steam checks a Windows game's files, which it cannot while it runs them)
    KitMenuItem(title: "Repair \(game.title)", enabled: free && !(game.inSteam && model.sessionRunning)) { model.repair(game) },
    .divider,
    KitMenuItem(title: "Uninstall \(game.title)…", enabled: free && !(game.inSteam && model.sessionRunning)) { model.uninstall(game) },
  ]
}

// MARK: - A game's box

// The game's picture and name, and how it stands: not there, on its way, there, running.
// Pressing it puts the game on the stage.
struct PackBox: View {
  @ObservedObject var model: PackModel
  let game: PackModel.Game

  var body: some View {
    let theme = game.theme
    let state = model.state(of: game)
    let on = model.selected == game && !model.showsInstall
    // Quake Live as a QL on Mac 0.1.0 install has it, in that app's own Steam
    let inOldApp = game == .quakelive && model.quakeLiveInOldApp
    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
    VStack(spacing: 0) {
      // (dimmed only while nothing of the game is here or on its way)
      ArtView(art: PackArt.box(game))
        .opacity(state == .notInstalled && model.loaded && !inOldApp ? 0.55 : 1)
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 8) {
          Text(game.title).kitText(15, .semibold).foregroundStyle(theme.fg).lineLimit(1)
          Spacer(minLength: 0)
          if model.loaded && state == .notInstalled && model.busyWith[game] == nil && !inOldApp {
            Button("Install") { model.boxInstall(game) }
              .secondaryButton(.small)
              .disabled(!model.canInstall)
              .accessibilityLabel("Install \(game.title)")
          }
        }
        .frame(height: 26)
        // (before the first status nothing is known: the box says nothing yet)
        if model.loaded {
          if inOldApp { quiet("In \(OldInstall.appName)", theme) } else { stateLine(state, theme) }
        }
        Spacer(minLength: 0)
      }
      .padding(EdgeInsets(top: 12, leading: 14, bottom: 14, trailing: 14))
      .frame(height: 98, alignment: .top)
    }
    .frame(width: PackArt.boxWidth)
    .background(on ? theme.surface : theme.bgRaised)
    .clipShape(shape)
    .overlay(shape.strokeBorder(on ? theme.accentText : theme.border, lineWidth: on ? 2 : 1))
    .contentShape(shape)
    .onTapGesture { model.select(game) }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(game.title)
    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { model.select(game) }
    .theme(theme)
  }

  @ViewBuilder
  private func stateLine(_ state: PackModel.BoxState, _ theme: Theme) -> some View {
    if let busy = model.busyWith[game] {
      quiet(busy, theme)
    } else {
      switch state {
      case .notInstalled: quiet("Not installed", theme)
      case .installing: quiet("Installing…", theme)
      case .waitingForSteam: quiet("Waiting for Steam", theme)
      case .downloading(let progress):
        if let progress {
          VStack(alignment: .leading, spacing: 6) {
            ProgressBar(fraction: Double(progress.done) / Double(progress.total))
              .frame(height: 4)
            Text("\(megabytes(progress.done)) of \(megabytes(progress.total)) MB")
              .kitText(12).foregroundStyle(theme.fg3).monospacedDigit().lineLimit(1)
          }
        } else {
          quiet("Steam is downloading it", theme)
        }
      case .free: there(game.freeName, theme)
      case .installed: there("Installed", theme)
      case .running: there("Running", theme)
      }
    }
  }

  private func quiet(_ text: String, _ theme: Theme) -> some View {
    Text(text).kitText(12).foregroundStyle(theme.fg3).lineLimit(1).frame(height: 18)
  }

  private func there(_ text: String, _ theme: Theme) -> some View {
    HStack(spacing: 6) {
      StatusDot(color: theme.good)
      Text(text).kitText(12, .medium).foregroundStyle(theme.fg2).lineLimit(1)
    }
    .frame(height: 18)
  }
}

// MARK: - The stage

// Under the boxes: the selected game with its Play and its settings, or the install.
struct PackStage: View {
  @ObservedObject var model: PackModel

  var body: some View {
    if model.showsOldInstall {
      PackOldInstall(model: model)
    } else if model.showsInstall {
      PackInstall(model: model)
    } else {
      switch model.selected {
      case .quakelive:
        QuakeLiveStage(model: model.quakeLive, retinaNote: PackArt.retinaNote, menu: { packGameMenu(model, .quakelive) })
      case .quake4:
        QuakeFourStage(model: model.quake4, retinaNote: PackArt.retinaNote, menu: { packGameMenu(model, .quake4) })
      case .quake:
        NativeStage(model: model.quake, installed: model.installed(.quake), locked: locked(model.quake), menu: { packGameMenu(model, .quake) })
      case .quake2:
        NativeStage(model: model.quake2, installed: model.installed(.quake2), locked: locked(model.quake2), menu: { packGameMenu(model, .quake2) })
      case nil:
        EmptyView()
      }
    }
  }
}

extension PackStage {
  // An install, or the other native game's panel, has the backend: this panel changes nothing
  // of its game's files meanwhile. (Play of what is there needs none of that and stays.)
  fileprivate func locked(_ panel: FirstStartModel) -> Bool {
    !model.installing.isEmpty || !model.busyWith.isEmpty || model.quake4.operation != nil || model.quakeLive.operation != nil
      || [model.quake, model.quake2].contains { $0 !== panel && ($0.fetching || $0.playing != nil || $0.gettingFromSteam) }
  }
}

// Quake or Quake II on the stage: Play on the left, and on the right which game files it plays
// with, the three rows of the game's own first-start window.
//
// A game that is not installed has the same rows, nothing in use yet, and one action in Play's
// place: Download on Steam while Steam's copy is chosen and not there, else Install, which makes
// the chosen source the game's (a folder's files copied, the free version fetched).
struct NativeStage: View {
  @ObservedObject var model: FirstStartModel
  let installed: Bool
  var locked = false   // the backend is at something else: nothing here that fetches or copies
  let menu: () -> [KitMenuItem]

  var body: some View {
    let game = model.game
    GameStage(art: game.stage) {
      if model.loaded {
        VStack(alignment: .leading, spacing: 12) {
          HStack(spacing: 8) {
            action
            if installed { IconMenuButton(name: "More for \(game.name)", items: menu) }
          }
          if !model.running, model.fetching || model.playing != nil, let progress = model.copyProgress {
            ProgressAmount(done: progress.done, total: progress.total)
          }
          if let problem = model.problem {
            ProblemLine(message: problem)
          }
        }
      }
    } settings: {
      if model.loaded {
        if model.gettingFromSteam {
          VStack(alignment: .leading, spacing: 12) {
            Panel(fill: game.theme.bg) {
              ForEach(model.steamSteps, id: \.step.id) { entry in
                StepRow(title: entry.step.title, detail: entry.step.detail, state: entry.state,
                        progress: entry.progress.map { (done: $0.done, total: $0.total) })
              }
            }
            Button("Cancel") { model.cancel() }.secondaryButton()
          }
        } else {
          Panel(fill: game.theme.bg) {
            FirstStartRows(model: model)
          }
          // (while the game runs its files are its own: nothing here can be changed. The rows
          // keep their look, as the design draws them beside a running game. A row reached by
          // the keyboard writes nothing either: only Play does, and it is refused then.)
          .allowsHitTesting(!(model.running || locked))
        }
      }
    }
    .theme(game.theme)
  }

  // Play (Install, for a game that is not there yet), or Download on Steam while Steam's copy is
  // chosen and not there; and in their place what is under way, or that the game runs
  @ViewBuilder
  private var action: some View {
    let game = model.game
    if model.running {
      BusyStatus(label: "\(game.name) Is Running", mark: .dot)
    } else if model.opening {
      BusyStatus(label: "Starting \(game.name)…")
    } else if model.gettingFromSteam {
      BusyStatus(label: "Getting It from Steam…")
    } else if model.fetching || model.playing != nil {
      BusyStatus(label: model.fetchLabel)
    } else if model.choice == .steam && model.steam != "found" {
      PrimaryButton(title: "Download on Steam", icon: .download, compact: true) { model.getFromSteam() }
        .keyboardShortcut(.defaultAction)
        .disabled(locked)
    } else if !installed {
      PrimaryButton(title: "Install", icon: .download) { model.install() }
        .keyboardShortcut(.defaultAction)
        .disabled(!model.canPlay || locked)
    } else {
      PrimaryButton(title: "Play", icon: .play) { model.play() }
        .keyboardShortcut(.defaultAction)
        .disabled(!model.canPlay || (locked && !model.playsAtOnce))
    }
  }
}

// MARK: - A QL on Mac 0.1.0 install

// QL on Mac has Steam and Quake Live already, in its own bottle: which way to go, before
// anything here makes a second Steam. In the stage's place, while no game is on it.
struct PackOldInstall: View {
  @ObservedObject var model: PackModel

  var body: some View {
    let theme = Theme.pack
    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
    HStack(alignment: .top, spacing: 24) {
      VStack(alignment: .leading, spacing: 14) {
        Text(OldInstall.heading)
          .kitText(18, .semibold, line: 23)
          .foregroundStyle(theme.fg)
          .fixedSize(horizontal: false, vertical: true)
        OldInstallActions(gate: model.old, compact: true)
      }
      .frame(width: 236, alignment: .leading)
      OldInstallWays(gate: model.old, fill: theme.bg)
        .frame(maxWidth: .infinity)
    }
    .padding(20)
    .frame(width: PackArt.width - 2 * PackArt.side, height: 338, alignment: .topLeading)
    .background(shape.fill(theme.bgRaised))
    .overlay(shape.strokeBorder(theme.border, lineWidth: 1))
    .theme(.pack)
  }
}

// MARK: - The install

// All four games in one go, or the ones still missing, or one: what will be done, and while it
// runs how far it is. The rows are the design's five in the order the backend takes them.
struct PackInstall: View {
  @ObservedObject var model: PackModel

  var body: some View {
    let theme = Theme.pack
    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
    let running = !model.installing.isEmpty
    HStack(alignment: .top, spacing: 24) {
      VStack(alignment: .leading, spacing: 14) {
        Text(model.installHeading)
          .kitText(18, .semibold)
          .foregroundStyle(theme.fg)
          .fixedSize(horizontal: false, vertical: true)
        if running {
          Button("Cancel") { model.cancelInstall() }
            .secondaryButton(.tall, fullWidth: true)
        } else {
          PrimaryButton(title: model.failure != nil ? "Try Again" : model.installButton, icon: model.failure != nil ? .retry : .download) {
            model.install(model.installGames)
          }
          .keyboardShortcut(.defaultAction)
          .disabled(model.installGames.isEmpty)
        }
        if model.failure != nil {
          Button("Show Logs") { model.showLogs() }.secondaryButton(fullWidth: true)
        }
        Text(note(running))
          .kitText(12, line: 17)
          .foregroundStyle(theme.fg3)
          .fixedSize(horizontal: false, vertical: true)
      }
      .frame(width: 236, alignment: .leading)
      Panel(fill: theme.bg) {
        ForEach(model.installRows) { row in
          StepRow(title: row.title, detail: row.detail, state: row.state,
                  progress: row.progress.map { (done: $0.done, total: $0.total) },
                  failure: row.state == .failed ? model.failure : nil)
        }
      }
      .frame(maxWidth: .infinity)
    }
    .padding(20)
    .frame(width: PackArt.width - 2 * PackArt.side, height: 338, alignment: .topLeading)
    .background(shape.fill(theme.bgRaised))
    .overlay(shape.strokeBorder(theme.border, lineWidth: 1))
    .theme(.pack)
  }

  private func note(_ running: Bool) -> String {
    let games = model.installGames
    if running {
      return games.contains(where: \.inSteam)
        ? "Steam downloads one game at a time. A game can be played as soon as its box says Installed."
        : "A game can be played as soon as its box says it is there."
    }
    if games.count == PackModel.Game.allCases.count {
      return "One game alone: Install in its box. Quake and Quake II also play free, as shareware and demo."
    }
    return "Quake and Quake II play free at once, as shareware and demo. A copy you own in Steam: choose it in the game's panel."
  }
}
