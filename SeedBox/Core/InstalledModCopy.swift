import Foundation

/// An installed copy of a mod. A mod can have several, such as an old one that
/// is off beside a new one that is on.
protocol InstalledModCopy {
    var isEnabled: Bool { get }
    var manifest: ModManifest? { get }
}

extension ModInfo: InstalledModCopy {}
extension InstalledModLocation: InstalledModCopy {}

extension Sequence where Element: InstalledModCopy {
    /// Of several copies of one mod, the one that counts. The game ignores a
    /// copy that is off, so one that is on goes first, and then the newest.
    var copyInUse: Element? {
        var best: Element?
        for copy in self {
            guard let current = best else {
                best = copy
                continue
            }

            let isNewer = ModVersionComparator.compare(
                copy.manifest?.version ?? "",
                to: current.manifest?.version ?? ""
            ) == .orderedDescending
            let isBetter = copy.isEnabled == current.isEnabled ? isNewer : copy.isEnabled
            if isBetter {
                best = copy
            }
        }
        return best
    }
}
