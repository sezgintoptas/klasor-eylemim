import Foundation

final class FolderWatcher {
    private var fileDescriptor: CInt = -1
    private var source: DispatchSourceFileSystemObject?
    private var debounceWorkItem: DispatchWorkItem?
    private var suppressUntil: Date = .distantPast
    private let queue = DispatchQueue(label: "com.sezgintoptas.klasoreylemim.watcher", qos: .utility)
    private let onChange: () -> Void

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
    }

    deinit {
        stop()
    }

    func start(watching url: URL) {
        stop()
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        fileDescriptor = fd

        let dispatchSource = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename],
            queue: queue
        )
        dispatchSource.setEventHandler { [weak self] in
            self?.scheduleCallback()
        }
        dispatchSource.setCancelHandler { [weak self] in
            guard let self, self.fileDescriptor >= 0 else { return }
            close(self.fileDescriptor)
            self.fileDescriptor = -1
        }
        source = dispatchSource
        dispatchSource.resume()
    }

    func stop() {
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        if let source {
            source.cancel()
            self.source = nil
        } else if fileDescriptor >= 0 {
            close(fileDescriptor)
            fileDescriptor = -1
        }
    }

    func suppressEvents(for seconds: TimeInterval) {
        queue.async { [weak self] in
            guard let self else { return }
            self.debounceWorkItem?.cancel()
            self.debounceWorkItem = nil
            self.suppressUntil = Date().addingTimeInterval(seconds)
        }
    }

    private func scheduleCallback() {
        if Date() < suppressUntil {
            return
        }
        debounceWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self, Date() >= self.suppressUntil else { return }
            self.onChange()
        }
        debounceWorkItem = workItem
        queue.asyncAfter(deadline: .now() + 2.0, execute: workItem)
    }
}
