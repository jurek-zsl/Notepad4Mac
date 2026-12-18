/// What a plugin may ask for. The user sees `summary` for each one before a plugin is enabled.
public enum PluginPermission: String, CaseIterable, Sendable {
    case window
    case filesRead = "files:read"
    case filesWrite = "files:write"
    case process
    case network
    case clipboard
    case keysOverride = "keys:override"
    case uiHTML = "ui:html"

    /// Plain words for the enable dialog and the Plugin Manager.
    public var summary: String {
        switch self {
        case .window: return "Change the window: hide or restyle the title bar, menus and status bar, and hide built-in menu items"
        case .filesRead: return "Read files and folders"
        case .filesWrite: return "Create, change and delete files and folders"
        case .process: return "Run programs on this Mac"
        case .network: return "Connect to the internet"
        case .clipboard: return "Read and change the clipboard"
        case .keysOverride: return "Replace built-in keyboard shortcuts"
        case .uiHTML: return "Show web pages inside panels"
        }
    }
}
