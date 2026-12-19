import Foundation
import Security
import XCTest

final class LicenseStoreTests: XCTestCase {
    func testLegacyKeychainNamespaceMatchesBuildEnvironment() {
        let query = KeychainLicenseStore().queryAttributesForTesting()
#if DOC2MD_POLAR_SANDBOX
        XCTAssertEqual(query[kSecAttrService as String] as? String, "com.kjellkod.doc2md.sandbox.license")
        XCTAssertEqual(query[kSecAttrAccount as String] as? String, "doc2md-sandbox-license-token")
#else
        XCTAssertEqual(query[kSecAttrService as String] as? String, "com.kjellkod.doc2md.license")
        XCTAssertEqual(query[kSecAttrAccount as String] as? String, "doc2md-license-token")
#endif
    }

    func testClearingDefaultLegacyFallbackPreservesOtherEnvironmentToken() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let fileManager = TemporaryApplicationSupportFileManager(root: root)
#if DOC2MD_POLAR_SANDBOX
        let ownDirectory = "doc2md Sandbox"
        let otherDirectory = "doc2md"
#else
        let ownDirectory = "doc2md"
        let otherDirectory = "doc2md Sandbox"
#endif
        let ownURL = root.appendingPathComponent(ownDirectory).appendingPathComponent("license.doc2md")
        let otherURL = root.appendingPathComponent(otherDirectory).appendingPathComponent("license.doc2md")
        let otherStore = ApplicationSupportLicenseStore(tokenURL: otherURL)
        try otherStore.saveToken("other-environment-test-token")
        let defaultStore = ApplicationSupportLicenseStore(fileManager: fileManager)
        try defaultStore.saveToken("current-environment-test-token")
        XCTAssertTrue(FileManager.default.fileExists(atPath: ownURL.path))

        let licenseStore = LicenseStore(
            keychainStore: InMemoryLicenseTokenStorage(candidate: .missing),
            fallbackStore: defaultStore
        )
        try licenseStore.clearToken()

        XCTAssertEqual(try defaultStore.loadToken(), .missing)
        XCTAssertEqual(try otherStore.loadToken(), .available("other-environment-test-token"))
    }

    func testKeychainQueryUsesNonSyncingAttribute() {
        let query = KeychainLicenseStore().queryAttributesForTesting()

        let synchronizable = query[kSecAttrSynchronizable as String] as AnyObject
        XCTAssertTrue(synchronizable === kCFBooleanFalse)
    }

    func testValidKeychainInvalidFallbackReturnsKeychainAndRemovesInvalidFallback() throws {
        let fixture = LicenseFixtureFactory()
        let validToken = try fixture.token()
        let keychain = InMemoryLicenseTokenStorage(candidate: .available(validToken))
        let fallback = InMemoryLicenseTokenStorage(candidate: .available("invalid"))
        let store = LicenseStore(keychainStore: keychain, fallbackStore: fallback, verifier: fixture.verifier())

        let result = store.loadToken()

        XCTAssertEqual(result.token, validToken)
        XCTAssertEqual(result.snapshot?.keyStatus, .granted)
        XCTAssertNil(result.snapshot?.lastValidatedAt)
        XCTAssertEqual(fallback.clearCount, 1)
    }

    func testValidKeychainDisagreeingValidFallbackReturnsKeychainAndRemovesFallback() throws {
        let fixture = LicenseFixtureFactory()
        let keychainToken = try fixture.token(purchaser: "keychain@example.com")
        let fallbackToken = try fixture.token(purchaser: "fallback@example.com")
        let keychain = InMemoryLicenseTokenStorage(candidate: .available(keychainToken))
        let fallback = InMemoryLicenseTokenStorage(candidate: .available(fallbackToken))
        let store = LicenseStore(keychainStore: keychain, fallbackStore: fallback, verifier: fixture.verifier())

        let result = store.loadToken()

        XCTAssertEqual(result.token, keychainToken)
        XCTAssertEqual(fallback.clearCount, 1)
    }

    func testInvalidKeychainValidFallbackRepairsKeychainAndDeletesFallbackAfterVerifiedWrite() throws {
        let fixture = LicenseFixtureFactory()
        let fallbackToken = try fixture.token()
        let keychain = InMemoryLicenseTokenStorage(candidate: .available("invalid"))
        let fallback = InMemoryLicenseTokenStorage(candidate: .available(fallbackToken))
        let store = LicenseStore(keychainStore: keychain, fallbackStore: fallback, verifier: fixture.verifier())

        let result = store.loadToken()

        XCTAssertEqual(result.token, fallbackToken)
        XCTAssertEqual(keychain.savedTokens, [fallbackToken])
        XCTAssertEqual(fallback.clearCount, 1)
    }

    func testInvalidKeychainValidFallbackKeepsFallbackWhenKeychainSaveFails() throws {
        let fixture = LicenseFixtureFactory()
        let fallbackToken = try fixture.token()
        let keychain = InMemoryLicenseTokenStorage(candidate: .available("invalid"))
        keychain.failSave = true
        let fallback = InMemoryLicenseTokenStorage(candidate: .available(fallbackToken))
        let store = LicenseStore(keychainStore: keychain, fallbackStore: fallback, verifier: fixture.verifier())

        let result = store.loadToken()

        XCTAssertEqual(result.token, fallbackToken)
        XCTAssertEqual(keychain.savedTokens, [])
        XCTAssertEqual(fallback.clearCount, 0)
        XCTAssertEqual(fallback.candidate, .available(fallbackToken))
    }

    func testInvalidKeychainValidFallbackKeepsFallbackWhenKeychainReadBackIsMissing() throws {
        let fixture = LicenseFixtureFactory()
        let fallbackToken = try fixture.token()
        let keychain = InMemoryLicenseTokenStorage(candidate: .available("invalid"))
        keychain.candidateAfterSave = .missing
        let fallback = InMemoryLicenseTokenStorage(candidate: .available(fallbackToken))
        let store = LicenseStore(keychainStore: keychain, fallbackStore: fallback, verifier: fixture.verifier())

        let result = store.loadToken()

        XCTAssertEqual(result.token, fallbackToken)
        XCTAssertEqual(keychain.savedTokens, [fallbackToken])
        XCTAssertEqual(fallback.clearCount, 0)
        XCTAssertEqual(fallback.candidate, .available(fallbackToken))
    }

    func testInvalidKeychainValidFallbackKeepsFallbackWhenKeychainReadBackIsInvalid() throws {
        let fixture = LicenseFixtureFactory()
        let fallbackToken = try fixture.token()
        let keychain = InMemoryLicenseTokenStorage(candidate: .available("invalid"))
        keychain.candidateAfterSave = .available("still-invalid")
        let fallback = InMemoryLicenseTokenStorage(candidate: .available(fallbackToken))
        let store = LicenseStore(keychainStore: keychain, fallbackStore: fallback, verifier: fixture.verifier())

        let result = store.loadToken()

        XCTAssertEqual(result.token, fallbackToken)
        XCTAssertEqual(keychain.savedTokens, [fallbackToken])
        XCTAssertEqual(fallback.clearCount, 0)
        XCTAssertEqual(fallback.candidate, .available(fallbackToken))
    }

    func testInvalidKeychainValidFallbackKeepsFallbackWhenKeychainReadBackIsDifferentValidToken() throws {
        let fixture = LicenseFixtureFactory()
        let fallbackToken = try fixture.token(purchaser: "fallback@example.com")
        let differentToken = try fixture.token(purchaser: "different@example.com")
        let keychain = InMemoryLicenseTokenStorage(candidate: .available("invalid"))
        keychain.candidateAfterSave = .available(differentToken)
        let fallback = InMemoryLicenseTokenStorage(candidate: .available(fallbackToken))
        let store = LicenseStore(keychainStore: keychain, fallbackStore: fallback, verifier: fixture.verifier())

        let result = store.loadToken()

        XCTAssertEqual(result.token, fallbackToken)
        XCTAssertEqual(keychain.savedTokens, [fallbackToken])
        XCTAssertEqual(fallback.clearCount, 0)
        XCTAssertEqual(fallback.candidate, .available(fallbackToken))
    }

    func testUnavailableKeychainValidFallbackReturnsFallback() throws {
        let fixture = LicenseFixtureFactory()
        let fallbackToken = try fixture.token()
        let keychain = InMemoryLicenseTokenStorage(candidate: .unavailable("no keychain"))
        let fallback = InMemoryLicenseTokenStorage(candidate: .available(fallbackToken))
        let store = LicenseStore(keychainStore: keychain, fallbackStore: fallback, verifier: fixture.verifier())

        let result = store.loadToken()

        XCTAssertEqual(result.token, fallbackToken)
        XCTAssertFalse(result.state.allowsReminders)
    }

    func testInvalidOnlyStoresProduceInvalidStateWithoutDataLoss() {
        let fixture = LicenseFixtureFactory()
        let keychain = InMemoryLicenseTokenStorage(candidate: .available("invalid-keychain"))
        let fallback = InMemoryLicenseTokenStorage(candidate: .available("invalid-fallback"))
        let store = LicenseStore(keychainStore: keychain, fallbackStore: fallback, verifier: fixture.verifier())

        let result = store.loadToken()

        if case .invalid = result.state {
            XCTAssertEqual(keychain.clearCount, 0)
            XCTAssertEqual(fallback.clearCount, 0)
        } else {
            XCTFail("expected invalid state")
        }
    }

    func testClearTokenAttemptsFallbackWhenKeychainClearFails() throws {
        let fixture = LicenseFixtureFactory()
        let keychain = InMemoryLicenseTokenStorage(candidate: .available(try fixture.token()))
        let fallback = InMemoryLicenseTokenStorage(candidate: .available(try fixture.token()))
        keychain.failClear = true
        let store = LicenseStore(keychainStore: keychain, fallbackStore: fallback, verifier: fixture.verifier())

        XCTAssertThrowsError(try store.clearToken())
        XCTAssertEqual(keychain.clearCount, 1)
        XCTAssertEqual(fallback.clearCount, 1)
        XCTAssertEqual(fallback.candidate, .missing)
    }

    func testClearTokenAttemptsFallbackFailureAfterKeychainClear() throws {
        let fixture = LicenseFixtureFactory()
        let keychain = InMemoryLicenseTokenStorage(candidate: .available(try fixture.token()))
        let fallback = InMemoryLicenseTokenStorage(candidate: .available(try fixture.token()))
        fallback.failClear = true
        let store = LicenseStore(keychainStore: keychain, fallbackStore: fallback, verifier: fixture.verifier())

        XCTAssertThrowsError(try store.clearToken())
        XCTAssertEqual(keychain.clearCount, 1)
        XCTAssertEqual(keychain.candidate, .missing)
        XCTAssertEqual(fallback.clearCount, 1)
    }
}

private final class TemporaryApplicationSupportFileManager: FileManager, @unchecked Sendable {
    let root: URL

    init(root: URL) {
        self.root = root
        super.init()
    }

    override func urls(for directory: FileManager.SearchPathDirectory, in domainMask: FileManager.SearchPathDomainMask) -> [URL] {
        [root]
    }
}
