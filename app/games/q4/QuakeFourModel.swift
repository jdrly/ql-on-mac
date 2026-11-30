// Quake 4's state for any window that shows the game: its own launcher's, and the pack's. It is
// a game on the shared backend (kit/Sources/PlatformGame.swift has everything a Steam game
// shares); this file is what is Quake 4's own: how Play starts the game, Q4Max, the lighting.
// The names are the backend's (scripts/games/quake4.zsh):
//   opens menu|server, map, bots, tick, warmup on|off      how Play starts the game
//   q4max none|adding|<version>, q4max_on on|off           the mod; `mod quake4 <zip>` adds it
//   lighting perlight|ambient      the game's saved value (r_forceAmbient): the switch writes
//                                  the config, it is not a setting of one start
//   maps                           the multiplayer maps the game's files hold, comma separated

import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class QuakeFourModel: PlatformGame {
  enum Opens: String {
    case menu, server
  }

  enum Lighting: String {
    case perLight = "perlight", ambient
  }

  // Q4Max in the game's folder: not there, a chosen file being checked and unpacked, or there
  enum Mod: Equatable {
    case none, adding, added(version: String)
  }

  static let modPage = URL(string: "https://www.moddb.com/mods/q4max")!

  @Published var modError: String?   // why the chosen file was not taken as Q4Max
  @Published var addingMod = false   // the mod command runs

  init(appName: String, script: URL) {
    super.init(game: "quake4", gameName: "Quake 4", appName: appName, script: script)
  }

  // A fixed state, for the renders
  init(appName: String, previewStatus: [String: String], loaded: Bool = true, operation: GameOperation? = nil,
       stepIndex: Int = 0, progress: ByteProgress? = nil, failure: String? = nil, playError: String? = nil,
       launchProblem: LaunchProblem? = nil, modError: String? = nil, settingError: (key: String, message: String)? = nil) {
    super.init(game: "quake4", gameName: "Quake 4", appName: appName, previewStatus: previewStatus, loaded: loaded,
               operation: operation, stepIndex: stepIndex, progress: progress, failure: failure, playError: playError,
               launchProblem: launchProblem)
    self.modError = modError
    self.settingError = settingError
  }

  var mod: Mod {
    if addingMod { return .adding }
    switch status["q4max"] ?? "none" {
    case "none", "": return .none
    case "adding": return .adding
    case let version: return .added(version: version)
    }
  }
  // Q4Max is there and switched on: only then is there a server of one's own and its lighting
  var modOn: Bool {
    if case .added = mod { return status["q4max_on"] != "off" }
    return false
  }
  var opens: Opens { modOn && status["opens"] == "server" ? .server : .menu }
  var map: String { status["map"].flatMap { $0.isEmpty ? nil : $0 } ?? "q4dm7" }
  // the maps to choose from: what the game's files hold, and the chosen one whatever they hold
  var maps: [String] {
    let list = (status["maps"] ?? "").split(separator: ",").map(String.init)
    return list.contains(map) ? list : list + [map]
  }
  var bots: Int { Int(status["bots"] ?? "") ?? 0 }
  var tick: Int { Int(status["tick"] ?? "") ?? 240 }
  // Q4Max draws one frame a server tick, whole milliseconds apart: a tick of 240 is 4 ms, 250 frames a second
  var framesPerSecond: Int {
    let milliseconds = max(1, 1000 / max(tick, 1))
    return Int((1000 / Double(milliseconds)).rounded())
  }
  var warmup: Bool { status["warmup"] == "on" }
  var lighting: Lighting { status["lighting"] == Lighting.perLight.rawValue ? .perLight : .ambient }

  // what the backend said when it refused that setting
  func problem(with key: String) -> String? {
    settingError?.key == key ? settingError?.message : nil
  }

  func openModPage() { NSWorkspace.shared.open(QuakeFourModel.modPage) }

  // Add…: the person picks the q4max082.zip they downloaded; the backend checks it against the
  // sums ModDB and the mod publish and unpacks it. While it does, the row turns.
  func chooseMod() {
    guard !addingMod else { return }
    let panel = NSOpenPanel()
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.allowedContentTypes = [.zip]
    panel.message = "Choose the q4max082.zip you downloaded from ModDB."
    panel.prompt = "Add"
    guard panel.runModal() == .OK, let file = panel.url else { return }
    addMod(file)
  }

  func addMod(_ file: URL) {
    guard !addingMod else { return }
    modError = nil
    addingMod = true
    command(["mod", game, file.path]) { [weak self] _, error in
      self?.addingMod = false
      self?.modError = error
    }
  }
}
