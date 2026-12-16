import Foundation

public struct TabItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var url: URL?
    public var isDirty: Bool
    public var format: TextFormat

    public var title: String { url?.lastPathComponent ?? "Untitled" }

    public init(id: UUID = UUID(), url: URL? = nil, isDirty: Bool = false, format: TextFormat = .newFile) {
        self.id = id
        self.url = url
        self.isDirty = isDirty
        self.format = format
    }
}

public enum OpenOutcome: Equatable {
    case selectedExisting(UUID), reusedEmpty(UUID), created(UUID)
}

public enum CloseOutcome: Equatable {
    case closed(newSelection: UUID), lastTabClosed
}

public final class TabStore {
    public private(set) var tabs: [TabItem]
    public private(set) var selectedID: UUID

    public init() {
        let first = TabItem()
        tabs = [first]
        selectedID = first.id
    }

    @discardableResult
    public func newTab() -> UUID {
        let tab = TabItem()
        tabs.append(tab)
        selectedID = tab.id
        return tab.id
    }

    public func open(url: URL, format: TextFormat) -> OpenOutcome {
        let target = url.standardizedFileURL
        if let existing = tabs.first(where: { $0.url?.standardizedFileURL == target }) {
            selectedID = existing.id
            return .selectedExisting(existing.id)
        }
        if tabs.count == 1, tabs[0].url == nil, !tabs[0].isDirty {
            tabs[0].url = url
            tabs[0].format = format
            selectedID = tabs[0].id
            return .reusedEmpty(tabs[0].id)
        }
        let tab = TabItem(url: url, format: format)
        tabs.append(tab)
        selectedID = tab.id
        return .created(tab.id)
    }

    /// Closing the last tab empties the store; the window controller then closes the window.
    public func close(_ id: UUID) -> CloseOutcome {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return .closed(newSelection: selectedID) }
        if tabs.count == 1 {
            tabs.removeAll()
            return .lastTabClosed
        }
        tabs.remove(at: index)
        if id == selectedID {
            selectedID = tabs[min(index, tabs.count - 1)].id
        }
        return .closed(newSelection: selectedID)
    }

    public func move(_ id: UUID, toIndex: Int) {
        guard let from = tabs.firstIndex(where: { $0.id == id }) else { return }
        let tab = tabs.remove(at: from)
        tabs.insert(tab, at: max(0, min(toIndex, tabs.count)))
    }

    public func select(_ id: UUID) {
        if tabs.contains(where: { $0.id == id }) { selectedID = id }
    }

    public func selectNext() { step(by: 1) }
    public func selectPrevious() { step(by: -1) }

    /// 1...8 select by position; 9 selects the last tab. Out of range does nothing.
    public func select(number: Int) {
        guard number >= 1, !tabs.isEmpty else { return }
        if number == 9 { selectedID = tabs[tabs.count - 1].id; return }
        if number <= tabs.count { selectedID = tabs[number - 1].id }
    }

    public func update(_ id: UUID, _ change: (inout TabItem) -> Void) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        change(&tabs[index])
    }

    private func step(by delta: Int) {
        guard let index = tabs.firstIndex(where: { $0.id == selectedID }), !tabs.isEmpty else { return }
        selectedID = tabs[(index + delta + tabs.count) % tabs.count].id
    }
}
