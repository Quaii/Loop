import Foundation
import os
import Vault

/// Where the phone was and since when. A day keeps the time zone it was lived in, so a trip doesn't move the nights from before it.
public struct Zones: Codable, Equatable, Sendable {
    public struct Stay: Codable, Equatable, Sendable { public var from: Int, zone: String; public init(from: Int, zone: String) { self.from = from; self.zone = zone } }
    /// Oldest first. The first one also stands for everything before it.
    public private(set) var stays: [Stay] = []
    public init(_ stays: [Stay] = []) { self.stays = stays }

    /// - Returns: whether the phone is in another zone than the last time.
    @discardableResult public mutating func note(_ zone: String, at now: Int) -> Bool {
        guard stays.last?.zone != zone else { return false }
        // The phone's own time was set back: what comes after now never was.
        stays.removeAll { $0.from >= now }
        if stays.last?.zone != zone { stays.append(Stay(from: now, zone: zone)) }
        return true
    }

    /// With the stays another phone noted before this one began to.
    public func after(_ earlier: Zones) -> Zones {
        guard let first = stays.first else { return earlier }
        return Zones((earlier.stays.filter { $0.from < first.from } + stays).reduce(into: []) { all, s in if all.last?.zone != s.zone { all.append(s) } })
    }
}

extension Health {
    private static let known = OSAllocatedUnfairLock<[(from: Int, zone: TimeZone)]>(initialState: [])

    /// From now on `offset` goes by these.
    static func use(_ z: Zones) { let all = z.stays.compactMap { s in TimeZone(identifier: s.zone).map { (from: s.from, zone: $0) } }; known.withLock { $0 = all } }

    /// How far the place the phone was at is ahead of UTC at a time.
    public static func offset(_ t: Int) -> Int {
        let zone = known.withLock { all in all.last { $0.from <= t }?.zone ?? all.first?.zone } ?? .current
        return zone.secondsFromGMT(for: Date(timeIntervalSince1970: Double(t)))
    }

    /// The same for the place the phone is at now.
    private static func here(_ t: Int) -> Int { TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: Double(t))) }

    /// A moment that shows, on a phone in its present zone, what the clock on the wall said when it happened.
    public static func shown(_ t: Int) -> Date {
        let wall = t + offset(t)
        return Date(timeIntervalSince1970: Double(wall - here(wall - here(t))))
    }

    /// The other way round: when the clock on the wall said this.
    public static func moment(_ shown: Date) -> Int {
        let s = Int(shown.timeIntervalSince1970), wall = s + here(s)
        return wall - offset(wall - offset(s))
    }

    /// When a day begins.
    static func begins(_ day: Int) -> Int { day * 86_400 - offset(day * 86_400) }

    /// Has to be told at the start and whenever the zone may have changed. The days around a change are calculated anew.
    public func note(zone: String = TimeZone.current.identifier, now: Int = Int(Date().timeIntervalSince1970)) throws {
        var z = zones ?? Self.read(Zones.self, folder, "zones") ?? Zones()
        let isFirst = z.stays.isEmpty
        if z.note(zone, at: now) {
            try write(z, "zones")
            Self.use(z); zones = z
            let d = Vault.day(now)
            if !isFirst { try mark([d - 1, d, d + 1]) }
        } else if zones == nil { Self.use(z); zones = z }
    }

    /// After a backup took the place of the settings.
    func joinZones() throws {
        guard let own = zones else { return }
        let all = own.after(Self.read(Zones.self, folder, "zones") ?? Zones())
        try write(all, "zones"); Self.use(all); zones = all
    }
}
