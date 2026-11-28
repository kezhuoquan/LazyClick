@preconcurrency import CoreBluetooth
import Foundation
import os

/// Reads the public BLE Battery Service for the system-connected remote matched
/// by HID. It never scans or unpairs the system-owned HID peripheral.
@MainActor
final class RemoteBattery: NSObject {
    var onLevel: ((Int?) -> Void)?

    private let log = Logger(subsystem: "com.kxq.LazyClick", category: "battery")
    private let serviceID = CBUUID(string: "180F")
    private let levelID = CBUUID(string: "2A19")
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var levelCharacteristic: CBCharacteristic?
    private var remoteName: String?
    private var running = false
    private var lastLevel: Int?
    private var refreshTimer: Timer?

    func start() {
        guard !running else { return }
        running = true
        central = CBCentralManager(
            delegate: self,
            queue: nil,
            options: [CBCentralManagerOptionShowPowerAlertKey: false]
        )
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1_800, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func stop() {
        running = false
        refreshTimer?.invalidate()
        refreshTimer = nil
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        peripheral = nil
        levelCharacteristic = nil
        central = nil
        remoteName = nil
        publish(nil)
    }

    func setRemoteName(_ name: String?) {
        guard remoteName != name else { return }
        remoteName = name
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        peripheral = nil
        levelCharacteristic = nil
        publish(nil)
        refresh()
    }

    private func refresh() {
        guard running, remoteName != nil, let central, central.state == .poweredOn else { return }
        if let peripheral {
            switch peripheral.state {
            case .connected:
                readBattery()
                return
            case .connecting:
                return
            default:
                break
            }
        }
        guard let remoteName,
            let match = central.retrieveConnectedPeripherals(withServices: [serviceID])
                .first(where: { $0.name == remoteName })
        else {
            publish(nil)
            return
        }
        if peripheral !== match {
            peripheral = match
            levelCharacteristic = nil
            publish(nil)
        }
        match.delegate = self
        central.connect(match)
    }

    private func readBattery() {
        guard let peripheral else { return }
        if let levelCharacteristic {
            peripheral.readValue(for: levelCharacteristic)
        } else if let service = peripheral.services?.first(where: { $0.uuid == serviceID }) {
            peripheral.discoverCharacteristics([levelID], for: service)
        } else {
            peripheral.discoverServices([serviceID])
        }
    }

    private func publish(_ level: Int?) {
        guard lastLevel != level else { return }
        lastLevel = level
        if let level { log.info("remote battery \(level)%") }
        onLevel?(level)
    }

    private func stateChanged(_ central: CBCentralManager) {
        guard central.state == .poweredOn else {
            publish(nil)
            return
        }
        refresh()
    }

    private func connected(_ connectedPeripheral: CBPeripheral) {
        guard connectedPeripheral === peripheral else { return }
        connectedPeripheral.discoverServices([serviceID])
    }

    private func disconnected(_ disconnectedPeripheral: CBPeripheral) {
        guard disconnectedPeripheral === peripheral else { return }
        peripheral = nil
        levelCharacteristic = nil
        publish(nil)
        scheduleReconnect()
    }

    private func connectFailed(_ failedPeripheral: CBPeripheral) {
        guard failedPeripheral === peripheral else { return }
        peripheral = nil
        levelCharacteristic = nil
        publish(nil)
        scheduleReconnect()
    }

    private func scheduleReconnect() {
        guard running, remoteName != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    private func discoveredServices(_ discoveredPeripheral: CBPeripheral, error: (any Error)?) {
        guard discoveredPeripheral === peripheral else { return }
        if let error {
            log.error("battery service discovery failed: \(error.localizedDescription, privacy: .private)")
            publish(nil)
            return
        }
        readBattery()
    }

    private func discoveredCharacteristics(_ service: CBService, error: (any Error)?) {
        guard service.uuid == serviceID else { return }
        if let error {
            log.error("battery characteristic discovery failed: \(error.localizedDescription, privacy: .private)")
            publish(nil)
            return
        }
        guard let characteristic = service.characteristics?.first(where: { $0.uuid == levelID }) else {
            publish(nil)
            return
        }
        levelCharacteristic = characteristic
        if characteristic.properties.contains(.notify) {
            peripheral?.setNotifyValue(true, for: characteristic)
        }
        peripheral?.readValue(for: characteristic)
    }

    private func updatedValue(_ characteristic: CBCharacteristic, error: (any Error)?) {
        guard characteristic.uuid == levelID else { return }
        if let error {
            log.error("battery read failed: \(error.localizedDescription, privacy: .private)")
            publish(nil)
            return
        }
        guard let level = characteristic.value?.first, level <= 100 else {
            publish(nil)
            return
        }
        publish(Int(level))
    }
}

extension RemoteBattery: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated { stateChanged(central) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated { connected(peripheral) }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: (any Error)?
    ) {
        MainActor.assumeIsolated { connectFailed(peripheral) }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: (any Error)?
    ) {
        MainActor.assumeIsolated { disconnected(peripheral) }
    }
}

extension RemoteBattery: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        MainActor.assumeIsolated { discoveredServices(peripheral, error: error) }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: (any Error)?
    ) {
        MainActor.assumeIsolated { discoveredCharacteristics(service, error: error) }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: (any Error)?
    ) {
        MainActor.assumeIsolated { updatedValue(characteristic, error: error) }
    }
}
