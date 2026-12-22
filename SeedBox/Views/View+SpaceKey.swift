import SwiftUI

extension View {
    /// Runs `action` once each time Space is pressed. macOS repeats a key that is
    /// held down, and a repeated Space must not undo what the first one did.
    func onSpaceKey(perform action: @escaping () -> KeyPress.Result) -> some View {
        onKeyPress(.space, phases: [.down, .repeat]) { press in
            press.phase == .down ? action() : .handled
        }
    }
}
