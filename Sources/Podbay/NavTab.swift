import Foundation

/// One tab in the bottom bar: a link taken from Podbay's own nav bar.
struct NavTab: Identifiable, Equatable {
    let title: String
    let path: String
    /// The fallback Search tab used when the site's bar has no search link.
    var focusesSearch = false

    var id: String { path + (focusesSearch ? "#search" : "") }

    var symbol: String { NavTab.symbol(for: title, path: path) }

    /// Path without the query, for matching against the page being shown.
    var basePath: String { path.components(separatedBy: "?").first ?? path }

    static let fallback: [NavTab] = [
        NavTab(title: L10n.tabHome, path: "/"),
        NavTab(title: L10n.tabSearch, path: "/search", focusesSearch: true),
    ]

    static func symbol(for title: String, path: String) -> String {
        if path == "/" { return "house" }
        let text = (title + " " + path).lowercased()
        let table: [(String, String)] = [
            ("search", "magnifyingglass"),
            ("home", "house"),
            ("browse", "square.grid.2x2"),
            ("categor", "square.grid.2x2"),
            ("discover", "safari"),
            ("explore", "safari"),
            ("chart", "chart.bar"),
            ("top", "chart.bar"),
            ("trend", "flame"),
            ("popular", "flame"),
            ("new", "sparkles"),
            ("librar", "books.vertical"),
            ("subscri", "books.vertical"),
            ("follow", "heart"),
            ("favorite", "heart"),
            ("queue", "list.bullet"),
            ("up next", "list.bullet"),
            ("histor", "clock"),
            ("download", "arrow.down.circle"),
            ("setting", "gearshape"),
            ("account", "person.crop.circle"),
            ("profile", "person.crop.circle"),
            ("sign in", "person.crop.circle"),
            ("log in", "person.crop.circle"),
            ("login", "person.crop.circle"),
            ("episode", "waveform"),
            ("podcast", "mic"),
        ]
        for (key, name) in table where text.contains(key) {
            return name
        }
        return "link"
    }
}
