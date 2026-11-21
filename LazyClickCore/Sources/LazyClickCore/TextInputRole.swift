import Foundation

/// Accessibility roles whose focused value is edited as text.
public enum TextInputRole {
    private static let editingRoles: Set<String> = [
        "AXTextField",
        "AXTextArea",
        "AXComboBox",
        "AXSearchField",
    ]

    public static func accepts(_ role: String?) -> Bool {
        guard let role else { return false }
        return editingRoles.contains(role)
    }
}
