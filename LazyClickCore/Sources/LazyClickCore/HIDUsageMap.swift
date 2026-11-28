public struct HIDUsage: Hashable, Sendable {
    public var page: UInt32
    public var usage: UInt32

    public init(page: UInt32, usage: UInt32) {
        self.page = page
        self.usage = usage
    }
}

public enum HIDUsageMap {
    /// Maps a HID element to a physical control.
    ///
    /// Click-ring directions are the standard consumer menu directions
    /// (0x42–0x45). Keyboard arrows are accepted too, because some interfaces
    /// mirror the ring as a keyboard. Vendor-page usages other than the known
    /// Siri alternatives are left unmapped so battery and telemetry reports
    /// cannot fire a button.
    public static func control(for usage: HIDUsage) -> RemoteControl? {
        switch (usage.page, usage.usage) {
        case (0x0C, 0x42), (0x07, 0x52): .ringUp
        case (0x0C, 0x43), (0x07, 0x51): .ringDown
        case (0x0C, 0x44), (0x07, 0x50): .ringLeft
        case (0x0C, 0x45), (0x07, 0x4F): .ringRight
        case (0x0C, 0x80), (0x0C, 0x41), (0x09, 0x01): .center
        case (0x0C, 0x04), (0xFF00, 0x01), (0xFF00, 0x02), (0xFF00, 0x03), (0x0B, 0x21), (0x0B, 0x2F): .siri
        case (0x0C, 0x224), (0x0C, 0x40), (0x01, 0x86), (0x01, 0x40): .back
        case (0x0C, 0x60), (0x0C, 0x223): .tv
        case (0x0C, 0xCD): .playPause
        case (0x0C, 0xE9): .volumeUp
        case (0x0C, 0xEA): .volumeDown
        case (0x0C, 0xE2), (0x0C, 0x20): .mute
        case (0x0C, 0x30), (0x07, 0x66): .power
        default: nil
        }
    }
}

public enum RemoteIdentity {
    public static let appleVendorID = 0x004C
    public static let knownProductIDs: Set<Int> = [
        0x0221, 0x0255, 0x0266, 0x0267, 0x0269,
        0x0C4E, 0x0C4F, 0x030D, 0x030E, 0x0315
    ]

    public static func matches(vendorID: Int, productID: Int, productName: String) -> Bool {
        guard vendorID == appleVendorID else { return false }
        if knownProductIDs.contains(productID) { return true }
        let name = productName.lowercased()
        return name.contains("remote") || name.contains("siri") || name.contains("apple tv")
    }

    /// Shown in the menu bar and settings. The HID product name can be the serial number, so it is never used here.
    public static func displayName(productID: Int?) -> String {
        productID == 0x0315 ? "Siri Remote (A2854)" : "Siri Remote"
    }
}
