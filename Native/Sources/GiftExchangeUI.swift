import UIKit
import SwiftUI
import Combine

@available(iOS 15.0, *)
@MainActor public final class GiftExchangeCoordinator: ObservableObject {
    public typealias Submit = @MainActor (SwapCommand) async throws -> SwapSnapshot
    public typealias Refresh = @MainActor () async throws -> SwapSnapshot

    @Published private(set) var snapshot: SwapSnapshot
    @Published var draft: SwapTerms
    @Published var stars = ""
    @Published var gram = ""
    @Published var editing: Bool
    @Published var message: String?
    @Published private(set) var busy = false
    private let submit: Submit
    private let refresh: Refresh
    private var retry: SwapCommand?
    var switchDemo: ((Int) throws -> SwapSnapshot)?
    private var pictures = [String: UIImage]()

    public init(snapshot: SwapSnapshot, selectedGift: String? = nil,
                refresh: @escaping Refresh, submit: @escaping Submit) {
        self.snapshot = snapshot
        self.refresh = refresh
        self.submit = submit
        editing = snapshot.status == .draft
        var initial = snapshot.terms
        if snapshot.status == .draft {
            initial.payer = snapshot.viewer
            let peer = 1 - snapshot.viewer
            if let slug = selectedGift, snapshot.collections[peer].contains(where: { $0.id == slug }) {
                initial[peer] = [slug]
            }
        }
        draft = initial
        loadFields()
    }

    public func makeController() -> UIViewController {
        UIHostingController(rootView: GiftExchangeView(model: self))
    }

    func image(_ gift: SwapGift) -> UIImage? {
        if let image = pictures[gift.id] { return image }
        guard let string = gift.picture, let data = Data(base64Encoded: string),
              let image = UIImage(data: data) else { return nil }
        pictures[gift.id] = image
        return image
    }

    func loadFields() {
        stars = draft.stars == 0 ? "" : String(draft.stars)
        gram = draft.nanoGram == 0 ? "" : SwapTerms.format(draft.nanoGram)
    }

    func counter() {
        draft = snapshot.terms
        loadFields()
        editing = true
    }

    func termsForReview() throws -> SwapTerms {
        guard let a = SwapTerms.parse(stars, fractional: false),
              let b = SwapTerms.parse(gram, fractional: true) else { throw SwapIssue.amount }
        var copy = draft
        copy.stars = a
        copy.nanoGram = b
        try snapshot.validate(copy)
        return copy
    }

    private func replace(_ next: SwapSnapshot, switching: Bool = false) throws {
        guard next.revision >= snapshot.revision,
              switching || next.viewer == snapshot.viewer else { throw SwapIssue.changed }
        snapshot = next
        draft = next.terms
        editing = next.status == .draft
        loadFields()
        retry = nil
        pictures.removeAll()
    }

    func changeViewer() {
        guard !busy, let change = switchDemo else { return }
        do { try replace(change(1 - snapshot.viewer), switching: true) }
        catch { message = error.localizedDescription }
    }

    func reload() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let next = try await refresh()
            if next.revision > snapshot.revision { try replace(next) }
        } catch { message = error.localizedDescription }
    }

    func perform(_ op: SwapCommand.Operation, terms: SwapTerms, revision: Int) async {
        guard !busy else { return }
        var command = SwapCommand(revision: revision, operation: op, terms: terms)
        if let previous = retry, previous.revision == revision,
           previous.operation == op, previous.terms == terms { command = previous }
        busy = true
        defer { busy = false }
        do {
            try snapshot.check(command, at: Date())
            retry = command
            let next = try await submit(command)
            guard next.revision > revision else { throw SwapIssue.changed }
            try replace(next)
        } catch { message = error.localizedDescription }
    }
}

@available(iOS 15.0, *)
private struct SwapReview: Identifiable {
    let id = UUID()
    let terms: SwapTerms
    let revision: Int
    let operation: SwapCommand.Operation
}

@available(iOS 15.0, *)
@MainActor private struct GiftExchangeView: View {
    @ObservedObject var model: GiftExchangeCoordinator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private enum PaymentField: Hashable { case stars, gram }
    @FocusState private var enteringPayment: PaymentField?
    @State private var review: SwapReview?
    @State private var collection = false
    @State private var swapping = false
    @State private var crossed = false
    @State private var confirmingClose = false
    @State private var clock = Date()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private var state: SwapSnapshot { model.snapshot }
    private var me: Int { state.viewer }
    private var peer: Int { 1 - me }

    var body: some View {
        NavigationView {
            ZStack {
                LinearGradient(colors: [Color.purple.opacity(0.18), Color.cyan.opacity(0.16)],
                               startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 16) {
                        if model.switchDemo != nil {
                            Text(state.names[me]).font(.caption).foregroundColor(.secondary)
                        }
                        if collection {
                            grid(state.collections[me], side: nil)
                        } else if model.editing {
                            editor
                        } else if state.status == .pending {
                            pending
                        } else if state.status == .accepted {
                            if swapping { flight } else { receipt }
                        } else {
                            Text("Offer \(state.status.rawValue)").font(.title2.bold())
                        }
                    }.padding()
                }
                .id("\(state.revision)-\(me)-\(model.editing)-\(collection)-\(swapping)")
                if state.status == .accepted && !swapping && !collection && !reduceMotion {
                    SwapConfetti().allowsHitTesting(false).accessibilityHidden(true)
                }
                if model.busy { ProgressView().padding().background(.regularMaterial, in: Capsule()) }
            }
            .navigationTitle(collection ? "My Gifts" : "Gift Exchange")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.disabled(model.busy)
                }
                ToolbarItem(placement: .primaryAction) {
                    if state.status == .pending {
                        Button { Task { await model.reload() } } label: {
                            Image(systemName: "arrow.clockwise")
                        }.accessibilityLabel("Refresh offer")
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { enteringPayment = nil }
                }
            }
            .disabled(model.busy)
            .interactiveDismissDisabled(model.busy)
        }
        .navigationViewStyle(.stack)
        .onChange(of: state.status) { phase in
            guard phase == .accepted && !reduceMotion else { return }
            crossed = false
            swapping = true
        }
        .onReceive(timer) { date in
            clock = date
            if state.status == .pending && date >= state.deadline && !model.busy {
                model.editing = false
                review = nil
                if date.timeIntervalSince(state.deadline) < 1 { Task { await model.reload() } }
            }
        }
        .sheet(item: $review) { item in reviewSheet(item) }
        .alert("Exchange", isPresented: Binding(get: { model.message != nil },
            set: { if !$0 { model.message = nil } })) {
            Button("OK") { model.message = nil }
        } message: { Text(model.message ?? "") }
        .confirmationDialog(me == state.sender ? "Cancel offer?" : "Decline offer?",
                            isPresented: $confirmingClose, titleVisibility: .visible) {
            Button(me == state.sender ? "Cancel Offer" : "Decline", role: .destructive) {
                let current = state
                Task {
                    await model.perform(current.viewer == current.sender ? .cancel : .decline,
                                        terms: current.terms, revision: current.revision)
                }
            }
            Button("Keep Offer", role: .cancel) {}
        }
    }

    private func tile(_ gift: SwapGift) -> some View {
        ZStack {
            if let image = model.image(gift) {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Color.indigo.opacity(0.18)
                VStack {
                    Image(systemName: "gift.fill")
                    Text(gift.title).font(.caption2).multilineTextAlignment(.center)
                }.padding(4)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .accessibilityElement(children: .ignore).accessibilityLabel(Text(gift.title))
    }

    private func grid(_ gifts: [SwapGift], side: Int?) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(gifts) { gift in
                if let side = side {
                    let chosen = model.draft[side].contains(gift.id)
                    Button {
                        var ids = model.draft[side]
                        if chosen { ids.removeAll { $0 == gift.id } } else { ids.append(gift.id) }
                        model.draft[side] = ids
                    } label: {
                        tile(gift).overlay(RoundedRectangle(cornerRadius: 13)
                            .stroke(chosen ? Color.accentColor : Color.clear, lineWidth: 3))
                            .overlay(alignment: .topLeading) {
                                if chosen {
                                    Image(systemName: "checkmark.circle.fill").foregroundColor(.blue)
                                        .background(Circle().fill(Color.white)).padding(5)
                                }
                            }
                    }.buttonStyle(.plain).accessibilityLabel(Text(gift.title))
                        .accessibilityValue(chosen ? "Selected" : "Not selected")
                } else { tile(gift) }
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach([me, peer], id: \.self) { side in
                HStack {
                    Text(side == me ? "You give" : "You receive").font(.headline)
                    Spacer()
                    Button(model.draft[side].count == state.collections[side].count ? "Clear" : "Select All") {
                        let ids = state.collections[side].map(\.id)
                        model.draft[side] = model.draft[side].count == ids.count ? [] : ids
                    }
                }
                grid(state.collections[side], side: side)
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("Extra payment").font(.headline)
                Picker("Payer", selection: $model.draft.payer) {
                    Text("You pay").tag(me)
                    Text("You request").tag(peer)
                }.pickerStyle(.segmented)
                HStack {
                    Text("Stars")
                    TextField("0", text: $model.stars).keyboardType(.numberPad).focused($enteringPayment, equals: .stars).multilineTextAlignment(.trailing)
                }
                Divider()
                HStack {
                    Text("Gram")
                    TextField("0", text: $model.gram).keyboardType(.decimalPad).focused($enteringPayment, equals: .gram).multilineTextAlignment(.trailing)
                }
                Text("Available: \(state.stars) Stars · \(SwapTerms.format(state.nanoGram)) Gram")
                    .font(.caption).foregroundColor(.secondary)
                Picker("Offer duration", selection: $model.draft.hours) {
                    ForEach(SwapTerms.durations, id: \.self) { hour in Text("\(hour)h").tag(hour) }
                }.pickerStyle(.segmented)
            }.padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
            Button {
                do {
                    review = SwapReview(terms: try model.termsForReview(), revision: state.revision,
                                        operation: state.status == .draft ? .send : .counter)
                } catch { model.message = error.localizedDescription }
            } label: { Text("Review Offer").frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent).controlSize(.large)
            .disabled(model.draft.first.isEmpty || model.draft.second.isEmpty)
            if state.status == .pending { Button("Keep Original Offer") { model.editing = false } }
        }
    }

    private func summary(_ terms: SwapTerms, completed: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach([peer, me], id: \.self) { side in
                let incoming = side == peer
                let title = completed ? (incoming ? "Received" : "Sent") : (incoming ? "You get" : "You give")
                Text(title).font(.headline)
                if terms.payer == side && !terms.payment.isEmpty {
                    Text(terms.payment).font(.subheadline)
                }
                let all = state.collections.flatMap { $0 }
                let selected = terms[side].compactMap { id in all.first { $0.id == id } }
                grid(selected, side: nil)
                Text(selected.map(\.title).joined(separator: ", ")).font(.caption).foregroundColor(.secondary)
                if incoming { Divider() }
            }
        }
    }

    private func reviewSheet(_ item: SwapReview) -> some View {
        ScrollView {
            VStack(spacing: 18) {
                Text(item.operation == .accept ? "Confirm Exchange" : "Review Offer").font(.title2.bold())
                Text("With \(state.names[peer])").foregroundColor(.secondary)
                summary(item.terms)
                Text(item.operation == .accept ? "This exchange can’t be undone." : "Expires in \(item.terms.hours)h")
                Button {
                    review = nil
                    Task { await model.perform(item.operation, terms: item.terms, revision: item.revision) }
                } label: {
                    Text(item.operation == .accept ? "Confirm Exchange" :
                        (item.operation == .counter ? "Send Counteroffer" : "Send Offer")).frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).controlSize(.large)
                Button("Cancel") { review = nil }
            }.padding(24)
        }
    }

    private var pending: some View {
        VStack(spacing: 14) {
            if clock >= state.deadline {
                Text("Offer expired")
            } else {
                Text(me == state.sender ? "Offer sent" : "\(state.names[peer]) sent an offer").font(.headline)
                summary(state.terms)
                HStack {
                    Text("Expires in")
                    Text(state.deadline, style: .timer).monospacedDigit()
                }.font(.caption)
                if me == state.sender {
                    Button("Cancel Offer", role: .destructive) { confirmingClose = true }
                } else {
                    HStack {
                        Button("Decline", role: .destructive) { confirmingClose = true }.buttonStyle(.bordered)
                        Button("Accept") {
                            review = SwapReview(terms: state.terms, revision: state.revision, operation: .accept)
                        }.buttonStyle(.borderedProminent)
                    }
                    Button("Counteroffer") { model.counter() }
                }
                if model.switchDemo != nil {
                    Divider()
                    Button("View as \(state.names[peer])") { model.changeViewer() }
                }
            }
        }.padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
    }

    private var flight: some View {
        VStack(spacing: 20) {
            HStack {
                Text("You")
                Spacer()
                Text(state.names[peer])
            }.font(.headline)
            GeometryReader { proxy in
                ForEach([me, peer], id: \.self) { side in
                    let sign: CGFloat = side == me ? -1 : 1
                    let gifts = state.collections.flatMap { $0 }
                    if let id = state.terms[side].first, let gift = gifts.first(where: { $0.id == id }) {
                        tile(gift).frame(width: 84, height: 84)
                            .position(x: proxy.size.width / 2 + sign * (crossed ? -1 : 1) * (proxy.size.width / 2 - 46),
                                      y: 112 + sign * 50)
                    }
                }
            }.frame(height: 224)
            Text("Exchanging gifts").font(.headline)
        }.padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28))
        .task {
            try? await Task.sleep(nanoseconds: 80_000_000)
            withAnimation(.easeInOut(duration: 0.9)) { crossed = true }
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            withAnimation(.easeOut(duration: 0.2)) { swapping = false }
        }
    }

    private var receipt: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundColor(.green)
            Text("Gifts exchanged").font(.title2.bold())
            summary(state.terms, completed: true)
            Button("View My Gifts") { collection = true }.buttonStyle(.borderedProminent)
        }.padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
    }
}

@available(iOS 15.0, *)
private struct SwapConfetti: View {
    @State private var start = Date()
    @State private var finished = false
    var body: some View {
        Group {
            if !finished {
                TimelineView(.animation) { frame in
                    Canvas { context, size in
                        let elapsed = frame.date.timeIntervalSince(start)
                        let colors: [Color] = [.pink, .yellow, .mint, .blue, .orange, .purple]
                        for index in 0..<90 {
                            let t = elapsed - Double(index % 10) * 0.02
                            if t < 0 { continue }
                            let sign = index % 2 == 0 ? 1.0 : -1.0
                            let speed = Double(110 + index * 137 % 420)
                            let half = Double(size.width) / 2
                            let x = half + sign * (half - speed * (1 - exp(-t)))
                            let y = Double(size.height) * 0.62 - Double(420 + index * 73 % 420) * t + 590 * t * t
                            var layer = context
                            layer.translateBy(x: CGFloat(x), y: CGFloat(y))
                            layer.rotate(by: .radians(t * 11 + Double(index)))
                            layer.opacity = max(0, min(0.9, (1.7 - t) * 2))
                            let rect = CGRect(x: -4, y: -2, width: 8, height: CGFloat(1 + abs(cos(15*t)) * 3))
                            layer.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(colors[index % colors.count]))
                        }
                    }
                }
            }
        }.task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            finished = true
        }
    }
}
