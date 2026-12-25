import Foundation

/// What the ghost mode schedule remembers between its checks.
public struct AstraGhostScheduleState: Equatable {
    /// The schedule turned ghost mode on and has not put the settings back yet.
    public var applied: Bool
    /// The five ghost switches as they were before that. Nil also for a window opened by a build that did not keep them.
    public var savedFlags: [Bool]?

    public init(applied: Bool, savedFlags: [Bool]?) {
        self.applied = applied
        self.savedFlags = savedFlags
    }

    /// Acts when the window opens (every switch on) and when it closes or the schedule is turned off (the switches as
    /// they were before). Returns whether anything changed.
    public mutating func update(settings: inout AstraGramSettingsValues, isInWindow: Bool) -> Bool {
        let isOn = settings.ghostScheduleEnabled && isInWindow
        if isOn == self.applied {
            return false
        }
        if isOn {
            self.savedFlags = settings.astraGhostFlags
            settings.setGhostMode(true)
        } else {
            // Ghost mode turned off by hand together with the schedule (or by a settings reset) stays off.
            if settings.ghostScheduleEnabled || settings.isGhostModePartiallyEnabled {
                settings.astraGhostFlags = self.savedFlags ?? []
            }
            self.savedFlags = nil
        }
        self.applied = isOn
        return true
    }
}

extension AstraGramSettingsValues {
    /// The five switches of ghost mode; a missing value is off.
    var astraGhostFlags: [Bool] {
        get {
            return [self.hideOnlineStatus, self.hideReadReceipts, self.hideStoryViews, self.hideTyping, self.hideMessageContentsRead]
        }
        set {
            func flag(_ index: Int) -> Bool {
                return index < newValue.count && newValue[index]
            }
            self.hideOnlineStatus = flag(0)
            self.hideReadReceipts = flag(1)
            self.hideStoryViews = flag(2)
            self.hideTyping = flag(3)
            self.hideMessageContentsRead = flag(4)
        }
    }
}
