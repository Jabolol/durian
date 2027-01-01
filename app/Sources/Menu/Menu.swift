import Settings
import SwiftUI

@objc(DurianMenu)
public final class Menu: NSObject {
    private let title: String
    private let file: URL
    private let navigation: Navigation
    private let history = History()
    private var panel: NSView?

    @objc(initWithTitle:file:resume:)
    public init(title: String, file: String, resume: @escaping () -> Void) {
        self.title = title
        self.file = URL(filePath: file)
        navigation = Navigation(resume: resume)
    }

    @objc(addRate:slowest:shaders:system:graphics:core:compiler:)
    public func add(
        rate: Double, slowest: Double, shaders: Double,
        system: Double, graphics: Double, core: Double, compiler: Double
    ) {
        history.add(
            Reading(
                rate: rate, slowest: slowest, shaders: shaders,
                system: system, graphics: graphics, core: core, compiler: compiler))
    }

    @objc(openIn:stored:)
    public func open(in view: NSView, stored: Double) {
        let panel = NSHostingView(
            rootView: Pause(
                title: title, stored: stored, history: history,
                configuration: Configuration(file: file), navigation: navigation))
        panel.frame = view.bounds
        panel.autoresizingMask = [.width, .height]
        panel.sizingOptions = []
        view.addSubview(panel)
        view.window?.makeFirstResponder(panel)
        self.panel = panel
        navigation.open()
    }

    @objc public func close() {
        navigation.close()
        panel?.removeFromSuperview()
        panel = nil
    }
}
