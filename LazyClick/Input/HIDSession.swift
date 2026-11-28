import Foundation
import IOKit
import IOKit.hid
import LazyClickCore
import os

struct HIDStatus: Equatable {
    var connection: AppModel.ConnectionState
    var seized: Bool
    var inputMonitoringGranted: Bool
    var productID: Int? = nil
}

@MainActor
final class HIDSession {
    var onEvent: ((RemoteEvent) -> Void)?
    var onStatus: ((HIDStatus) -> Void)?
    var onUnknown: ((String) -> Void)?

    private let log = Logger(subsystem: "com.kxq.LazyClick", category: "hid")
    private var manager: IOHIDManager?
    private var devices: [UnsafeMutableRawPointer: IOHIDDevice] = [:]
    private var edges = ButtonEdgeTracker()
    private var loggedUnknown: Set<HIDUsage> = []
    private var productName = "Siri Remote"
    private var productID: Int?
    private var seizedAny = false

    func start() {
        guard manager == nil else { return }
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = manager

        let matching: [[String: Any]] = [0x01, 0x07, 0x09, 0x0C, 0x0D, 0x0B, 0xFF00].map { page in
            [
                kIOHIDVendorIDKey: RemoteIdentity.appleVendorID,
                kIOHIDPrimaryUsagePageKey: page,
            ]
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, matching as CFArray)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, hidDeviceAdded, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, hidDeviceRemoved, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)

        let opened = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        guard opened == kIOReturnSuccess else {
            log.error("IOHIDManagerOpen failed \(opened)")
            onStatus?(HIDStatus(connection: .permissionNeeded, seized: false, inputMonitoringGranted: false))
            return
        }
        onStatus?(HIDStatus(connection: .searching, seized: false, inputMonitoringGranted: true))
        if let current = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> {
            for device in current { open(device) }
        }
    }

    func restart() {
        log.info("reopening remote after wake")
        stop()
        start()
    }

    func stop() {
        for device in devices.values {
            IOHIDDeviceRegisterInputValueCallback(device, nil, nil)
            IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        devices.removeAll()
        if let manager {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        manager = nil
        seizedAny = false
        productID = nil
        edges.reset()
    }

    fileprivate nonisolated func added(_ device: IOHIDDevice) {
        nonisolated(unsafe) let device = device
        MainActor.assumeIsolated { self.open(device) }
    }

    fileprivate nonisolated func removed(_ device: IOHIDDevice) {
        nonisolated(unsafe) let device = device
        MainActor.assumeIsolated { self.close(device) }
    }

    fileprivate nonisolated func received(_ value: IOHIDValue) {
        nonisolated(unsafe) let value = value
        MainActor.assumeIsolated { self.ingest(value) }
    }

    private func open(_ device: IOHIDDevice) {
        let vendor = IOHIDDeviceGetProperty(device, kIOHIDVendorIDKey as CFString) as? Int ?? -1
        let product = IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int ?? -1
        let name = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? ""
        guard RemoteIdentity.matches(vendorID: vendor, productID: product, productName: name) else { return }

        let key = Unmanaged.passUnretained(device).toOpaque()
        guard devices[key] == nil else { return }

        let page = IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? Int ?? -1
        let wantsSeize = page != 0x20
        var seized = false
        var result = IOHIDDeviceOpen(
            device, IOOptionBits(wantsSeize ? kIOHIDOptionsTypeSeizeDevice : kIOHIDOptionsTypeNone))
        if result == kIOReturnSuccess {
            seized = wantsSeize
        } else if wantsSeize {
            result = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        guard result == kIOReturnSuccess else {
            log.error("IOHIDDeviceOpen failed \(result) page \(page)")
            return
        }

        IOHIDDeviceRegisterInputValueCallback(device, hidValueReceived, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        devices[key] = device
        productID = product
        if seized { seizedAny = true }
        if !name.isEmpty { productName = name }
        log.info("opened remote product \(product) page \(page) seized \(seized)")
        publish()
    }

    private func close(_ device: IOHIDDevice) {
        let key = Unmanaged.passUnretained(device).toOpaque()
        guard devices.removeValue(forKey: key) != nil else { return }
        IOHIDDeviceRegisterInputValueCallback(device, nil, nil)
        IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        if devices.isEmpty {
            seizedAny = false
            productID = nil
            edges.reset()
        }
        publish()
    }

    private func publish() {
        let connection: AppModel.ConnectionState = devices.isEmpty ? .searching : .connected(name: productName)
        onStatus?(
            HIDStatus(
                connection: connection,
                seized: seizedAny,
                inputMonitoringGranted: true,
                productID: productID
            ))
    }

    private func ingest(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        let page = IOHIDElementGetUsagePage(element)
        let usage = IOHIDElementGetUsage(element)
        let intValue = IOHIDValueGetIntegerValue(value)
        let hid = HIDUsage(page: page, usage: usage)
        guard let control = HIDUsageMap.control(for: hid) else {
            if intValue != 0, loggedUnknown.insert(hid).inserted {
                let line = String(format: "未识别 %04X:%04X = %d", page, usage, intValue)
                log.info("\(line, privacy: .public)")
                onUnknown?(line)
            }
            return
        }
        guard let phase = edges.edge(control: control, pressed: intValue != 0) else { return }
        onEvent?(RemoteEvent(control: control, phase: phase))
    }
}

nonisolated private func hidDeviceAdded(
    context: UnsafeMutableRawPointer?, result: IOReturn, sender: UnsafeMutableRawPointer?, device: IOHIDDevice
) {
    guard let context else { return }
    Unmanaged<HIDSession>.fromOpaque(context).takeUnretainedValue().added(device)
}

nonisolated private func hidDeviceRemoved(
    context: UnsafeMutableRawPointer?, result: IOReturn, sender: UnsafeMutableRawPointer?, device: IOHIDDevice
) {
    guard let context else { return }
    Unmanaged<HIDSession>.fromOpaque(context).takeUnretainedValue().removed(device)
}

nonisolated private func hidValueReceived(
    context: UnsafeMutableRawPointer?, result: IOReturn, sender: UnsafeMutableRawPointer?, value: IOHIDValue
) {
    guard let context else { return }
    Unmanaged<HIDSession>.fromOpaque(context).takeUnretainedValue().received(value)
}
