import CoreBluetooth
import Foundation
import Observation

/// Finds other phones running Symbiotic close by over Bluetooth Low Energy, with no internet and no server.
/// Each phone advertises one service with two characteristics: a profile anyone nearby can read (the creature's
/// name and looks, nothing else) and an inbox they can write short notes to (visit, egg ask, egg yes, no).
/// Both phones scan and connect to each other, so either one can write to the other's inbox.
/// It runs only while she has Find nearby friends on and the app is open.
@MainActor
@Observable
final class Nearby: NSObject {
    /// What a nearby phone shows about its creature. Everything read from another phone is clamped before use.
    struct Profile: Codable, Equatable {
        var t: String            // the phone's random token
        var n: String            // creature name
        var h: [Double]          // three hues
        var p: Int = 0           // pattern id (engine)
        var sh: String = "blob"  // shape
        var s: Double = 1        // size
        var pl: Double = 0       // plump
        var f: [Double] = []     // ears, tuft, antenna, tail
        var a: Double = 1        // pattern amount
        var st: Int = 3          // growth stage
        var v: Int = 1

        init(t: String, n: String, h: [Double], p: Int = 0, sh: String = "blob", s: Double = 1, pl: Double = 0,
             f: [Double] = [], a: Double = 1, st: Int = 3) {
            self.t = t; self.n = n; self.h = h; self.p = p; self.sh = sh; self.s = s; self.pl = pl; self.f = f
            self.a = a; self.st = st
        }

        /// Tolerant: a phone on another build may leave fields out.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            t = try c.decode(String.self, forKey: .t)
            n = try c.decodeIfPresent(String.self, forKey: .n) ?? ""
            h = try c.decodeIfPresent([Double].self, forKey: .h) ?? []
            p = try c.decodeIfPresent(Int.self, forKey: .p) ?? 0
            sh = try c.decodeIfPresent(String.self, forKey: .sh) ?? "blob"
            s = try c.decodeIfPresent(Double.self, forKey: .s) ?? 1
            pl = try c.decodeIfPresent(Double.self, forKey: .pl) ?? 0
            f = try c.decodeIfPresent([Double].self, forKey: .f) ?? []
            a = try c.decodeIfPresent(Double.self, forKey: .a) ?? 1
            st = try c.decodeIfPresent(Int.self, forKey: .st) ?? 3
            v = try c.decodeIfPresent(Int.self, forKey: .v) ?? 1
        }

        var name: String {
            let clean = String(n.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.prefix(24))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return clean.isEmpty ? "A friend" : clean
        }

        func hue(_ i: Int) -> Double {
            guard i < h.count, h[i].isFinite else { return 200 }
            var v = h[i].truncatingRemainder(dividingBy: 360)
            if v < 0 { v += 360 }
            return v
        }

        func trait(_ i: Int) -> Double {
            guard i < f.count, f[i].isFinite else { return 0 }
            return min(max(f[i], 0), 1)
        }

        var size: Double { s.isFinite ? min(max(s, 0.6), 1.15) : 1 }
        var plump: Double { pl.isFinite ? min(max(pl, 0), 1) : 0 }
        var amount: Double { a.isFinite ? min(max(a, 0), 1) : 1 }
        var pattern: Int32 { Int32(min(max(p, 0), 4)) }
        var stage: Int { min(max(st, 0), 3) }

        var genes: Genes {
            let patterns: [PatternType] = [.plain, .spots, .stripes, .clouds, .hearts]
            return Genes(hue: hue(0), hue2: hue(1), hue3: hue(2), pattern: patterns[Int(pattern)].rawValue,
                         shape: (ShapeType(rawValue: sh) ?? .blob).rawValue)
        }
    }

    /// A short note written to another phone's inbox.
    struct Note: Codable {
        enum Kind: String, Codable { case visit, eggAsk = "egg?", eggYes = "egg!", no, bye }
        var k: Kind
        var f: String // sender's token
    }

    struct Friend: Identifiable, Equatable {
        var id: String { profile.t }
        var profile: Profile
        var seen: Date
    }

    struct EggAsk: Equatable {
        let token: String
        let name: String
    }

    static let service = CBUUID(string: "6E6B7A10-58C3-4B7E-9D4B-2F7A5C1D9E01")
    static let profileID = CBUUID(string: "6E6B7A11-58C3-4B7E-9D4B-2F7A5C1D9E01")
    static let inboxID = CBUUID(string: "6E6B7A12-58C3-4B7E-9D4B-2F7A5C1D9E01")

    private(set) var friends: [Friend] = []
    private(set) var isRunning = false
    private(set) var status = "Off"
    var eggAsk: EggAsk?

    /// Called on the main thread for every note that arrives, with the sender if we know them.
    @ObservationIgnored var onNote: ((Note, Friend?) -> Void)?
    /// Called when the friends list changes (someone came or went).
    @ObservationIgnored var onFriendsChanged: (() -> Void)?

    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var peripheralManager: CBPeripheralManager?
    @ObservationIgnored private var profileData = Data()
    @ObservationIgnored private var token = ""
    @ObservationIgnored private var serviceAdded = false
    @ObservationIgnored private var peers: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var inboxes: [UUID: CBCharacteristic] = [:]
    @ObservationIgnored private var profileChars: [UUID: CBCharacteristic] = [:]
    @ObservationIgnored private var tokens: [UUID: String] = [:]
    @ObservationIgnored private var refresh: Timer?

    func start(token: String, profile: Profile) {
        self.token = token
        update(profile: profile)
        guard !isRunning else { return }
        isRunning = true
        status = "Looking for friends nearby..."
        central = CBCentralManager(delegate: self, queue: nil)
        peripheralManager = CBPeripheralManager(delegate: self, queue: nil)
        refresh = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshPeers() }
        }
    }

    func stop() {
        guard isRunning else { return }
        for id in peers.keys {
            if let peer = peers[id], let inbox = inboxes[id], peer.state == .connected,
               let data = try? JSONEncoder().encode(Note(k: .bye, f: token)) {
                peer.writeValue(data, for: inbox, type: .withoutResponse)
            }
        }
        refresh?.invalidate()
        refresh = nil
        central?.stopScan()
        for peer in peers.values { central?.cancelPeripheralConnection(peer) }
        peripheralManager?.stopAdvertising()
        peripheralManager?.removeAllServices()
        central = nil
        peripheralManager = nil
        serviceAdded = false
        peers = [:]
        inboxes = [:]
        profileChars = [:]
        tokens = [:]
        friends = []
        eggAsk = nil
        isRunning = false
        status = "Off"
        onFriendsChanged?()
    }

    func update(profile: Profile) {
        var p = profile
        p.t = token
        if let data = try? JSONEncoder().encode(p) { profileData = data }
    }

    func friend(_ token: String) -> Friend? { friends.first { $0.id == token } }

    /// Writes a note to a nearby friend's inbox. False when that phone isn't connected right now.
    @discardableResult
    func send(_ kind: Note.Kind, to friendToken: String) -> Bool {
        guard let id = tokens.first(where: { $0.value == friendToken })?.key,
              let peer = peers[id], let inbox = inboxes[id], peer.state == .connected,
              let data = try? JSONEncoder().encode(Note(k: kind, f: token)) else { return false }
        peer.writeValue(data, for: inbox, type: .withResponse)
        return true
    }

    // MARK: - Internals

    private func startScanning() {
        guard let central, central.state == .poweredOn else { return }
        central.scanForPeripherals(withServices: [Nearby.service], options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    private func refreshPeers() {
        // Re-read profiles so looks and names stay current, forget phones that went quiet, keep scanning.
        for (id, peer) in peers where peer.state == .connected {
            if let char = profileChars[id] { peer.readValue(for: char) }
        }
        let cutoff = Date.now.addingTimeInterval(-60)
        let before = friends.count
        friends.removeAll { $0.seen < cutoff }
        if friends.count != before { onFriendsChanged?() }
        central?.stopScan()
        startScanning()
    }

    private func forget(_ id: UUID) {
        let gone = tokens[id]
        peers[id] = nil
        inboxes[id] = nil
        profileChars[id] = nil
        tokens[id] = nil
        if let gone, !tokens.values.contains(gone) {
            friends.removeAll { $0.id == gone }
            if eggAsk?.token == gone { eggAsk = nil }
            onFriendsChanged?()
        }
    }

    private func gotProfile(_ data: Data, from id: UUID) {
        guard data.count < 2048, let profile = try? JSONDecoder().decode(Profile.self, from: data),
              !profile.t.isEmpty, profile.t.count <= 64, profile.t != token else { return }
        tokens[id] = profile.t
        if let i = friends.firstIndex(where: { $0.id == profile.t }) {
            friends[i].profile = profile
            friends[i].seen = .now
        } else {
            friends.append(Friend(profile: profile, seen: .now))
            onFriendsChanged?()
        }
    }

    private func gotNote(_ data: Data) {
        guard data.count < 512, let note = try? JSONDecoder().decode(Note.self, from: data), note.f != token else { return }
        let sender = friend(note.f)
        if note.k == .bye {
            friends.removeAll { $0.id == note.f }
            if eggAsk?.token == note.f { eggAsk = nil }
            onFriendsChanged?()
        }
        onNote?(note, sender)
    }

    private func powerStatus(_ state: CBManagerState) {
        switch state {
        case .poweredOn: status = friends.isEmpty ? "Looking for friends nearby..." : "Friends nearby"
        case .poweredOff: status = "Bluetooth is off. Turn it on in Control Center."
        case .unauthorized: status = "Symbiotic isn't allowed to use Bluetooth. Turn it on in Settings > Symbiotic."
        case .unsupported: status = "This device can't use Bluetooth Low Energy."
        default: status = "Starting Bluetooth..."
        }
    }
}

// MARK: - Scanning and reading other phones

extension Nearby: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        MainActor.assumeIsolated {
            powerStatus(state)
            if state == .poweredOn { startScanning() }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        MainActor.assumeIsolated {
            guard isRunning, peers[peripheral.identifier] == nil, peers.count < 8 else { return }
            peers[peripheral.identifier] = peripheral
            peripheral.delegate = self
            central.connect(peripheral, options: nil)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            peripheral.discoverServices([Nearby.service])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { forget(peripheral.identifier) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            forget(peripheral.identifier)
            // scanning reports each phone once, so start over to find it again if it is still close
            central.stopScan()
            startScanning()
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            guard let service = peripheral.services?.first(where: { $0.uuid == Nearby.service }) else {
                central?.cancelPeripheralConnection(peripheral)
                return
            }
            peripheral.discoverCharacteristics([Nearby.profileID, Nearby.inboxID], for: service)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            for char in service.characteristics ?? [] {
                if char.uuid == Nearby.profileID {
                    profileChars[peripheral.identifier] = char
                    peripheral.readValue(for: char)
                } else if char.uuid == Nearby.inboxID {
                    inboxes[peripheral.identifier] = char
                }
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, characteristic.uuid == Nearby.profileID, let data = characteristic.value else { return }
        MainActor.assumeIsolated {
            gotProfile(data, from: peripheral.identifier)
            if central?.state == .poweredOn { powerStatus(.poweredOn) }
        }
    }
}

// MARK: - Being found: the profile and the inbox

extension Nearby: CBPeripheralManagerDelegate {
    nonisolated func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        let state = peripheral.state
        MainActor.assumeIsolated {
            guard state == .poweredOn, !serviceAdded else { return }
            let profile = CBMutableCharacteristic(type: Nearby.profileID, properties: [.read], value: nil, permissions: [.readable])
            let inbox = CBMutableCharacteristic(type: Nearby.inboxID, properties: [.write, .writeWithoutResponse],
                                                value: nil, permissions: [.writeable])
            let service = CBMutableService(type: Nearby.service, primary: true)
            service.characteristics = [profile, inbox]
            peripheral.add(service)
            serviceAdded = true
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        guard error == nil else { return }
        MainActor.assumeIsolated {
            guard isRunning else { return }
            peripheral.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [Nearby.service]])
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        MainActor.assumeIsolated {
            guard request.characteristic.uuid == Nearby.profileID else {
                peripheral.respond(to: request, withResult: .requestNotSupported)
                return
            }
            guard request.offset <= profileData.count else {
                peripheral.respond(to: request, withResult: .invalidOffset)
                return
            }
            request.value = profileData.subdata(in: request.offset..<profileData.count)
            peripheral.respond(to: request, withResult: .success)
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        MainActor.assumeIsolated {
            var data = Data()
            for request in requests where request.characteristic.uuid == Nearby.inboxID {
                if let value = request.value { data.append(value) }
            }
            if let first = requests.first {
                peripheral.respond(to: first, withResult: .success)
            }
            if !data.isEmpty { gotNote(data) }
        }
    }
}
