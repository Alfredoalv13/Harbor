import SwiftUI
import HarborDesign

struct TodayView: View {
    @ObservedObject var store: PhoneStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 30) {
                    if store.sample { SampleBanner() }
                    if case .failed(let m) = store.syncState { Banner(text: m, color: Brand.waiting) }
                    if store.today.isEmpty {
                        AllClear(updated: store.portfolio?.generatedAt)
                    } else {
                        summary
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 24, alignment: .top)], spacing: 30) {
                        ForEach(store.today, id: \.id) { p in
                            NavigationLink(value: p.id) { HarborCardView(p.card) }.buttonStyle(.plain)
                        }
                        }
                        if let t = store.portfolio?.generatedAt {
                            Text("Last change from \(store.portfolio?.macName ?? "your Mac"): \(relative(t))").font(.footnote).foregroundStyle(Brand.mute)
                        }
                    }
                }.padding(.horizontal, 16).padding(.top, 24).padding(.bottom, 24).frame(maxWidth: 1180).frame(maxWidth: .infinity)
            }
            .background(Brand.bg)
            .refreshable { await store.refresh() }
            .navigationTitle("Today")
            .navigationDestination(for: String.self) { ProjectDetailView(store: store, id: $0) }
        }
    }

    private var summary: some View {
        let asks = store.today.reduce(0) { $0 + $1.claudeQuestions }, boxes = store.today.filter { $0.claudeQuestions > 0 }.count
        return HStack {
            Text(asks == 0 ? "Nothing is waiting on an answer" : "\(asks) ask\(asks == 1 ? "" : "s") in \(boxes) box\(boxes == 1 ? "" : "es")").font(HarborFont.display(20)).foregroundStyle(Brand.fg)
            Spacer()
        }.padding(.bottom, -8)
    }
}

struct AllClear: View {
    let updated: Date?
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.seal").font(.system(size: 44)).foregroundStyle(Brand.dirty)
            Text("All clear").font(HarborFont.display(26)).foregroundStyle(Brand.fg)
            Text("Nothing is waiting on you.").foregroundStyle(Brand.mute)
            if let updated { Text("Last change \(relative(updated))").font(.footnote).foregroundStyle(Brand.mute) }
        }.frame(maxWidth: .infinity).padding(.top, 80)
    }
}

struct Banner: View {
    let text: String; let color: Color
    var body: some View {
        Text(text).font(.footnote).frame(maxWidth: .infinity, alignment: .leading).padding(10)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 10)).foregroundStyle(color)
    }
}
struct SampleBanner: View {
    var body: some View { Banner(text: "Showing sample data. Connect your Mac in Settings to see your projects.", color: Brand.accentText) }
}
