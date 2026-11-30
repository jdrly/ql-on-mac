// App updates: Sparkle with its own standard window. A build has updates only when its Info.plist
// names a feed (SUFeedURL, set by the app's build script together with the feed's public key);
// without one Sparkle is never started and the window says so. Installing always takes a click.
// Shared by the apps: each says its name and the bundle id its released build has (a copy under
// another id, as a test makes, never starts Sparkle).

import AppKit
import Sparkle
import SwiftUI

@MainActor
final class Updates: ObservableObject {
  @Published var automatic = false
  let version: String
  private var controller: SPUStandardUpdaterController?
  private let previewAvailable: Bool

  init(appName: String, bundleID: String) {
    let app = Bundle.main
    version = app.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    previewAvailable = false
    let feed = app.object(forInfoDictionaryKey: "SUFeedURL") as? String ?? ""
    guard app.bundleIdentifier == bundleID, !feed.isEmpty else {
      NSLog("\(appName): this build has no update feed. Updates are off.")
      return
    }
    let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    self.controller = controller
    automatic = controller.updater.automaticallyChecksForUpdates
  }

  // A fixed state for the headless render
  init(previewVersion: String, available: Bool, automatic: Bool) {
    version = previewVersion
    previewAvailable = available
    self.automatic = automatic
  }

  var available: Bool { controller != nil || previewAvailable }

  func setAutomatic(_ on: Bool) {
    controller?.updater.automaticallyChecksForUpdates = on
    automatic = on
  }

  func check() { controller?.checkForUpdates(nil) }

  // What the window's updates row shows and does
  var shown: AppUpdates {
    AppUpdates(version: version, available: available, automatic: automatic,
               setAutomatic: { [weak self] on in self?.setAutomatic(on) },
               check: { [weak self] in self?.check() })
  }
}
