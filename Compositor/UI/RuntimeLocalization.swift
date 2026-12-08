import Foundation

extension String {
    /// The string catalog's translation of a label or tip that reaches a view as a `String` rather than a literal,
    /// so `Text` and `.help` don't look it up themselves. A string with no entry comes back unchanged, so this is
    /// safe on text that's already translated. Keep it off names the person chose, such as a layer's or a project's.
    nonisolated var localizedUI: String { Bundle.main.localizedString(forKey: self, value: nil, table: nil) }
}
