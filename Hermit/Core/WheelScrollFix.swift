#if targetEnvironment(macCatalyst)
import ObjectiveC
import UIKit

/// Keeps a mouse wheel from closing the Mac app. On macOS 27 a wheel's scroll arrives without its distance before
/// acceleration, and UIKit raises an error when a gesture asks for it. The Mac swallows that error, but UIKit is left
/// thinking it's still handling the scroll, and after a few it stops the app. This answers with the distance the
/// scroll does have.
enum WheelScrollFix {
    /// Does nothing if a later macOS no longer has these methods in this shape.
    @MainActor static func install() {
        guard !installed, let event = NSClassFromString("UIScrollEvent") else { return }
        let rawName = NSSelectorFromString("nonAcceleratedDelta"), usualName = NSSelectorFromString("acceleratedDelta")
        guard let raw = class_getInstanceMethod(event, rawName), let usual = class_getInstanceMethod(event, usualName),
              givesVector(raw), givesVector(usual) else { return }
        installed = true

        typealias Distance = @convention(c) (AnyObject, Selector) -> CGVector
        let original = unsafeBitCast(method_getImplementation(raw), to: Distance.self)
        let accelerated = unsafeBitCast(method_getImplementation(usual), to: Distance.self)
        let answer: @convention(block) (AnyObject) -> CGVector = { scroll in
            let distance = original(scroll, rawName)
            return distance.dx.isNaN || distance.dy.isNaN ? accelerated(scroll, usualName) : distance
        }
        method_setImplementation(raw, imp_implementationWithBlock(answer))
    }

    @MainActor private static var installed = false

    private static func givesVector(_ method: Method) -> Bool {
        guard let types = method_getTypeEncoding(method) else { return false }
        return String(cString: types).hasPrefix("{CGVector=dd}")
    }
}
#endif
