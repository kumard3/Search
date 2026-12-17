import AppKit

enum WheelSteps {
    /// A mouse's wheel turned up or down over the run of tabs across the top
    /// that holds more than it shows: it moves the run sideways, as Chrome's
    /// and Safari's do, rather than bringing another space (idea 1702). A
    /// scroll view that only goes sideways let an up-or-down wheel by, and
    /// a tab that opened past the right edge was out of a mouse's reach. A
    /// trackpad's strokes (with a phase) stay strokes; a wheel already sent
    /// sideways (Shift, a tilt wheel) goes to the run directly.
    static func sideways(dx: CGFloat, dy: CGFloat, phase: NSEvent.Phase, momentum: NSEvent.Phase,
                         sidebar: Bool, overflowing: Bool, overRun: Bool) -> Bool {
        !sidebar && overflowing && overRun && dy != 0 && abs(dy) > abs(dx)
            && phase.isEmpty && momentum.isEmpty
    }

    /// Points a notch of a notched wheel moves the run: about a fifth of a
    /// tab at its narrowest. A wheel smoothed into points moves it by them.
    static let notch: CGFloat = 24

    /// How far the run moves for a turn of the wheel, `dy` as sent: below
    /// zero, a wheel turned down, it moves on to the tabs past its right
    /// edge, as a page moves on down.
    static func runShift(dy: CGFloat, precise: Bool) -> CGFloat {
        -(precise ? dy : dy * notch)
    }

    /// Where the run's scroll view goes, `by` points along from `at`, held
    /// between its two ends.
    static func runOrigin(at: CGFloat, by: CGFloat, content: CGFloat, shown: CGFloat) -> CGFloat {
        min(max(0, at + by), max(0, content - shown))
    }
}
