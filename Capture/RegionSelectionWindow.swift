import AppKit

final class RegionSelectionWindow: NSWindow {
    private let selectionView: RegionSelectionView

    init(
        screen: NSScreen,
        image: CGImage,
        onComplete: @escaping (CGRect) -> Void,
        onCancel: @escaping () -> Void
    ) {
        selectionView = RegionSelectionView(
            frame: NSRect(origin: .zero, size: screen.frame.size),
            image: image,
            onComplete: onComplete,
            onCancel: onCancel
        )

        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        ignoresMouseEvents = false
        isReleasedWhenClosed = false
        contentView = selectionView
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class RegionSelectionView: NSView {
    private let image: NSImage
    private let onComplete: (CGRect) -> Void
    private let onCancel: () -> Void

    private var startPoint: NSPoint?
    private var currentPoint: NSPoint?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(
        frame: NSRect,
        image: CGImage,
        onComplete: @escaping (CGRect) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.image = NSImage(cgImage: image, size: frame.size)
        self.onComplete = onComplete
        self.onCancel = onCancel
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var selection: CGRect? {
        guard let startPoint, let currentPoint else { return nil }
        let rect = CGRect(
            x: min(startPoint.x, currentPoint.x),
            y: min(startPoint.y, currentPoint.y),
            width: abs(startPoint.x - currentPoint.x),
            height: abs(startPoint.y - currentPoint.y)
        ).intersection(bounds)
        guard rect.width >= 1, rect.height >= 1 else { return nil }
        return rect
    }

    override func draw(_ dirtyRect: NSRect) {
        image.draw(in: bounds)

        let dim = NSColor.black.withAlphaComponent(0.46)
        if let selection {
            let mask = NSBezierPath(rect: bounds)
            mask.append(NSBezierPath(rect: selection))
            mask.windingRule = .evenOdd
            dim.setFill()
            mask.fill()

            NSColor.white.setStroke()
            let border = NSBezierPath(rect: selection)
            border.lineWidth = 1
            border.stroke()

            NSColor.white.setFill()
            for point in [
                CGPoint(x: selection.minX, y: selection.minY),
                CGPoint(x: selection.maxX, y: selection.minY),
                CGPoint(x: selection.minX, y: selection.maxY),
                CGPoint(x: selection.maxX, y: selection.maxY)
            ] {
                NSBezierPath(ovalIn: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6)).fill()
            }

            drawPill(
                "\(Int(selection.width)) × \(Int(selection.height))",
                at: CGPoint(x: selection.midX, y: selection.maxY + 14)
            )
        } else {
            dim.setFill()
            NSBezierPath(rect: bounds).fill()
        }

        drawPill(
            "拖动选择区域  ·  Esc 取消",
            at: CGPoint(x: bounds.midX, y: 34)
        )
    }

    private func drawPill(_ text: String, at center: CGPoint) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        let padding = NSSize(width: 12, height: 6)
        let rect = CGRect(
            x: center.x - size.width / 2 - padding.width,
            y: center.y - size.height / 2 - padding.height,
            width: size.width + padding.width * 2,
            height: size.height + padding.height * 2
        )
        NSColor.black.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8).fill()
        (text as NSString).draw(
            at: CGPoint(x: rect.minX + padding.width, y: rect.minY + padding.height),
            withAttributes: attributes
        )
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        startPoint = convert(event.locationInWindow, from: nil)
        currentPoint = startPoint
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        currentPoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        currentPoint = convert(event.locationInWindow, from: nil)
        guard let selection, selection.width >= 8, selection.height >= 8 else {
            onCancel()
            return
        }
        onComplete(selection)
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53:
            onCancel()
        case 36, 76:
            guard let selection, selection.width >= 8, selection.height >= 8 else { return }
            onComplete(selection)
        default:
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }
}
