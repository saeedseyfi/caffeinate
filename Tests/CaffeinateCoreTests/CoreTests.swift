import XCTest
@testable import CaffeinateCore

final class DurationInputTests: XCTestCase {
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    // 2026-11-17 14:00:00 UTC
    let now = Date(timeIntervalSince1970: 1_794_924_000)

    func mins(_ s: String) -> Double? {
        DurationInput.parse(s, now: now, calendar: cal).map { $0.timeIntervalSince(now) / 60 }
    }

    func testDurations() {
        XCTAssertEqual(mins("90"), 90)
        XCTAssertEqual(mins("45m"), 45)
        XCTAssertEqual(mins("45 min"), 45)
        XCTAssertEqual(mins("2h"), 120)
        XCTAssertEqual(mins("2h30"), 150)
        XCTAssertEqual(mins("2h 30m"), 150)
        XCTAssertEqual(mins("1.5h"), 90)
        XCTAssertEqual(mins(" 3 hours "), 180)
        XCTAssertEqual(mins("2 HRS"), 120)
    }

    func testRejects() {
        for s in ["", "0", "0m", "abc", "1:75", "25:00", "13pm", "2.5", "-5", "9999h", "h", "m"] {
            XCTAssertNil(mins(s), s)
        }
    }

    func testClockTimes() {
        XCTAssertEqual(mins("17:30"), 210)            // later today
        XCTAssertEqual(mins("5:30pm"), 210)
        XCTAssertEqual(mins("5pm"), 180)
        XCTAssertEqual(mins("9:00"), 19 * 60)         // already passed -> tomorrow
        XCTAssertEqual(mins("12am"), 10 * 60)         // midnight tomorrow
        XCTAssertEqual(mins("14:00"), 24 * 60)        // exactly now -> tomorrow
    }
}

final class FormatTests: XCTestCase {
    func testClock() {
        XCTAssertEqual(Format.clock(59.2), "1:00")
        XCTAssertEqual(Format.clock(3600), "1:00:00")
        XCTAssertEqual(Format.clock(3725), "1:02:05")
        XCTAssertEqual(Format.clock(.infinity), "--:--")
        XCTAssertEqual(Format.clock(.nan), "--:--")
        XCTAssertEqual(Format.clock(1e300), "--:--")
    }

    func testMenu() {
        XCTAssertEqual(Format.menu(599), "9:59")
        XCTAssertEqual(Format.menu(600), "10m")
        XCTAssertEqual(Format.menu(601), "11m")
        XCTAssertEqual(Format.menu(3599), "1:00")
        XCTAssertEqual(Format.menu(3600 + 5 * 60), "1:05")
        XCTAssertEqual(Format.menu(.infinity), "--")
    }

    func testSpokenNeverZero() {
        XCTAssertEqual(Format.spoken(10), "1 minute")
        XCTAssertEqual(Format.spoken(59), "1 minute")
        XCTAssertEqual(Format.spoken(3 * 3600), "3 hours")
        XCTAssertEqual(Format.spoken(3900), "1 hour 5 minutes")
    }

    func testShortAndPreset() {
        XCTAssertEqual(Format.short(30), "<1m")
        XCTAssertEqual(Format.short(3600), "1h")
        XCTAssertEqual(Format.short(3900), "1h 5m")
        XCTAssertEqual(Format.preset(15), "15m")
        XCTAssertEqual(Format.preset(120), "2h")
    }
}

final class HoldersTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func a(_ type: String, _ name: String, left: Double? = nil) -> [String: Any] {
        var d: [String: Any] = ["AssertType": type, "Process Name": name]
        if let left { d["AssertTimeoutTimeLeft"] = NSNumber(value: left); d["AssertTimeoutUpdateTime"] = t0 }
        return d
    }

    func testGroupsAndFilters() {
        let raw: [Int32: [[String: Any]]] = [
            10: [a("PreventUserIdleDisplaySleep", "caffeinate", left: 300), a("PreventUserIdleSystemSleep", "caffeinate", left: 600)],
            20: [a("PreventUserIdleSystemSleep", "powerd")],                 // daemon, not an app
            21: [a("PreventUserIdleSystemSleep", "sharingd")],               // daemon, not an app
            30: [a("UserIsActive", "WindowServer", left: 900)],              // ignored type
            40: [a("PreventUserIdleSystemSleep", "zoom.us")],
            99: [a("PreventUserIdleSystemSleep", "Caffeinate")],             // ourselves
            50: [a("PreventSystemSleep", "coreaudiod")],
        ]
        let h = Holders.parse(raw, excluding: 99, appName: { $0 == 40 ? "Zoom" : nil })
        XCTAssertEqual(Set(h.map(\.pid)), [50, 10, 40])
        XCTAssertEqual(h.map(\.displayName), ["Audio playback", "caffeinate", "Zoom"])   // sorted by display name
        let caf = h.first { $0.pid == 10 }!
        XCTAssertEqual(caf.modes, [.display, .system])
        XCTAssertEqual(caf.endDate, t0.addingTimeInterval(600))   // latest of the two
        XCTAssertTrue(caf.isCaffeinate)
        XCTAssertNil(h.first { $0.pid == 40 }!.endDate)
        XCTAssertEqual(h.first { $0.pid == 50 }!.displayName, "Audio playback")
    }

    func testMixedTimeoutIsIndefinite() {
        let raw: [Int32: [[String: Any]]] = [1: [a("PreventUserIdleDisplaySleep", "caffeinate", left: 60), a("PreventUserIdleSystemSleep", "caffeinate")]]
        XCTAssertNil(Holders.parse(raw, excluding: 0)[0].endDate)
    }

    func testHostileTimeoutIgnored() {
        let raw: [Int32: [[String: Any]]] = [1: [a("PreventUserIdleSystemSleep", "caffeinate", left: .infinity)]]
        XCTAssertNil(Holders.parse(raw, excluding: 0)[0].endDate)
    }

    func testAppNameWins() {
        let raw: [Int32: [[String: Any]]] = [7: [a("PreventUserIdleSystemSleep", "zoom.us")]]
        XCTAssertEqual(Holders.parse(raw, excluding: 0, appName: { _ in "Zoom" })[0].displayName, "Zoom")
    }

    func testSummary() {
        func h(_ n: String) -> Holder { Holder(pid: 1, processName: n, displayName: n, modes: [.system], endDate: nil) }
        XCTAssertEqual(Holders.summary([h("Zoom")]), "Zoom")
        XCTAssertEqual(Holders.summary([h("Zoom"), h("Music")]), "Zoom and Music")
        XCTAssertEqual(Holders.summary([h("Zoom"), h("Music"), h("x")]), "Zoom and 2 others")
    }
}
