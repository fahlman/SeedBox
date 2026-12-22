import SwiftUI

/// Colors only the symbol, because colored words are hard to read. In a selected
/// row the symbol takes the row's text color, which stands out there.
struct TintedSymbolLabelStyle: LabelStyle {
    @Environment(\.backgroundProminence) private var backgroundProminence

    var tint: Color

    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title
        } icon: {
            configuration.icon.foregroundStyle(symbolStyle)
        }
    }

    private var symbolStyle: AnyShapeStyle {
        backgroundProminence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(tint)
    }
}

extension LabelStyle where Self == TintedSymbolLabelStyle {
    static func tintedSymbol(_ tint: Color) -> TintedSymbolLabelStyle {
        TintedSymbolLabelStyle(tint: tint)
    }
}
