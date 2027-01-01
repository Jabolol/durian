import AppKit
import Carbon.HIToolbox

@Observable
final class Navigation {
    var showsSettings = false

    private let resume: () -> Void
    private var monitor: Any?

    init(resume: @escaping () -> Void) {
        self.resume = resume
    }

    func open() {
        showsSettings = false
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard Int(event.keyCode) == kVK_Escape, !event.isARepeat else { return event }
            self?.goBack()
            return nil
        }
    }

    func close() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
    }

    func goBack() {
        if showsSettings {
            showsSettings = false
        } else {
            resume()
        }
    }
}
