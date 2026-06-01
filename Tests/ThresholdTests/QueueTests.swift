import Foundation
import Threshold
import ThresholdQueue
import XCTest

final class QueueTests: XCTestCase {
    func testSubmitPendingReviewItem() throws {
        let store = InMemoryStore<Payload>()
        let queue = ThresholdQueue(
            store: store,
            policy: reviewPolicy,
            options: fixedOptions()
        )

        let item = try queue.submit(payload: Payload(title: "Draft"), signals: Signals(score: 0.99))

        XCTAssertEqual(item.status, .pendingReview)
        XCTAssertEqual(try queue.pending().count, 1)
        XCTAssertEqual(try store.events(itemId: item.id).count, 0)
    }

    func testAutoApplyRecordsEventAndFiresCallback() throws {
        let store = InMemoryStore<Payload>()
        var callbackItemId: String?
        let queue = ThresholdQueue(
            store: store,
            policy: autoApplyPolicy,
            callbacks: QueueCallbacks(
                onAutoApply: { item in callbackItemId = item.id }
            ),
            options: fixedOptions()
        )

        let item = try queue.submit(payload: Payload(title: "Ship"), signals: Signals(score: 0.99))
        let events = try store.events(itemId: item.id)

        XCTAssertEqual(item.status, .autoApplied)
        XCTAssertEqual(callbackItemId, item.id)
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.action, .autoApply)
        XCTAssertEqual(events.first?.fromStatus, .pendingReview)
        XCTAssertEqual(events.first?.toStatus, .autoApplied)
    }

    func testHumanActions() throws {
        let store = InMemoryStore<Payload>()
        let queue = ThresholdQueue(
            store: store,
            policy: reviewPolicy,
            options: fixedOptions()
        )

        let approveItem = try queue.submit(payload: Payload(title: "Approve"), signals: Signals(score: 0.5))
        let editedItem = try queue.submit(payload: Payload(title: "Edit"), signals: Signals(score: 0.5))
        let rejectItem = try queue.submit(payload: Payload(title: "Reject"), signals: Signals(score: 0.5))
        let escalateItem = try queue.submit(payload: Payload(title: "Escalate"), signals: Signals(score: 0.5))

        XCTAssertEqual(try queue.approve(id: approveItem.id, actor: "connor").status, .approved)
        XCTAssertEqual(
            try queue.editAndApprove(id: editedItem.id, payload: Payload(title: "Edited"), actor: "connor").status,
            .edited
        )
        XCTAssertEqual(try queue.reject(id: rejectItem.id, actor: "connor").status, .rejected)
        XCTAssertEqual(
            try queue.escalate(id: escalateItem.id, actor: "connor", note: "Needs second read").status,
            .pendingReview
        )

        XCTAssertEqual(try store.events(itemId: approveItem.id).first?.action, .approve)
        XCTAssertEqual(try store.events(itemId: editedItem.id).first?.action, .editApprove)
        XCTAssertEqual(try store.events(itemId: rejectItem.id).first?.action, .reject)
        XCTAssertEqual(try store.events(itemId: escalateItem.id).first?.action, .escalate)
    }

    private var autoApplyPolicy: Policy {
        Policy(
            bands: ["score": BandConfig(highMin: 0.8, reviewMin: 0.4)],
            enableAutoApply: true
        )
    }

    private var reviewPolicy: Policy {
        Policy(
            bands: ["score": BandConfig(highMin: 0.8, reviewMin: 0.4)]
        )
    }

    private func fixedOptions() -> QueueOptions {
        var nextId = 0
        return QueueOptions(
            idGenerator: {
                nextId += 1
                return "item-\(nextId)"
            },
            clock: { Date(timeIntervalSince1970: 1_780_000_000) }
        )
    }
}

private struct Payload: Codable, Equatable {
    var title: String
}
