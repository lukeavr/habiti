import ObjectiveC
import SwiftUI
import UIKit

/// Makes the clock and the icons in the status bar white or black (BG-10).
///
/// Left alone, iOS takes the colour from one of the three main screens, which can be one that is off to the
/// side: after a visit to a Settings page the clock stayed black over a dark wallpaper on Habits. SwiftUI
/// has no way to set only this colour. UIKit asks the window's root view controller for it, which SwiftUI
/// makes, so that one controller gets its answer from here. Full-screen covers keep their own.
struct ClockColour: UIViewRepresentable {
    let isWhite: Bool

    func makeUIView(context: Context) -> ClockView {
        let view = ClockView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: ClockView, context: Context) {
        Self.style = isWhite ? .lightContent : .darkContent
        view.apply()
    }

    fileprivate static var style: UIStatusBarStyle = .default
    private static let prefix = "HabitiClock_"

    final class ClockView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        func apply() {
            guard let root = window?.rootViewController else { return }
            ClockColour.answer(for: root)
            UIView.animate(withDuration: 0.2) { root.setNeedsStatusBarAppearanceUpdate() }
        }
    }

    /// Gives this one controller a subclass of its own class, with the two answers about the status bar.
    private static func answer(for controller: UIViewController) {
        guard let current = object_getClass(controller) else { return }
        let name = NSStringFromClass(current)
        guard !name.hasPrefix(prefix) else { return }
        if let ready = objc_getClass(prefix + name) as? AnyClass {
            object_setClass(controller, ready)
            return
        }
        guard let subclass = objc_allocateClassPair(current, prefix + name, 0) else { return }
        let style: @convention(block) (AnyObject) -> Int = { _ in
            MainActor.assumeIsolated { ClockColour.style.rawValue }
        }
        let child: @convention(block) (AnyObject) -> AnyObject? = { _ in nil }
        class_addMethod(subclass, #selector(getter: UIViewController.preferredStatusBarStyle), imp_implementationWithBlock(style), "q@:")
        class_addMethod(subclass, #selector(getter: UIViewController.childForStatusBarStyle), imp_implementationWithBlock(child), "@@:")
        objc_registerClassPair(subclass)
        object_setClass(controller, subclass)
    }
}
