// Quake 4 on the launcher kit (app/kit): the game's art, its own settings, and the two ways the
// kit's pieces for a Steam game are put together. QuakeFourWindow is the Quake 4 launcher's
// whole window; QuakeFourStage is the same game inside the pack's window.
//
// The frames are "3 · Quake 4" and the stage of "5 · Quakes on Mac — Quake 4 selected" in
// the design file (not published).

import SwiftUI

enum QuakeFourArt {
  static let name = "Quake 4"
  static let heroFile = "q4-steam-library-hero.jpg"   // 1920 by 620
  static let logoFile = "q4-steam-logo.png"           // 1280 by 720, the wordmark in its middle band

  // The header: the picture drawn 615 wide behind 480 by 176; the wordmark is a 206 by 40
  // window onto the logo file drawn 221 wide.
  static let header = HeaderArt(
    name: name,
    hero: ArtPlacement(file: heroFile, box: CGRect(x: 0, y: 0, width: 480, height: 176),
                       image: CGRect(x: -12.288, y: -11.945, width: 615.36, height: 198.704)),
    logo: ArtPlacement(file: logoFile, box: CGRect(x: 22, y: 112, width: 206, height: 40),
                       image: CGRect(x: -7.231, y: -42.236, width: 220.626, height: 124.16)))

  // The stage: the picture 1,308 wide behind 944 by 338, the wordmark at 190 by 37
  static let stage = StageArt(
    name: name,
    logo: ArtPlacement(file: logoFile, box: CGRect(x: 0, y: 0, width: 190, height: 37),
                       image: CGRect(x: -6.669, y: -38.956, width: 203.49, height: 114.848)),
    backdrop: ArtPlacement(file: heroFile, box: CGRect(x: 0, y: 0, width: 944, height: 338),
                           image: CGRect(x: -182.194, y: -40.56, width: 1308.384, height: 422.5)))

  static let unofficial = "Unofficial. Not made, endorsed or supported by id Software or Bethesda. Quake is a trademark of id Software LLC."
}

// MARK: - The launcher's window

// Install, the wait for Steam's download, or Play with three groups under it: how Play starts
// the game, Q4Max, and (closed until asked for) what is the app's and Steam's.
struct QuakeFourWindow: View {
  @ObservedObject var model: QuakeFourModel
  let updates: AppUpdates
  @State private var appSettingsOpen: Bool

  init(model: QuakeFourModel, updates: AppUpdates, appSettingsOpen: Bool = false) {
    self.model = model
    self.updates = updates
    _appSettingsOpen = State(initialValue: appSettingsOpen)
  }

  var body: some View {
    LauncherWindow(art: QuakeFourArt.header) {
      switch model.phase {
      case .loading:
        Color.clear.frame(height: 220)
      case .setup, .working:
        if model.asksOldInstall {
          // QL on Mac 0.1.0 has a Steam of its own: which way to go, in Install's place
          OldInstallColumn(gate: model.old)
        } else {
          GameInstall(model: model)
        }
      case .waitingForGame:
        GameWaiting(model: model)
      case .ready:
        GamePlay(model: model)
        QuakeFourStartPanel(model: model)
        QuakeFourModPanel(model: model)
        Panel {
          DisclosureRow(label: "Steam, display and updates", open: $appSettingsOpen)
          if appSettingsOpen {
            RetinaRow(model: model)
            SteamRows(model: model)
            UpdatesRow(updates: updates)
          }
        }
      }
      LauncherFooter(text: QuakeFourArt.unofficial) {
        if model.phase == .ready || model.phase == .waitingForGame {
          MenuButton(title: "More") { steamGameMenu(model) }
        }
      }
    }
    .theme(.q4)
  }
}

// MARK: - The stage in the pack

// Play on the left; how it starts the game in one panel and Q4Max with the display in another.
//
// A game that is not installed: Download on Steam on the left, the install's steps on the right
// (the shared ones done where another game put them there); then the wait for Steam's download.
struct QuakeFourStage: View {
  @ObservedObject var model: QuakeFourModel
  var retinaNote: String? = nil
  var menu: (() -> [KitMenuItem])? = nil   // the game's own menu, where the window around has one for it

  var body: some View {
    GameStage(art: QuakeFourArt.stage) {
      switch model.phase {
      case .ready:
        GamePlay(model: model) {
          IconMenuButton(name: "More for Quake 4") { menu?() ?? steamGameMenu(model) }
        }
      case .setup, .working: GameInstallAction(model: model, compact: true)
      case .waitingForGame: GameWaitingAction(model: model)
      case .loading: EmptyView()
      }
    } settings: {
      switch model.phase {
      case .ready:
        QuakeFourStartPanel(model: model, fill: Theme.q4.bg, hints: false)
        QuakeFourModPanel(model: model, fill: Theme.q4.bg) {
          RetinaRow(model: model, note: retinaNote)
        }
      case .setup, .working: GameInstallSteps(model: model, fill: Theme.q4.bg)
      case .waitingForGame: GameStageWaiting(model: model, fill: Theme.q4.bg)
      case .loading: EmptyView()
      }
    }
    .theme(.q4)
  }
}

// MARK: - How Play starts the game

// The menu (to join servers), or a server of one's own with its map, bots and tick rate. A
// server of one's own is Q4Max's: without the mod, or with it switched off, only the menu.
struct QuakeFourStartPanel: View {
  @ObservedObject var model: QuakeFourModel
  var fill: Color? = nil
  var hints = true   // the stage in the pack is too narrow for the lines under the names

  var body: some View {
    Panel(fill: fill) {
      SettingRow(label: "Play opens", hint: hints ? opensHint : nil, problem: model.problem(with: "opens")) {
        Segmented(name: "Play opens",
                  options: [.init(label: "The menu", value: QuakeFourModel.Opens.menu),
                            .init(label: "My own server", value: QuakeFourModel.Opens.server, enabled: model.modOn)],
                  selection: Binding(get: { model.opens }, set: { model.set("opens", $0.rawValue) }))
      }
      if model.opens == .server {
        SettingRow(label: "Map", problem: model.problem(with: "map")) {
          PopupButton(options: model.maps, selection: Binding(get: { model.map }, set: { model.set("map", $0) }), width: 132)
        }
        SettingRow(label: "Bots") {
          Segmented(name: "Bots", options: (0...3).map { Segmented<Int>.Option(label: String($0), value: $0) },
                    selection: Binding(get: { model.bots }, set: { model.set("bots", String($0)) }), segmentWidth: 34)
        }
        SettingRow(label: "Tick rate", value: "\(model.framesPerSecond) fps") {
          Segmented(name: "Tick rate", options: [90, 125, 240].map { Segmented<Int>.Option(label: String($0), value: $0) },
                    selection: Binding(get: { model.tick }, set: { model.set("tick", String($0)) }), segmentWidth: 46)
        }
        ToggleRow(label: "Stay in the warmup", hint: hints ? "No countdown and no match." : nil,
                  isOn: Binding(get: { model.warmup }, set: { model.set("warmup", $0 ? "on" : "off") }))
      }
    }
  }

  private var opensHint: String {
    if !model.modOn { return "A server of your own needs Q4Max." }
    return model.opens == .server ? "Straight into the map." : "Q4Max's menu, to join servers."
  }
}

// MARK: - Q4Max

// The mod most of Quake 4's online play was on. It is not ours to ship: the person downloads
// its archive from ModDB and adds it here. Once it is there: on or off, and its lighting.
// `more` are rows of the same panel after these (the pack puts Retina there).
struct QuakeFourModPanel<More: View>: View {
  @ObservedObject var model: QuakeFourModel
  var fill: Color? = nil
  @ViewBuilder let more: () -> More
  @Environment(\.theme) private var theme

  var body: some View {
    Panel(fill: fill) {
      switch model.mod {
      case .none:
        VStack(alignment: .leading, spacing: 0) {
          SettingRow(label: "Q4Max", value: "Not added",
                     hint: model.modError == nil ? "Download q4max082.zip from ModDB, then add it." : nil) {
            LinkButton(title: "ModDB") { model.openModPage() }
            Button("Add…") { model.chooseMod() }.secondaryButton()
          }
          if let error = model.modError {
            Text(error)
              .kitText(12, line: 17)
              .foregroundStyle(theme.danger)
              .fixedSize(horizontal: false, vertical: true)
              .padding(EdgeInsets(top: 0, leading: 14, bottom: 11, trailing: 14))
          }
        }
      case .adding:
        SettingRow(label: "Q4Max", value: "Adding…") {
          Marker(state: .current)
        }
      case .added(let version):
        ToggleRow(label: "Q4Max", value: version, hint: "The mod for competitive play.", problem: model.problem(with: "q4max_on"),
                  isOn: Binding(get: { model.modOn }, set: { model.set("q4max_on", $0 ? "on" : "off") }))
      }
      if model.modOn {
        SettingRow(label: "Lighting", hint: model.lighting == .ambient ? "Flat light, no shadows." : "Every light on its own, with shadows.",
                   problem: model.problem(with: "lighting")) {
          Segmented(name: "Lighting",
                    options: [.init(label: "Per light", value: QuakeFourModel.Lighting.perLight),
                              .init(label: "Ambient", value: QuakeFourModel.Lighting.ambient)],
                    selection: Binding(get: { model.lighting }, set: { model.set("lighting", $0.rawValue) }))
        }
      }
      more()
    }
  }
}

extension QuakeFourModPanel where More == EmptyView {
  init(model: QuakeFourModel, fill: Color? = nil) {
    self.init(model: model, fill: fill) { EmptyView() }
  }
}
