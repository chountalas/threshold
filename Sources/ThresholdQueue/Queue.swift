import Foundation
import Threshold

public enum Status: String, Codable, Equatable, Sendable {
    case pendingReview = "pending_review"
    case autoApplied = "auto_applied"
    case autoRejected = "auto_rejected"
    case approved
    case rejected
    case edited
    case superseded
}

public enum DecisionAction: String, Codable, Equatable, Sendable {
    case autoApply = "auto_apply"
    case autoReject = "auto_reject"
    case approve
    case editApprove = "edit_approve"
    case reject
    case escalate
}

public struct Item<Payload> {
    public var id: String
    public var payload: Payload
    public var signals: Signals
    public var decision: Decision
    public var status: Status
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String,
        payload: Payload,
        signals: Signals,
        decision: Decision,
        status: Status,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.payload = payload
        self.signals = signals
        self.decision = decision
        self.status = status
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

extension Item: Codable where Payload: Codable {}
extension Item: Equatable where Payload: Equatable {}
extension Item: Sendable where Payload: Sendable {}

public struct DecisionEvent: Codable, Equatable, Sendable {
    public var itemId: String
    public var actor: String
    public var action: DecisionAction
    public var fromStatus: Status
    public var toStatus: Status
    public var note: String?
    public var at: Date

    public init(
        itemId: String,
        actor: String,
        action: DecisionAction,
        fromStatus: Status,
        toStatus: Status,
        note: String? = nil,
        at: Date
    ) {
        self.itemId = itemId
        self.actor = actor
        self.action = action
        self.fromStatus = fromStatus
        self.toStatus = toStatus
        self.note = note
        self.at = at
    }
}

public protocol Store {
    associatedtype Payload

    func enqueue(_ item: Item<Payload>) throws -> Item<Payload>
    func get(_ id: String) throws -> Item<Payload>?
    func query(statuses: [Status]?) throws -> [Item<Payload>]
    func update(_ id: String, mutate: (inout Item<Payload>) -> Void) throws -> Item<Payload>
    func appendEvent(_ event: DecisionEvent) throws
    func events(itemId: String) throws -> [DecisionEvent]
}

public extension Store {
    func query() throws -> [Item<Payload>] {
        try query(statuses: nil)
    }
}

public enum ThresholdQueueError: Error, Equatable, CustomStringConvertible {
    case duplicateItem(String)
    case itemNotFound(String)

    public var description: String {
        switch self {
        case let .duplicateItem(id):
            return "Item \"\(id)\" already exists."
        case let .itemNotFound(id):
            return "Item \"\(id)\" was not found."
        }
    }
}

public final class InMemoryStore<Payload>: Store {
    private var items: [String: Item<Payload>] = [:]
    private var eventLog: [String: [DecisionEvent]] = [:]

    public init() {}

    public func enqueue(_ item: Item<Payload>) throws -> Item<Payload> {
        guard items[item.id] == nil else {
            throw ThresholdQueueError.duplicateItem(item.id)
        }
        items[item.id] = item
        return item
    }

    public func get(_ id: String) throws -> Item<Payload>? {
        items[id]
    }

    public func query(statuses: [Status]? = nil) throws -> [Item<Payload>] {
        guard let statuses else {
            return Array(items.values)
        }
        let allowed = Set(statuses)
        return items.values.filter { allowed.contains($0.status) }
    }

    public func update(_ id: String, mutate: (inout Item<Payload>) -> Void) throws -> Item<Payload> {
        guard var item = items[id] else {
            throw ThresholdQueueError.itemNotFound(id)
        }
        mutate(&item)
        items[id] = item
        return item
    }

    public func appendEvent(_ event: DecisionEvent) throws {
        eventLog[event.itemId, default: []].append(event)
    }

    public func events(itemId: String) throws -> [DecisionEvent] {
        eventLog[itemId] ?? []
    }
}

public struct QueueCallbacks<Payload> {
    public var onAutoApply: ((Item<Payload>) -> Void)?
    public var onAutoReject: ((Item<Payload>) -> Void)?
    public var onApprove: ((Item<Payload>) -> Void)?
    public var onReject: ((Item<Payload>) -> Void)?

    public init(
        onAutoApply: ((Item<Payload>) -> Void)? = nil,
        onAutoReject: ((Item<Payload>) -> Void)? = nil,
        onApprove: ((Item<Payload>) -> Void)? = nil,
        onReject: ((Item<Payload>) -> Void)? = nil
    ) {
        self.onAutoApply = onAutoApply
        self.onAutoReject = onAutoReject
        self.onApprove = onApprove
        self.onReject = onReject
    }
}

public struct QueueOptions {
    public var idGenerator: () -> String
    public var clock: () -> Date
    public var autoActor: String

    public init(
        idGenerator: @escaping () -> String = QueueOptions.defaultId,
        clock: @escaping () -> Date = Date.init,
        autoActor: String = "threshold"
    ) {
        self.idGenerator = idGenerator
        self.clock = clock
        self.autoActor = autoActor
    }

    public static func defaultId() -> String {
        "threshold_\(UUID().uuidString.lowercased())"
    }
}

public final class ThresholdQueue<StoreType: Store> {
    public typealias Payload = StoreType.Payload

    private let store: StoreType
    private let policy: Policy
    private let callbacks: QueueCallbacks<Payload>
    private let options: QueueOptions

    public init(
        store: StoreType,
        policy: Policy,
        callbacks: QueueCallbacks<Payload> = QueueCallbacks(),
        options: QueueOptions = QueueOptions()
    ) {
        self.store = store
        self.policy = policy
        self.callbacks = callbacks
        self.options = options
    }

    public func submit(payload: Payload, signals: Signals) throws -> Item<Payload> {
        let decision = try decide(signals: signals, policy: policy)
        let status = status(for: decision.verdict)
        let now = options.clock()
        let item = try store.enqueue(
            Item(
                id: options.idGenerator(),
                payload: payload,
                signals: signals,
                decision: decision,
                status: status,
                createdAt: now,
                updatedAt: now
            )
        )

        if decision.verdict == .autoApply {
            try appendEvent(
                item: item,
                action: .autoApply,
                fromStatus: .pendingReview,
                toStatus: .autoApplied,
                actor: options.autoActor
            )
            callbacks.onAutoApply?(item)
        } else if decision.verdict == .autoReject {
            try appendEvent(
                item: item,
                action: .autoReject,
                fromStatus: .pendingReview,
                toStatus: .autoRejected,
                actor: options.autoActor
            )
            callbacks.onAutoReject?(item)
        }

        return item
    }

    public func approve(id: String, actor: String, note: String? = nil) throws -> Item<Payload> {
        let item = try transition(id: id, action: .approve, toStatus: .approved, actor: actor, note: note)
        callbacks.onApprove?(item)
        return item
    }

    public func editAndApprove(
        id: String,
        payload: Payload,
        actor: String,
        note: String? = nil
    ) throws -> Item<Payload> {
        let item = try transition(id: id, action: .editApprove, toStatus: .edited, actor: actor, note: note) {
            $0.payload = payload
        }
        callbacks.onApprove?(item)
        return item
    }

    public func reject(id: String, actor: String, note: String? = nil) throws -> Item<Payload> {
        let item = try transition(id: id, action: .reject, toStatus: .rejected, actor: actor, note: note)
        callbacks.onReject?(item)
        return item
    }

    public func escalate(id: String, actor: String, note: String? = nil) throws -> Item<Payload> {
        try transition(id: id, action: .escalate, toStatus: .pendingReview, actor: actor, note: note)
    }

    public func pending() throws -> [Item<Payload>] {
        try store.query(statuses: [.pendingReview])
    }

    private func transition(
        id: String,
        action: DecisionAction,
        toStatus: Status,
        actor: String,
        note: String?,
        mutate: ((inout Item<Payload>) -> Void)? = nil
    ) throws -> Item<Payload> {
        guard let current = try store.get(id) else {
            throw ThresholdQueueError.itemNotFound(id)
        }
        let updated = try store.update(id) { item in
            mutate?(&item)
            item.status = toStatus
            item.updatedAt = options.clock()
        }
        try appendEvent(
            item: updated,
            action: action,
            fromStatus: current.status,
            toStatus: toStatus,
            actor: actor,
            note: note
        )
        return updated
    }

    private func appendEvent(
        item: Item<Payload>,
        action: DecisionAction,
        fromStatus: Status,
        toStatus: Status,
        actor: String,
        note: String? = nil
    ) throws {
        try store.appendEvent(
            DecisionEvent(
                itemId: item.id,
                actor: actor,
                action: action,
                fromStatus: fromStatus,
                toStatus: toStatus,
                note: note,
                at: options.clock()
            )
        )
    }

    private func status(for verdict: Verdict) -> Status {
        switch verdict {
        case .autoApply:
            return .autoApplied
        case .autoReject:
            return .autoRejected
        case .routeToHuman:
            return .pendingReview
        }
    }
}
