import SwiftUI
import AppKit
import Combine

/// Ícono en la barra de menú con el espacio libre y un panel con CPU, RAM y limpieza rápida.
@MainActor
final class MenuBarController: NSObject {
    private var item: NSStatusItem?
    private var popover: NSPopover?
    private var cancellable: AnyCancellable?

    func setVisible(_ visible: Bool) {
        if visible {
            if item == nil { create() }
        } else if let i = item {
            NSStatusBar.system.removeStatusItem(i)
            item = nil
            popover = nil
            cancellable = nil
        }
    }

    private func create() {
        let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = i.button {
            let image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "MacLimpio")
            image?.isTemplate = true
            button.image = image
            button.imagePosition = .imageLeading
            button.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
            button.target = self
            button.action = #selector(togglePopover(_:))
        }
        item = i

        let state = AppState.shared
        let p = NSPopover()
        p.behavior = .transient
        p.contentSize = NSSize(width: 330, height: 430)
        p.contentViewController = NSHostingController(
            rootView: MenuBarView(state: state, monitor: state.monitor, cleaner: state.cleaner, processes: state.processes)
        )
        popover = p

        cancellable = state.monitor.$disk
            .receive(on: DispatchQueue.main)
            .sink { [weak self] disk in
                self?.item?.button?.title = " " + Fmt.bytes(disk.available)
            }
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = item?.button, let p = popover else { return }
        if p.isShown {
            p.performClose(sender)
        } else {
            AppState.shared.monitor.update()
            Task { await AppState.shared.processes.refresh() }
            p.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            p.contentViewController?.view.window?.makeKey()
        }
    }
}
