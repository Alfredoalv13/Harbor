import SwiftUI
import WebKit
import HarborSync
import HarborDesign

private func kindColor(_ k: ChangeKind) -> Color {
    switch k {
    case .feature: Brand.accentText; case .fix: Brand.ci; case .improvement: Brand.pr; case .design: Brand.tasks; case .release: Brand.dirty
    case .marketing, .decision: Brand.waiting; case .website: Brand.pr; case .legal, .docs, .infra, .other: Brand.mute
    }
}
private func symbol(_ k: ChangeKind) -> String {
    switch k {
    case .feature: "sparkles"; case .fix: "ant"; case .improvement: "arrow.up.right.circle"; case .design: "paintbrush"; case .release: "shippingbox"; case .legal: "doc.text"
    case .website: "globe"; case .docs: "book"; case .infra: "gearshape.2"; case .marketing: "megaphone"; case .decision: "signpost.right"; case .other: "circle.dashed"
    }
}

/// The app's change log: where it stands, then every entry newest first, grouped by day. Read-only on the phone.
struct ChangeLogPane: View {
    let docs: AppDocsSnapshot?; let app: String
    @State private var filter: ChangeKind?
    @State private var open: Set<String> = []

    private var all: [ChangeEvent] { docs?.changes ?? [] }
    private var shown: [ChangeEvent] { all.filter { filter == nil || $0.kind == filter } }
    private var days: [(day: Date, items: [ChangeEvent])] {
        let g = Dictionary(grouping: shown) { Calendar.current.startOfDay(for: $0.date ?? .distantPast) }
        return g.keys.sorted(by: >).map { ($0, g[$0]!) }
    }

    var body: some View {
        if all.isEmpty { empty } else {
            summary
            chips
            ForEach(days, id: \.day) { d in
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(dayTitle(d.day))
                    Card { ForEach(Array(d.items.enumerated()), id: \.element.id) { i, e in if i > 0 { Divider().overlay(Brand.line) }; row(e) } }
                }
            }
            if let t = docs?.changeTotal, t > all.count { Text("Showing the newest \(all.count) of \(t). The rest are on your Mac.").font(.footnote).foregroundStyle(Brand.mute) }
        }
    }

    private var empty: some View {
        Card {
            Image(systemName: "list.bullet.rectangle").font(.system(size: 24)).foregroundStyle(Brand.accentText)
            Text("No changes logged for \(app) yet").font(.system(size: 16, weight: .bold)).foregroundStyle(Brand.fg)
            Text("When Claude or you change this app and log it on your Mac, the entries show up here after the next sync.").font(.system(size: 14)).foregroundStyle(Brand.mute)
        }
    }

    private var summary: some View {
        let version = all.first { !($0.version ?? "").isEmpty }
        let week = Date().addingTimeInterval(-7 * 86_400), fortnight = Date().addingTimeInterval(-14 * 86_400)
        let flagged = all.filter { ["blocked", "needs review"].contains(($0.status ?? "").lowercased()) && ($0.date ?? .distantPast) > fortnight }.count
        return Card {
            HStack(alignment: .top, spacing: 12) {
                stat("Latest version", version?.version.map { "v\($0)" } ?? "Not logged")
                stat("Last change", all.first?.date.map { $0.formatted(.relative(presentation: .named)) } ?? "Unknown")
                stat("7 days", "\(all.filter { ($0.date ?? .distantPast) > week }.count)")
                stat("Flagged", "\(flagged)", warn: flagged > 0)
            }
        }
    }
    private func stat(_ label: String, _ value: String, warn: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased()).font(.system(size: 9.5, design: .monospaced)).foregroundStyle(Brand.mute).lineLimit(1).minimumScaleFactor(0.7)
            Text(value).font(.system(size: 15, weight: .heavy)).foregroundStyle(warn ? Brand.ci : Brand.fg).lineLimit(2).minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var chips: some View {
        let counts = Dictionary(grouping: all, by: \.kind).mapValues(\.count)
        let present = ChangeKind.allCases.filter { counts[$0] != nil }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip("All \(all.count)", on: filter == nil) { filter = nil }
                ForEach(present, id: \.self) { k in chip("\(k.title) \(counts[k]!)", on: filter == k) { filter = k } }
            }
        }
    }
    private func chip(_ t: String, on: Bool, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Text(t).font(.system(size: 13, weight: .bold)).padding(.horizontal, 12).frame(minHeight: 36)
                .background(on ? Brand.accent : Brand.panel, in: Capsule()).overlay(Capsule().stroke(on ? .clear : Brand.line)).foregroundStyle(on ? Brand.onAccent : Brand.mute)
        }.buttonStyle(.plain)
    }

    private func row(_ e: ChangeEvent) -> some View {
        let k = e.kind, expanded = open.contains(e.id)
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol(k)).font(.system(size: 14, weight: .semibold)).foregroundStyle(kindColor(k)).frame(width: 32, height: 32).background(kindColor(k).opacity(0.15), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 4) {
                Text(e.event).font(.system(size: 15, weight: .bold)).foregroundStyle(Brand.fg).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    if let v = e.version, !v.isEmpty { pill("v" + (v.hasPrefix("v") ? String(v.dropFirst()) : v), Brand.dirty) }
                    if let s = e.status, !["done", ""].contains(s.lowercased()) { pill(s, s.lowercased() == "blocked" ? Brand.ci : Brand.waiting) }
                }
                if let d = e.details, !d.isEmpty { Text(d).font(.system(size: 13)).foregroundStyle(Brand.mute).lineLimit(expanded ? nil : 3).fixedSize(horizontal: false, vertical: true) }
                Text("\(k.title) · \(e.actor)\(e.date.map { " · " + $0.formatted(date: .omitted, time: .shortened) } ?? "")").font(.system(size: 12)).foregroundStyle(Brand.mute)
            }
            Spacer(minLength: 0)
        }.contentShape(Rectangle()).frame(minHeight: 44).onTapGesture { if expanded { open.remove(e.id) } else { open.insert(e.id) } }
    }
    private func pill(_ t: String, _ c: Color) -> some View { Text(t).font(.system(size: 10.5, weight: .bold)).padding(.horizontal, 8).padding(.vertical, 3).background(c.opacity(0.16), in: Capsule()).foregroundStyle(c) }

    private func dayTitle(_ d: Date) -> String {
        if d == .distantPast { return "Undated" }
        if Calendar.current.isDateInToday(d) { return "Today" }
        if Calendar.current.isDateInYesterday(d) { return "Yesterday" }
        return d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
    }
}

enum DocKind {
    case product, pitch
    var title: String { self == .product ? "Product doc" : "Founder's pitch" }
    var symbol: String { self == .product ? "doc.text" : "person.wave.2" }
}

/// The product doc or founder's pitch. A card on the page; the document itself opens full screen, where it can scroll and zoom like any web page.
struct DocPane: View {
    let kind: DocKind; let docs: AppDocsSnapshot?; let app: String
    @State private var reading = false

    private var content: String? { kind == .product ? docs?.product : docs?.pitch }
    private var updated: Date? { (kind == .product ? docs?.productAt : docs?.pitchAt).flatMap { ISO8601DateFormatter().date(from: $0) } }

    var body: some View {
        Card {
            Image(systemName: kind.symbol).font(.system(size: 24)).foregroundStyle(Brand.accentText)
            if let content {
                Text("\(kind.title) for \(app)").font(.system(size: 16, weight: .bold)).foregroundStyle(Brand.fg)
                if let u = updated { Text("Updated \(u.formatted(.relative(presentation: .named)))").font(.system(size: 13)).foregroundStyle(Brand.mute) }
                Text(preview(content)).font(.system(size: 14)).foregroundStyle(Brand.mute).lineLimit(4)
                Button { reading = true } label: {
                    Label("Read", systemImage: "book").font(.system(size: 15, weight: .bold)).frame(maxWidth: .infinity, minHeight: 44).background(Brand.accent, in: Capsule()).foregroundStyle(Brand.onAccent)
                }.buttonStyle(.plain)
            } else if kind == .pitch, docs?.pitchTooLarge == true {
                Text("The founder's pitch is too large to sync").font(.system(size: 16, weight: .bold)).foregroundStyle(Brand.fg)
                Text("It is on your Mac. Pitches over 600 KB stay there; remove large images from the file to sync it.").font(.system(size: 14)).foregroundStyle(Brand.mute)
            } else {
                Text("No \(kind.title.lowercased()) for \(app) yet").font(.system(size: 16, weight: .bold)).foregroundStyle(Brand.fg)
                Text("Create it on your Mac (Harbor > the app > \(kind.title) > Copy prompt). It shows up here after the next sync.").font(.system(size: 14)).foregroundStyle(Brand.mute)
            }
        }
        .sheet(isPresented: $reading) { if let content { DocReader(kind: kind, title: "\(app): \(kind.title)", content: content) } }
    }

    /// First readable line of the document, without Markdown or HTML noise.
    private func preview(_ s: String) -> String {
        if kind == .pitch {
            let text = s.replacingOccurrences(of: #"(?s)<(script|style)[^>]*>.*?</\1>"#, with: " ", options: .regularExpression)
                .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression).replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            return String(text.trimmingCharacters(in: .whitespaces).prefix(220))
        }
        let prose = s.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .first { l in l.count > 30 && !l.hasPrefix("|") && !l.hasPrefix("#") && !l.hasPrefix("-") && !l.hasPrefix(">") && !l.hasPrefix("```") && !l.hasPrefix("1.") } ?? ""
        return prose.replacingOccurrences(of: "*", with: "").replacingOccurrences(of: "`", with: "")
    }
}

struct DocReader: View {
    let kind: DocKind; let title: String; let content: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            DocWebView(html: kind == .product ? MiniMarkdown.page(MiniMarkdown.html(content)) : DocSandbox.harden(content), scripts: kind == .pitch)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(title)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// Shows a document held in memory. The product doc runs no scripts; the pitch keeps its own (tabs, search) but cannot reach the app or the network, and links open in the browser.
struct DocWebView {
    let html: String; let scripts: Bool
    func configure() -> WKWebViewConfiguration { let c = WKWebViewConfiguration(); c.defaultWebpagePreferences.allowsContentJavaScript = scripts; return c }

    final class Guard: NSObject, WKNavigationDelegate {
        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            switch DocSandbox.decide(url: a.request.url, userTappedLink: a.navigationType == .linkActivated) {
            case .allow: decisionHandler(.allow)
            case .openExternally: if let u = a.request.url { open(u) }; decisionHandler(.cancel)
            case .cancel: decisionHandler(.cancel)
            }
        }
        private func open(_ u: URL) {
            #if os(iOS)
            UIApplication.shared.open(u)
            #else
            NSWorkspace.shared.open(u)
            #endif
        }
    }
}

#if os(iOS)
extension DocWebView: UIViewRepresentable {
    func makeCoordinator() -> Guard { Guard() }
    func makeUIView(context: Context) -> WKWebView {
        let v = WKWebView(frame: .zero, configuration: configure()); v.navigationDelegate = context.coordinator
        v.isOpaque = false; v.backgroundColor = .clear; v.loadHTMLString(html, baseURL: URL(string: "about:blank")); return v
    }
    func updateUIView(_ v: WKWebView, context: Context) {}
}
#else
extension DocWebView: NSViewRepresentable {
    func makeCoordinator() -> Guard { Guard() }
    func makeNSView(context: Context) -> WKWebView {
        let v = WKWebView(frame: .zero, configuration: configure()); v.navigationDelegate = context.coordinator
        v.loadHTMLString(html, baseURL: URL(string: "about:blank")); return v
    }
    func updateNSView(_ v: WKWebView, context: Context) {}
}
#endif
