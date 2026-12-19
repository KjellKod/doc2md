import Foundation
import XCTest

final class PolarLicensePresentationTests: XCTestCase {
    private let expiry = Date(timeIntervalSince1970: 1_800_000_000)

    func testSupportHeaderThanksActiveAndGraceLicensesAndKeepsOtherStatesHonest() {
        let entitlement = LicenseEntitlement(expiresAt: expiry)
        for state: LicenseState in [.licensed(entitlement), .grace(entitlement)] {
            XCTAssertEqual(LicensePresentation.supportHeader(for: state), "Independent software, supported by you.")
            XCTAssertFalse(state.allowsReminders)
        }
        XCTAssertEqual(LicensePresentation.supportHeader(for: .unlicensed), "Unlicensed · Keep independent software growing.")
        for state: LicenseState in [.expiredReminder(entitlement), .invalid(reason: "test"), .licenseCheckFailed(reason: "test")] {
            XCTAssertEqual(LicensePresentation.supportHeader(for: state), "\(state.displayTitle) · Keep independent software growing.")
            XCTAssertTrue(state.allowsReminders)
        }
    }

    func testActiveLicenseWithoutExpiryThanksTheSupporter() {
        XCTAssertEqual(
            LicensePresentation.details(for: .licensed(LicenseEntitlement(expiresAt: nil))),
            "License active. Thanks for supporting doc2md."
        )
    }

    func testPolarLicensedAndGraceCopyUsesExpiryWithoutEmptyClaims() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        let entitlement = LicenseEntitlement(expiresAt: expiry)

        XCTAssertEqual(
            LicensePresentation.details(for: .licensed(entitlement), dateFormatter: formatter),
            "License active. Thanks for supporting doc2md. Active through 2027-01-15."
        )
        XCTAssertEqual(
            LicensePresentation.details(for: .grace(entitlement), dateFormatter: formatter),
            "Your Polar license expired on 2027-01-15. doc2md remains fully usable during the grace period."
        )
    }

    func testLegacyCopyIsUnchanged() throws {
        let claims = try LicenseFixtureFactory().verifiedLicense().claims

        XCTAssertEqual(
            LicensePresentation.details(for: .licensed(claims)),
            "Licensed to dev@example.com for individual."
        )
        XCTAssertEqual(
            LicensePresentation.details(for: .grace(claims)),
            "Licensed to dev@example.com for individual. The app remains fully usable during the grace period."
        )
    }
}
