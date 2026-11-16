import SwiftUI
import HarborDesign

/// The iPhone's color names, forwarded to the shared Ember palette so Mac and iPhone cannot drift apart.
enum Brand {
    static let bg = HarborColor.canvas
    static let panel = HarborColor.surface
    static let panel2 = HarborColor.surfaceRaised
    static let line = HarborColor.line
    static let fg = HarborColor.text
    static let mute = HarborColor.textSecondary
    static let accent = HarborColor.accent
    static let accentText = HarborColor.accentText
    static let onAccent = HarborColor.onAccent
    static let waiting = HarborColor.waiting
    static let tasks = HarborColor.tasks
    static let pr = HarborColor.pr
    static let ci = HarborColor.ci
    static let dirty = HarborColor.dirty
}
