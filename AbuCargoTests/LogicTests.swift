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

    // MARK: staff panel

    func testRoles() {
        XCTAssertTrue(StaffPage.pages(for: .client).isEmpty)
        XCTAssertEqual(StaffPage.pages(for: .assistant), [.scan, .weigh, .pickup, .unclaimed])
        XCTAssertEqual(Set(StaffPage.pages(for: .admin)), Set(StaffPage.allCases))
        XCTAssertEqual(AppUser(uid: "a", data: ["role": "assistant"]).role, .assistant)
        XCTAssertFalse(AppUser(uid: "a", data: ["role": "assistant"]).isAdmin)
        XCTAssertFalse(AppUser(uid: "a", data: [:]).isStaff)
    }

    /// Overdue after 15:00 (Kazakhstan) on the last day; paid goods never.
    func testOverdue() {
        func kz(_ s: String) -> Date { ISO8601DateFormatter().date(from: s + "+05:00")! }
        let p = Package(readyAt: kz("2026-11-23T22:00:00"))
        XCTAssertFalse(p.isOverdue(kz("2026-11-27T14:59:00"), holdDays: 4))
        XCTAssertTrue(p.isOverdue(kz("2026-11-27T15:00:00"), holdDays: 4))
        XCTAssertTrue(p.isOverdue(kz("2026-11-28T09:00:00"), holdDays: 4))
        let paid = Package(readyAt: kz("2026-11-01T22:00:00"), paidAt: kz("2026-11-02T10:00:00"))
        XCTAssertFalse(paid.isOverdue(kz("2026-11-28T09:00:00"), holdDays: 4))
    }

    func testCashReport() {
        let at = Date(timeIntervalSince1970: 1_795_413_600)
        func pkg(_ id: String, _ price: Int, _ status: String, issued: Bool = false, remote: Bool = false,
                 paid: Int? = nil, by: String = "") -> Package {
            var m: [String: Any] = ["price": price, "status": status, "issuedBy": by, "paidBy": by]
            if let paid { m["paid"] = paid }
            return Package(id: id, readyAt: nil, paidAt: remote ? at : nil, issuedAt: issued ? at : nil, data: m)
        }
        // cash and remote are separate and each payment counts once
        let both = pkg("r", 2000, "issued", issued: true, remote: true, paid: 2000, by: "a")
        let r = CashReport(issued: [pkg("c", 1000, "issued", issued: true, paid: 1000, by: "b"), both],
                           paid: [both, pkg("w", 500, "ready", remote: true, paid: 500, by: "a")])
        XCTAssertEqual(r.cash, 1000)
        XCTAssertEqual(r.remote, 2500)
        XCTAssertEqual(r.total, 3500)
        XCTAssertEqual(r.byStaff.first { $0.id == "a" }?.remote, 2500)
        XCTAssertEqual(r.byStaff.first { $0.id == "b" }?.cash, 1000)
        // sold goods bring no money
        XCTAssertEqual(CashReport(issued: [pkg("s", 900, "sold", issued: true)], paid: []).total, 0)
        // a later price edit does not change the received amount
        XCTAssertEqual(CashReport(issued: [], paid: [pkg("e", 3000, "ready", remote: true, paid: 2000)]).remote, 2000)
    }

    func testKazakhstanDay() {
        func utc(_ s: String) -> Date { ISO8601DateFormatter().date(from: s + "Z")! }
        let day = KzTime.day(utc("2026-11-22T19:30:00"))
        XCTAssertEqual(KzTime.dayText(day), "23.11.2026")
        XCTAssertEqual(KzTime.start(ofDay: day), utc("2026-11-22T19:00:00"))
        XCTAssertEqual(KzTime.dayText(KzTime.day(utc("2026-11-22T18:59:00"))), "22.11.2026")
        XCTAssertEqual(KzTime.timeText(utc("2026-11-22T19:30:00")), "00:30")
    }

    func testBatchFile() throws {
        let p = ParsedBatch(lines: ["K55-1114", "JT5546927168258", "JT5546927168258", " 465847543557792 ", ";Y2", "",
                                    "yt0726475630870"])
        XCTAssertEqual(p.code, "K55-1114")
        XCTAssertEqual(p.uniqueCount, 3)
        XCTAssertEqual(p.pieces["JT5546927168258"], 2)
        XCTAssertEqual(p.pieces["YT0726475630870"], 1)
        XCTAssertEqual(p.invalid, [";Y2"])
        XCTAssertEqual(p.repeatedCount, 1)
        XCTAssertEqual(p.totalLines, 4)
        XCTAssertEqual(ParsedBatch(lines: ["JT5546927168258"], fileName: "C:\\x\\k60-1201.txt").code, "K60-1201")
        XCTAssertEqual(ParsedBatch(lines: ["JT5546927168258;2.5;abc"]).codes, ["JT5546927168258"])
        let csv = Data("K55-1114\r\nJT5546927168258;1\r\n".utf8)
        XCTAssertEqual(ParsedBatch(lines: try BatchFile.lines(csv, fileName: "a.csv")).codes, ["JT5546927168258"])
    }

    /// A real (small, compressed) Excel file.
    func testExcelFile() throws {
        let data = try XCTUnwrap(Data(base64Encoded: xlsxSample))
        let lines = try BatchFile.lines(data, fileName: "list.xlsx")
        XCTAssertEqual(lines, ["K55-1114", "JT5546927168258", "465847543557792"])
        XCTAssertThrowsError(try BatchFile.lines(Data("not a zip file, just some text".utf8), fileName: "x.xlsx"))
    }

    func testStaffHelpers() {
        XCTAssertEqual(parseDecimal("2,5"), 2.5)
        XCTAssertNil(parseDecimal("abc"))
        XCTAssertEqual(Repo.oldStyleCode("1"), "AB-0001")
        XCTAssertEqual(Repo.oldStyleCode("ab12"), "AB-0012")
        XCTAssertNil(Repo.oldStyleCode("ABU4433"))
    }

    func testStrings() {
        for lang in ["ru", "uz", "kk"] {
            for key in ["tab_tracks", "login_apple", "del_q", "add_track", "pill_ready", "hint_ready", "s_scan", "s_settings",
                        "role_assistant", "role_admin"] {
                XCTAssertNotNil(Strings.table[lang]?[key], "\(lang).\(key)")
            }
        }
    }
}

private let xlsxSample = [
    "UEsDBBQAAAAIAAAAAACca4YUUgAAAGwAAAAUAAAAeGwvc2hhcmVkU3RyaW5ncy54bWyzsa/IzVEoSy0qzszPs1Uy1DNQsrezKS4u",
    "sbMpzrSzKbHzNjXVNTQ0NLHRL7Gz0QeJgXARSMorxNTUxAwiUQQVszQyNzSzMDK1gAuD9eiDTAQAUEsDBBQAAAAIAAAAAABUja4t",
    "jQAAAAkBAAAYAAAAeGwvd29ya3NoZWV0cy9zaGVldDEueG1sbY/bCsIwEER/Jeyr0G1uVmGzxduHlFJQtAaSkvr5YpBYik87zM4Z",
    "GGpf40OkIcSbfzqQVQ0t0+zDPV6HYWLK59xNHVPwswgOJDD1H3GQICYHEZgS14SJCXsmDH4uYVXCCvArj2rBycLl30llV/9v07Ay",
    "TKk3mTPV1u5MY422tmn26rKRZlWFi0X4G/oGUEsBAhQAFAAAAAgAAAAAAJxrhhRSAAAAbAAAABQAAAAAAAAAAAAAAAAAAAAAAHhs",
    "L3NoYXJlZFN0cmluZ3MueG1sUEsBAhQAFAAAAAgAAAAAAFSNri2NAAAACQEAABgAAAAAAAAAAAAAAAAAhAAAAHhsL3dvcmtzaGVl",
    "dHMvc2hlZXQxLnhtbFBLBQYAAAAAAgACAIgAAABHAQAAAAA=",
].joined()
