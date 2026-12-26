import StoreKit
import StoreKitTest
import XCTest
@testable import Cliffzy

/// The server side of a purchase, answering as each test needs.
private actor StubServer: CliffzyAPI {
    enum Verdict { case accept, down, reject }

    private var verdicts: [Verdict]
    private(set) var received: [String] = []
    private var vip = false
    private let id = UUID()

    /// Verdicts for the first transactions, one by one; the rest are accepted.
    init(_ verdicts: [Verdict] = []) { self.verdicts = verdicts }

    func verifyAppleTransaction(_ jws: String) async throws -> Me {
        received.append(jws)
        switch verdicts.isEmpty ? .accept : verdicts.removeFirst() {
        case .accept: vip = true
        case .down: throw URLError(.notConnectedToInternet)
        case .reject: throw APIError.server(status: 400, code: "invalid_purchase")
        }
        return try await me()
    }

    func me() async throws -> Me {
        Me(userId: id.uuidString, vip: vip, vipUntil: vip ? Date().addingTimeInterval(86_400).timeIntervalSince1970 * 1000 : nil, devMode: false)
    }

    func accountID() async throws -> UUID { id }
    func home() async throws -> HomeFeed { throw APIError.notFound }
    func series(id: String) async throws -> SeriesDetail { throw APIError.notFound }
    func playback(seriesID: String, episode: Int) async throws -> PlaybackLink { throw APIError.notFound }
    func reportProgress(seriesID: String, episode: Int, positionSec: Int) async throws {}
    func deleteAccount() async throws {}
    func myList() async throws -> [SeriesCard] { [] }
    func save(seriesID: String) async throws {}
    func unsave(seriesID: String) async throws {}
    func history() async throws -> [HistoryItem] { [] }
}

/// Buys from StoreKit/Cliffzy.storekit: Apple's side is simulated by StoreKitTest, the app's side is real.
@MainActor
final class PurchaseFlowTests: XCTestCase {
    private var session: SKTestSession!

    override func setUp() async throws {
        session = try SKTestSession(configurationFileNamed: "Cliffzy")
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
    }

    override func tearDown() async throws {
        session.clearTransactions()
        session = nil
    }

    private func makeStore(_ server: StubServer) async throws -> (PurchaseService, AccountStore) {
        let account = AccountStore(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        let store = PurchaseService(api: server, account: account, previewStore: false)
        store.retryDelays = [.milliseconds(300), .milliseconds(300), .milliseconds(300)]
        await store.loadProducts()
        if store.plans.isEmpty {
            print("LIVE StoreKit testing gives no products here: \(store.storeError ?? "no error")")
            // CI runs these on a simulator that must have it.
            if ProcessInfo.processInfo.environment["CLIFFZY_STORE"] == "1" { XCTFail("no products from Cliffzy.storekit") }
            throw XCTSkip("This simulator has no StoreKit testing")
        }
        return (store, account)
    }

    private func waitForVIP(_ account: AccountStore, seconds: Double = 10) async {
        let deadline = Date().addingTimeInterval(seconds)
        while !account.isVIP, Date() < deadline { try? await Task.sleep(for: .milliseconds(100)) }
    }

    func testPaywallShowsTheWeeklyPrice() async throws {
        let (store, _) = try await makeStore(StubServer())
        XCTAssertEqual(store.plans.map(\.id), [PurchaseService.weeklyID])
        XCTAssertEqual(store.plans[0].displayPrice, "$2.99")
        XCTAssertEqual(store.plans[0].buttonTitle, "Get VIP for $2.99 per week")
        XCTAssertNil(store.plans[0].intro)
    }

    func testPurchaseTurnsVIPOnThroughTheServer() async throws {
        let server = StubServer()
        let (store, account) = try await makeStore(server)
        let outcome = try await store.purchase(store.plans[0])
        XCTAssertEqual(outcome, .active)
        XCTAssertTrue(account.isVIP)
        let sent = await server.received
        XCTAssertEqual(sent.first?.split(separator: ".").count, 3, "the server gets Apple's signed transaction")
    }

    func testPaidButServerDownKeepsTryingUntilVIPIsOn() async throws {
        let (store, account) = try await makeStore(StubServer([.down, .down]))
        let outcome = try await store.purchase(store.plans[0])
        XCTAssertEqual(outcome, .confirming)
        await waitForVIP(account)
        XCTAssertTrue(account.isVIP)
    }

    func testRejectedPurchaseTellsTheBuyerWhatToDo() async throws {
        let (store, account) = try await makeStore(StubServer(Array(repeating: .reject, count: 10)))
        do {
            _ = try await store.purchase(store.plans[0])
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue(error.viewerMessage.contains("Restore"), error.viewerMessage)
        }
        XCTAssertFalse(account.isVIP)
    }

    func testAskToBuyWaitsForApproval() async throws {
        session.askToBuyEnabled = true
        let (store, account) = try await makeStore(StubServer())
        let outcome = try await store.purchase(store.plans[0])
        XCTAssertEqual(outcome, .pending)
        XCTAssertFalse(account.isVIP)

        let waiting = try XCTUnwrap(session.allTransactions().first { $0.pendingAskToBuyConfirmation })
        try session.approveAskToBuyTransaction(identifier: waiting.identifier)
        await waitForVIP(account)
        XCTAssertTrue(account.isVIP)
    }

    func testReinstallGetsVIPBackFromTheAppStore() async throws {
        let (first, _) = try await makeStore(StubServer())
        _ = try await first.purchase(first.plans[0])

        // A new install: another account on the server, the same Apple Account.
        let (second, account) = try await makeStore(StubServer())
        XCTAssertFalse(account.isVIP)
        let failure = await second.syncWithServer()
        XCTAssertNil(failure)
        XCTAssertTrue(account.isVIP)
    }
}
