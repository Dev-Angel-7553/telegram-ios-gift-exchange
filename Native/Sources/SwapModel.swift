import Foundation

public struct SwapGift: Identifiable, Equatable {
    public let id: String
    public let title: String
    public let picture: String?
    public init(id: String, title: String, picture: String? = nil) {
        self.id = id
        self.title = title
        self.picture = picture
    }
}

public struct SwapTerms: Codable, Equatable {
    public var first: [String] = []
    public var second: [String] = []
    public var payer = 0
    public var stars: Int64 = 0
    public var nanoGram: Int64 = 0
    public var hours = 24
    public static let durations = [1, 6, 12, 24, 48, 72]
    public init() {}

    public subscript(_ side: Int) -> [String] {
        get { side == 0 ? first : second }
        set {
            if side == 0 { first = newValue } else { second = newValue }
        }
    }

    static func parse(_ text: String, fractional: Bool) -> Int64? {
        if text.isEmpty { return 0 }
        let parts = text.replacingOccurrences(of: ",", with: ".").components(separatedBy: ".")
        guard parts.count <= (fractional ? 2 : 1),
              parts[0].count <= (fractional ? 6 : 8),
              parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
              parts.contains(where: { !$0.isEmpty }) else { return nil }
        let whole = Int64(parts[0]) ?? 0
        if !fractional { return whole }
        let fraction = parts.count == 2 ? parts[1] : ""
        guard fraction.count <= 9 else { return nil }
        return whole * 1_000_000_000 + (Int64((fraction + "000000000").prefix(9)) ?? 0)
    }

    static func format(_ amount: Int64) -> String {
        let n = amount / 1_000_000_000
        var fraction = String(1_000_000_000 + amount % 1_000_000_000).dropFirst()
        while fraction.last == "0" { fraction = fraction.dropLast() }
        return fraction.isEmpty ? String(n) : "\(n).\(fraction)"
    }

    var payment: String {
        var result: [String] = []
        if stars > 0 { result.append("\(stars) Stars") }
        if nanoGram > 0 { result.append("\(Self.format(nanoGram)) Gram") }
        return result.joined(separator: " + ")
    }
}

public enum SwapStatus: String, Codable {
    case draft, pending, accepted, declined, canceled, expired
}

public struct SwapCommand: Codable, Equatable {
    public enum Operation: String, Codable { case send, counter, accept, cancel, decline }
    public let id: UUID
    public let revision: Int
    public let operation: Operation
    public let terms: SwapTerms
    public init(revision: Int, operation: Operation, terms: SwapTerms, id: UUID = UUID()) {
        self.id = id
        self.revision = revision
        self.operation = operation
        self.terms = terms
    }
}

public enum SwapIssue: String, LocalizedError {
    case changed = "The offer has changed. Refresh and review it again."
    case invalid = "Choose available gifts from both collections."
    case amount = "Check the amount and duration."
    case funds = "Your available balance is too low."
    case expired = "This offer has expired."
    case role = "This action is unavailable for your account."
    public var errorDescription: String? { rawValue }
}

/// The host always supplies the authenticated viewer. Only their balances are exposed.
public struct SwapSnapshot {
    public let revision: Int
    public let viewer: Int
    public let names: [String]
    public let collections: [[SwapGift]]
    public let stars: Int64
    public let nanoGram: Int64
    public let status: SwapStatus
    public let terms: SwapTerms
    public let sender: Int
    public let deadline: Date

    public init(revision: Int, viewer: Int, names: [String], collections: [[SwapGift]],
                stars: Int64, nanoGram: Int64, status: SwapStatus, terms: SwapTerms,
                sender: Int, deadline: Date) throws {
        let ids = collections.flatMap { $0.map(\.id) }
        guard revision >= 0, names.count == 2, collections.count == 2,
              (0...1).contains(viewer), (0...1).contains(sender),
              stars >= 0, nanoGram >= 0, ids.count == Set(ids).count,
              !ids.contains(""), (0...1).contains(terms.payer) else { throw SwapIssue.invalid }
        self.revision = revision
        self.viewer = viewer
        self.names = names
        self.collections = collections
        self.stars = stars
        self.nanoGram = nanoGram
        self.status = status
        self.terms = terms
        self.sender = sender
        self.deadline = deadline
        if status == .pending { try validate(terms, checkFunds: false) }
    }

    func validate(_ t: SwapTerms, checkFunds: Bool = true) throws {
        for side in 0...1 {
            let ids = Set(t[side])
            guard !ids.isEmpty, ids.count == t[side].count,
                  ids.isSubset(of: Set(collections[side].map(\.id))) else { throw SwapIssue.invalid }
        }
        guard SwapTerms.durations.contains(t.hours), (0...1).contains(t.payer),
              (0..<100_000_000).contains(t.stars),
              (0..<1_000_000_000_000_000).contains(t.nanoGram) else { throw SwapIssue.amount }
        if checkFunds && t.payer == viewer && (t.stars > stars || t.nanoGram > nanoGram) {
            throw SwapIssue.funds
        }
    }

    func check(_ command: SwapCommand, at now: Date) throws {
        guard command.revision == revision else { throw SwapIssue.changed }
        if command.operation == .send {
            guard status == .draft else { throw SwapIssue.changed }
            try validate(command.terms)
            return
        }
        guard status == .pending else { throw SwapIssue.changed }
        guard now < deadline else { throw SwapIssue.expired }
        guard (command.operation == .cancel) == (sender == viewer) else { throw SwapIssue.role }
        if command.operation == .counter {
            try validate(command.terms)
        } else {
            guard terms == command.terms else { throw SwapIssue.changed }
            if command.operation == .accept { try validate(terms) }
        }
    }
}
