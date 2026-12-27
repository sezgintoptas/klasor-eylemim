import AppKit

struct FruitIconOption: Identifiable, Equatable {
    let symbol: String
    let label: String
    var id: String { symbol }

    static let catalog: [FruitIconOption] = [
        FruitIconOption(symbol: "🍒", label: "Kiraz"),
        FruitIconOption(symbol: "🍓", label: "Çilek"),
        FruitIconOption(symbol: "🍎", label: "Elma"),
        FruitIconOption(symbol: "🍏", label: "Yeşil Elma"),
        FruitIconOption(symbol: "🍊", label: "Mandalina"),
        FruitIconOption(symbol: "🍋", label: "Limon"),
        FruitIconOption(symbol: "🍐", label: "Armut"),
        FruitIconOption(symbol: "🍑", label: "Şeftali"),
        FruitIconOption(symbol: "🍉", label: "Karpuz"),
        FruitIconOption(symbol: "🍇", label: "Üzüm"),
        FruitIconOption(symbol: "🫐", label: "Yaban Mersini"),
        FruitIconOption(symbol: "🍌", label: "Muz"),
        FruitIconOption(symbol: "🍍", label: "Ananas"),
        FruitIconOption(symbol: "🥭", label: "Mango"),
        FruitIconOption(symbol: "🥝", label: "Kivi"),
        FruitIconOption(symbol: "🥥", label: "Hindistan Cevizi"),
        FruitIconOption(symbol: "🍈", label: "Kavun"),
        FruitIconOption(symbol: "🥑", label: "Avokado")
    ]
}

enum AppIconManager {
    private static let iconSizes = [32, 64, 128, 256, 512]

    static func renderTransparentIcon(symbol: String, pixelSize: Int = 512) -> NSImage? {
        let image = NSImage(size: NSSize(width: pixelSize, height: pixelSize))
        let targetSizes = pixelSize >= 512 ? iconSizes : [pixelSize]
        var addedAny = false

        for size in targetSizes {
            if let rep = renderBitmap(symbol: symbol, pixelSize: size) {
                image.addRepresentation(rep)
                addedAny = true
            }
        }
        return addedAny ? image : nil
    }

    private static func renderBitmap(symbol: String, pixelSize: Int) -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelSize,
            pixelsHigh: pixelSize,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

        let rect = NSRect(x: 0, y: 0, width: pixelSize, height: pixelSize)
        NSColor.clear.set()
        rect.fill()

        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.18)
        shadow.shadowBlurRadius = CGFloat(pixelSize) * 0.04
        shadow.shadowOffset = NSSize(width: 0, height: -CGFloat(pixelSize) * 0.015)

        let fontSize = CGFloat(pixelSize) * 0.78
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize),
            .shadow: shadow
        ]
        let str = NSAttributedString(string: symbol, attributes: attrs)
        let strSize = str.size()
        let origin = NSPoint(
            x: (CGFloat(pixelSize) - strSize.width) / 2.0,
            y: (CGFloat(pixelSize) - strSize.height) / 2.0 - CGFloat(pixelSize) * 0.02
        )
        str.draw(at: origin)
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    @MainActor
    @discardableResult
    static func applyIcon(symbol: String) -> Bool {
        guard let image = renderTransparentIcon(symbol: symbol, pixelSize: 512) else {
            return false
        }
        NSApplication.shared.applicationIconImage = image
        NSApplication.shared.dockTile.display()

        let bundleURL = Bundle.main.bundleURL
        guard bundleURL.pathExtension == "app" else {
            return true
        }
        let applied = NSWorkspace.shared.setIcon(image, forFile: bundleURL.path, options: [])
        if applied {
            NSWorkspace.shared.noteFileSystemChanged(bundleURL.path)
        }
        return applied
    }
}
