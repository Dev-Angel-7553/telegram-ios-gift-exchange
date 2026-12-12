#if targetEnvironment(simulator) || EXCHANGE_DEMO
import UIKit

@available(iOS 15.0, *)
@MainActor enum ExchangePreview {
    static func make(slug: String) -> UIViewController? {
        let samples = ExchangeSamples.gifts
        var first = Array(samples.prefix(12))
        var second = Array(samples.dropFirst(12))
        if let index = first.firstIndex(where: { $0.id == slug }) {
            second.insert(first.remove(at: index), at: 0)
        } else if !second.contains(where: { $0.id == slug }) {
            second.insert(SwapGift(id: slug, title: slug), at: 0)
        }
        let session = SwapSession(first: first, second: second)
        var side = 0
        guard let initial = try? session.read(side) else { return nil }
        let coordinator = GiftExchangeCoordinator(snapshot: initial, selectedGift: slug,
            refresh: { try session.read(side) },
            submit: { command in try session.apply(command, side: side) })
        coordinator.switchDemo = { viewer in
            let snapshot = try session.read(viewer)
            side = viewer
            return snapshot
        }
        return coordinator.makeController()
    }
}
#endif
