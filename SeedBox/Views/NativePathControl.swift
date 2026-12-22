import AppKit
import SwiftUI

/// SwiftUI has no control that shows where a folder is, with an icon for each
/// folder on the way, so this wraps AppKit's.
struct NativePathControl: NSViewRepresentable {
    var url: URL

    func makeNSView(context: Context) -> NSPathControl {
        let control = NSPathControl()
        control.pathStyle = .standard
        control.isEditable = false
        control.backgroundColor = .clear
        control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return control
    }

    func updateNSView(_ control: NSPathControl, context: Context) {
        control.url = url
        control.toolTip = url.path
    }
}
