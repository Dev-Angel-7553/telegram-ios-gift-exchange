#if targetEnvironment(simulator) || EXCHANGE_DEMO
import Foundation

/// A temporary two-person session for one preview. No network or account writes.
final class SwapSession {
    private var groups: [[SwapGift]]
    private var stars: [Int64] = [1840, 2950]
    private var gram: [Int64] = [18_500_000_000, 42_000_000_000]
    private var revision = 0
    private var status = SwapStatus.draft
    private var terms = SwapTerms()
    private var sender = 0
    private var deadline = Date.distantFuture
    private var last: (Int, SwapCommand)?

    init(first: [SwapGift], second: [SwapGift]) {
        groups = [first, second]
    }

    func read(_ side: Int, at now: Date = Date()) throws -> SwapSnapshot {
        guard (0...1).contains(side) else { throw SwapIssue.role }
        if status == .pending && now >= deadline {
            revision += 1
            status = .expired
        }
        return try SwapSnapshot(revision: revision, viewer: side, names: ["Alex", "Luna"],
            collections: groups, stars: stars[side], nanoGram: gram[side], status: status,
            terms: terms, sender: sender, deadline: deadline)
    }

    func apply(_ action: SwapCommand, side: Int, at now: Date = Date()) throws -> SwapSnapshot {
        let current = try read(side, at: now)
        if let (actor, prior) = last, prior.id == action.id {
            guard actor == side && action == prior else { throw SwapIssue.changed }
            return current
        }
        try current.check(action, at: now)
        switch action.operation {
        case .send, .counter:
            sender = side
            terms = action.terms
            deadline = now.addingTimeInterval(Double(terms.hours) * 3600)
            status = .pending
        case .decline: status = .declined
        case .cancel: status = .canceled
        case .accept:
            let payer = terms.payer
            try read(payer, at: now).validate(terms)
            let outgoing = (0...1).map { side in
                groups[side].filter { terms[side].contains($0.id) }
            }
            groups = (0...1).map { side in
                outgoing[1-side] + groups[side].filter { !terms[side].contains($0.id) }
            }
            stars[payer] -= terms.stars
            stars[1-payer] += terms.stars
            gram[payer] -= terms.nanoGram
            gram[1-payer] += terms.nanoGram
            status = .accepted
        }
        revision += 1
        last = (side, action)
        return try read(side, at: now)
    }
}
#endif
