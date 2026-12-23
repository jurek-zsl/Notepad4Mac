import AppKit

/// The skin's left window edge: its tile repeated down the full height. Zero width (and hidden) without a skin.
final class SkinEdgeView: ThemedView {
    static let width: CGFloat = 12

    init() {
        super.init()
        widthAnchor.constraint(equalToConstant: Self.width).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        guard let tile = SkinStore.shared.art?.leftTile else { return }
        Crisp.tile(tile, in: bounds, axis: .vertical)
    }
}

#if DEVKIT
extension SkinEdgeView: PartReporting {
    var previewParts: [PreviewPart] { [PreviewPart(id: .leftEdge, rect: bounds)] }
}
#endif
