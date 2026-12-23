import Foundation
import AppKit
import ApplicationServices
import VisorKit

/// Optional macOS Accessibility scanner so Visor's reticle can magnetically snap
/// to real buttons, links, inputs, and cards across ANY app on screen when trusted.
final class AccessibilitySnapper: @unchecked Sendable {
    private let interactiveRoles: Set<String> = [
        kAXButtonRole as String,
        "AXLink",
        kAXTextFieldRole as String,
        kAXTextAreaRole as String,
        kAXCheckBoxRole as String,
        kAXRadioButtonRole as String,
        kAXTabGroupRole as String,
        kAXPopUpButtonRole as String
    ]

    private var cachedElements: [String: AXUIElement] = [:]

    var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Triggers a real macOS Accessibility press on the locked element (only called when System Actions enabled).
    func performPress(targetId: String) -> Bool {
        guard isTrusted, let element = cachedElements[targetId] else { return false }
        let err = AXUIElementPerformAction(element, kAXPressAction as CFString)
        return err == .success
    }

    /// Scans visible interactive elements in the frontmost application window.
    /// Returns coordinates in top-left global screen space matching Visor's HUD.
    func scanFrontmostAppTargets(maxCount: Int = 28) -> [SemanticTarget] {
        guard isTrusted,
              let frontApp = NSWorkspace.shared.frontmostApplication,
              frontApp.bundleIdentifier != Bundle.main.bundleIdentifier else {
            cachedElements.removeAll()
            return []
        }

        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)
        var focusedWindowValue: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedWindowValue)
        guard err == .success, let windowElement = focusedWindowValue else {
            cachedElements.removeAll()
            return []
        }

        var results: [SemanticTarget] = []
        var newMap: [String: AXUIElement] = [:]
        let screenBounds = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        var visited = 0
        walk(element: windowElement as! AXUIElement, depth: 0, maxDepth: 6, screenBounds: screenBounds, visited: &visited, results: &results, elementMap: &newMap, maxCount: maxCount)
        cachedElements = newMap
        return results
    }

    private func walk(
        element: AXUIElement,
        depth: Int,
        maxDepth: Int,
        screenBounds: CGRect,
        visited: inout Int,
        results: inout [SemanticTarget],
        elementMap: inout [String: AXUIElement],
        maxCount: Int
    ) {
        if depth > maxDepth || results.count >= maxCount || visited > 260 { return }
        visited += 1

        if let role = copyString(element, kAXRoleAttribute), interactiveRoles.contains(role),
           let rect = copyFrame(element),
           rect.width >= 36, rect.height >= 20,
           rect.width <= screenBounds.width * 0.85,
           rect.height <= screenBounds.height * 0.65,
           screenBounds.intersects(rect) {
            let label = copyString(element, kAXTitleAttribute)
                ?? copyString(element, kAXDescriptionAttribute)
                ?? role.replacingOccurrences(of: "AX", with: "")
            let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanLabel.isEmpty {
                let id = "ax-\(results.count)-\(Int(rect.minX))-\(Int(rect.minY))"
                elementMap[id] = element
                results.append(SemanticTarget(
                    id: id,
                    title: String(cleanLabel.prefix(28)),
                    subtitle: role.replacingOccurrences(of: "AX", with: ""),
                    kind: "ax",
                    destructive: cleanLabel.lowercased().contains("delete") || cleanLabel.lowercased().contains("remove"),
                    bounds: SerializableRect(rect),
                    source: "accessibility"
                ))
            }
        }

        var childrenValue: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenValue)
        guard err == .success, let children = childrenValue as? [AXUIElement] else { return }

        for child in children.prefix(40) {
            walk(element: child, depth: depth + 1, maxDepth: maxDepth, screenBounds: screenBounds, visited: &visited, results: &results, elementMap: &elementMap, maxCount: maxCount)
            if results.count >= maxCount || visited > 260 { break }
        }
    }

    private func copyString(_ element: AXUIElement, _ attr: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private func copyFrame(_ element: AXUIElement) -> CGRect? {
        var posVal: CFTypeRef?
        var sizeVal: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posVal) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeVal) == .success,
              let posVal, let sizeVal else {
            return nil
        }
        var point = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(posVal as! AXValue, .cgPoint, &point)
        AXValueGetValue(sizeVal as! AXValue, .cgSize, &size)
        return CGRect(origin: point, size: size)
    }
}
