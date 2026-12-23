import Foundation

/// What a new plugin or theme starts from.
public enum PluginTemplates {
    /// A reading time: one command with a menu item and a shortcut, and a status bar item that follows the text.
    public static func plugin(name: String, author: String) -> [String: Data] {
        let slug = slug(name)
        return ["plugin.json": Data("""
            {
              "id": \(json(id(name, author))),
              "name": \(json(name)),
              "version": "1.0.0",
              "apiVersion": 1,\(authorLine(author))
              "description": "Shows how long the document takes to read.",
              "main": "main.js",
              "contributes": {
                "commands": [{ "id": "\(slug).show", "title": "Show Reading Time" }],
                "keybindings": [{ "command": "\(slug).show", "key": "ctrl+alt+r" }],
                "menus": { "Plugins": [{ "command": "\(slug).show", "separatorBefore": true }] },
                "statusItems": [{ "id": "\(slug).status", "align": "right" }]
              }
            }

            """.utf8), "main.js": Data("""
            function minutes() {
              var doc = n4m.documents.current();
              if (!doc || doc.large) return 0;   // a file of 16 MB or more has no text here
              return Math.ceil((doc.text.match(/\\S+/g) || []).length / 200);
            }

            function refresh() {
              n4m.ui.statusItem('\(slug).status', { text: minutes() + ' min read', tooltip: 'At 200 words a minute' });
            }

            n4m.commands.register('\(slug).show', function () {
              n4m.ui.toast('This takes about ' + minutes() + ' min to read.');
            });

            n4m.documents.on('change', refresh);
            n4m.documents.on('activate', refresh);
            refresh();

            """.utf8)]
    }

    /// A dark theme that sets every colour people look at.
    public static func theme(name: String, author: String) -> [String: Data] {
        let slug = slug(name)
        return ["plugin.json": Data("""
            {
              "id": \(json(id(name, author))),
              "name": \(json(name)),
              "version": "1.0.0",
              "apiVersion": 1,\(authorLine(author))
              "description": "A theme.",
              "contributes": {
                "themes": [{ "id": "\(slug)", "label": \(json(name)), "file": "themes/\(slug).json" }]
              }
            }

            """.utf8), "themes/\(slug).json": Data("""
            {
              "id": "\(slug)",
              "label": \(json(name)),
              "base": "dark",

              "page": "#1B1E27",
              "pageText": "#E3E6EE",
              "selection": "#3A4A6B",
              "caret": "#F5C46B",
              "lineHighlight": "#232733",
              "gutter": "#1B1E27",
              "gutterText": "#8790A5",

              "titleBar": "#14161D",
              "captionGlyph": "#E3E6EE",
              "menuStrip": "#14161D",
              "menuText": "#E3E6EE",
              "hover": "#2C3242",
              "border": "#343B4D",
              "statusBar": "#14161D",
              "statusText": "#C3C9D8",
              "scrollTrack": "#1B1E27",
              "scrollThumb": "#434B60",
              "arrow": "#AEB6C8",
              "accent": "#F5C46B",

              "syntax": {
                "keyword": "#D59BE8",
                "string": "#A5D38A",
                "comment": "#8790A5",
                "number": "#F0A978",
                "type": "#7FD0D8",
                "function": "#8AB4F8",
                "operator": "#C3C9D8",
                "tag": "#EE8E8E",
                "attribute": "#F0A978",
                "variable": "#E3E6EE",
                "constant": "#F0A978",
                "punctuation": "#AEB6C8"
              }
            }

            """.utf8)]
    }

    static func slug(_ text: String) -> String {
        let plain = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en")).lowercased()
        let parts = plain.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.map(String.init)
        return parts.isEmpty ? "untitled" : String(parts.joined(separator: "-").prefix(40)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    private static func id(_ name: String, _ author: String) -> String { "com.\(author.isEmpty ? "example" : slug(author)).\(slug(name))" }
    private static func authorLine(_ author: String) -> String { author.isEmpty ? "" : "\n  \"author\": \(json(author))," }
    private static func json(_ text: String) -> String {
        String(decoding: (try? JSONSerialization.data(withJSONObject: text, options: [.fragmentsAllowed, .withoutEscapingSlashes])) ?? Data("\"\"".utf8), as: UTF8.self)
    }
}
