import Cocoa

protocol PanelProtocol: AnyObject {
    var panelID: String { get }
    var panelWindow: NSWindow? { get }
    var isPanelVisible: Bool { get }
    var closesOnResignKey: Bool { get }
    /// App to focus after paste or close; nil means utility keeps focus.
    var restoreTargetApplication: NSRunningApplication? { get }

    func showPanel(context: [String: Any]?)
    func closePanel()
    func handleKeyEvent(_ event: NSEvent) -> Bool
}

extension PanelProtocol {
    var closesOnResignKey: Bool {
        true
    }

    var restoreTargetApplication: NSRunningApplication? {
        nil
    }

    func handleKeyEvent(_: NSEvent) -> Bool {
        false
    }
}
