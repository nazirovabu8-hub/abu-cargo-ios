import XCTest
@testable import AbuCargo

/// Same cases as the Android tests (app/test/*.dart), so both apps agree.
final class LogicTests: XCTestCase {
    func testClientCode() {
        XCTAssertEqual(baseClientCode(name: "Абу Назиров", phone: "+7 701 555 4433"), "ABU4433")
        XCTAssertEqual(latinFirstName("Ўлмас"), "OLMAS")
        XCTAssertEqual(latinFirstName("Камила"), "KAMILA")
        XCTAssertEqual(latinFirstName("  "), "CLIENT")
        XCTAssertEqual(latinFirstName("Әлішер"), "ALISHER")
        XCTAssertEqual(last4("12"), "0012")
        XCTAssertEqual(codeCandidates("ABU4433").prefix(3), ["ABU4433", "ABU4433-2", "ABU4433-3"])
    }

    func testTrackCodes() {
        XCTAssertEqual(normalizeTrack(" jt 5546 9271 "), "JT55469271")
        XCTAssertEqual(normalizeTrack("ОЕ5546927168258"), "JT5546927168258") // Russian keyboard layout
        XCTAssertTrue(isValidTrack("JT5546927168258"))
        XCTAssertFalse(isValidTrack("JT55"))
        XCTAssertFalse(isValidTrack(";Y2"))
        XCTAssertEqual(prettyCode("JT5546927168258"), "JT 5546 9271 6825 8")
        XCTAssertEqual(prettyCode("98409237"), "9840 9237")
    }

    func testMoney() {
        XCTAssertEqual(money(12500), "12 500")
        XCTAssertEqual(money(1700), "1 700")
        XCTAssertEqual(money(999), "999")
        XCTAssertEqual(kgStr(3), "3")
        XCTAssertEqual(kgStr(3.26), "3.3")
    }

    /// Kazakhstan time (UTC+5); a day starts at 06:00.
    func testDaysWaiting() {
        func kz(_ s: String) -> Date {
            let f = ISO8601DateFormatter()
            return f.date(from: s + "+05:00")!
        }
        let p = Package(readyAt: kz("2026-11-23T22:00:00"))
        XCTAssertEqual(p.daysWaiting(kz("2026-11-23T23:00:00")), 0)
        XCTAssertEqual(p.daysWaiting(kz("2026-11-24T10:00:00")), 1)
        XCTAssertEqual(p.daysWaiting(kz("2026-11-27T10:00:00")), 4)
        // 22:00 Monday and 02:00 Tuesday both make Tuesday day 1
        let late = Package(readyAt: kz("2026-11-24T02:00:00"))
        XCTAssertEqual(late.daysWaiting(kz("2026-11-24T10:00:00")), 1)
        XCTAssertEqual(late.daysWaiting(kz("2026-11-25T10:00:00")), 2)
    }

    func testStrings() {
        for lang in ["ru", "uz", "kk"] {
            for key in ["tab_tracks", "login_apple", "del_q", "add_track", "pill_ready", "hint_ready"] {
                XCTAssertNotNil(Strings.table[lang]?[key], "\(lang).\(key)")
            }
        }
    }
}
