// pack-render <folder>: every state of the pack's window as PNGs (Render.swift).
// pack-render --drive <folder> first | ready: the window's model against the shared backend in
// a sandbox (Drive.swift; app/games/pack/test-window.zsh runs it).
// The pack's window without its app: built and run by app/games/pack/render.zsh.

import AppKit

@main
enum RenderMain {
  @MainActor static func main() {
    let arguments = CommandLine.arguments
    if let i = arguments.firstIndex(of: "--drive"), i + 2 < arguments.count {
      PackDrive.run(into: URL(fileURLWithPath: arguments[i + 1]), scenario: arguments[i + 2])
    }
    PackRender.run(into: URL(fileURLWithPath: arguments.count > 1 ? arguments[1] : "."))
  }
}
