import AppKit
import SwiftUI

struct NotificationBannerView: View {
    let icon: String
    let title: String
    let subtitle: String
    let bodyText: String
    let onOpenFolder: () -> Void
    let onClose: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(icon)
                .font(.system(size: 36))
                .frame(width: 44, height: 44)
                .shadow(color: Color.black.opacity(0.16), radius: 3, x: 0, y: 1.5)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)

                Text(subtitle)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.primary.opacity(0.82))
                    .lineLimit(1)

                Text(bodyText)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 4)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.secondary)
                    .frame(width: 20, height: 20)
                    .background(
                        Circle()
                            .fill(Color.primary.opacity(isHovering ? 0.12 : 0.06))
                    )
            }
            .buttonStyle(.plain)
            .opacity(isHovering ? 1.0 : 0.65)
            .accessibilityLabel("Bildirimi kapat")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 340, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.14), lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(0.18), radius: 14, x: 0, y: 6)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onTapGesture(perform: onOpenFolder)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
        .padding(16)
    }
}

@MainActor
final class NotificationPanelController {
    private var panel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?
    private var pendingOnDismiss: (() -> Void)?
    private var isClosing = false

    private let panelWidth: CGFloat = 372
    private let panelHeight: CGFloat = 112
    private let defaultDuration: TimeInterval = 4.0

    func show(
        icon: String,
        title: String,
        subtitle: String,
        body: String,
        folderURL: URL? = nil,
        duration: TimeInterval? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        pendingOnDismiss = onDismiss
        isClosing = false

        let view = NotificationBannerView(
            icon: icon,
            title: title,
            subtitle: subtitle,
            bodyText: body,
            onOpenFolder: { [weak self] in
                if let folderURL {
                    NSWorkspace.shared.open(folderURL)
                }
                self?.dismiss()
            },
            onClose: { [weak self] in
                self?.dismiss()
            }
        )

        let hostingView = NSHostingView(rootView: view)
        let targetPanel: NSPanel

        if let existing = panel {
            targetPanel = existing
            targetPanel.contentView = hostingView
        } else {
            let newPanel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight),
                styleMask: [.nonactivatingPanel, .borderless],
                backing: .buffered,
                defer: false
            )
            newPanel.isOpaque = false
            newPanel.backgroundColor = .clear
            newPanel.hasShadow = false
            newPanel.level = .statusBar
            newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            newPanel.isMovableByWindowBackground = false
            newPanel.hidesOnDeactivate = false
            newPanel.contentView = hostingView
            panel = newPanel
            targetPanel = newPanel
        }

        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize
        let size = NSSize(
            width: max(panelWidth, fittingSize.width),
            height: max(88, fittingSize.height)
        )

        let finalFrame = computeFrame(size: size)
        let startFrame = finalFrame.offsetBy(dx: 0, dy: 10)

        let alreadyVisible = targetPanel.isVisible
        if !alreadyVisible {
            targetPanel.setFrame(startFrame, display: false)
            targetPanel.alphaValue = 0.0
            targetPanel.orderFrontRegardless()
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            targetPanel.animator().setFrame(finalFrame, display: true)
            targetPanel.animator().alphaValue = 1.0
        }

        let workItem = DispatchWorkItem { [weak self] in
            self?.dismiss()
        }
        dismissWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + (duration ?? defaultDuration), execute: workItem)
    }

    func dismiss() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil

        guard let activePanel = panel, !isClosing else {
            if let callback = pendingOnDismiss {
                pendingOnDismiss = nil
                callback()
            }
            return
        }

        isClosing = true
        let callback = pendingOnDismiss
        pendingOnDismiss = nil
        let targetFrame = activePanel.frame.offsetBy(dx: 0, dy: 8)

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.20
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            activePanel.animator().setFrame(targetFrame, display: true)
            activePanel.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if self.isClosing {
                    activePanel.orderOut(nil)
                    self.isClosing = false
                }
                callback?()
            }
        })
    }

    private func computeFrame(size: NSSize) -> NSRect {
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouseLocation) }
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let visibleFrame = screen?.visibleFrame else {
            return NSRect(x: 20, y: 20, width: size.width, height: size.height)
        }

        let x = visibleFrame.maxX - size.width - 6
        let y = visibleFrame.maxY - size.height - 6
        return NSRect(x: x, y: y, width: size.width, height: size.height)
    }
}
