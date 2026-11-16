import SwiftUI
import HarborDesign
import HarborMarketing

/// The recording queue: next ideas to record, the brief on a teleprompter, the file name to use, and the raw clip folder.
struct RecordTab: View {
    @ObservedObject var mk: MarketingModel
    @State private var selected: String?
    @State private var prompting: String?
    private var queue: [Idea] { RecordingQueue.queue(mk.data) }
    private var current: Idea? { queue.first { $0.id == selected } ?? queue.first }

    var body: some View {
        if queue.isEmpty {
            MKPanel { VStack(alignment: .leading, spacing: 6) {
                Text("Nothing in the queue").font(.system(size: 15, weight: .bold)).foregroundStyle(HarborColor.text)
                MKEmpty(text: "Set an idea's status to Ready in the Library and it lands here. Ideas on HOLD are never queued.")
            } }
        } else {
            HStack(alignment: .top, spacing: 14) {
                ScrollView { LazyVStack(spacing: 8) { ForEach(Array(queue.enumerated()), id: \.element.id) { n, i in queueRow(n, i) } } }.frame(width: 340)
                if let i = current { ScrollView { Detail(mk: mk, idea: i, prompt: { prompting = i.id }).padding(.bottom, 8) } }
            }
            .sheet(item: Binding(get: { prompting.map { Wrapped(id: $0) } }, set: { prompting = $0?.id })) { w in
                if let i = mk.data.idea(w.id) { Teleprompter(idea: i) }
            }
        }
    }


    private func queueRow(_ n: Int, _ i: Idea) -> some View {
        let on = current?.id == i.id
        return HStack(spacing: 10) {
            Text("\(n + 1)").font(HarborFont.mono(12)).foregroundStyle(HarborColor.textSecondary).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(i.id).font(HarborFont.mono(11)).foregroundStyle(HarborColor.accentText)
                Text(i.hook).font(.system(size: 13, weight: .semibold)).foregroundStyle(HarborColor.text).lineLimit(2).multilineTextAlignment(.leading)
                if i.verify { SignalPill("VERIFY", color: HarborColor.waiting) }
            }
            Spacer(minLength: 4)
            VStack(spacing: 2) {
                Button { mk.edit { $0.moveInQueue(i.id, by: -1) } } label: { Image(systemName: "chevron.up") }.disabled(n == 0)
                Button { mk.edit { $0.moveInQueue(i.id, by: 1) } } label: { Image(systemName: "chevron.down") }.disabled(n == queue.count - 1)
            }.buttonStyle(.plain).foregroundStyle(HarborColor.textSecondary)
        }
        .padding(10).background(on ? HarborColor.surfaceRaised : HarborColor.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? HarborColor.accent : HarborColor.line)).contentShape(Rectangle()).onTapGesture { selected = i.id }
    }

    private struct Detail: View {
        @ObservedObject var mk: MarketingModel; let idea: Idea; let prompt: () -> Void
        private var name: String { RecordingQueue.fileName(idea) }
        private var url: URL { RecordingQueue.rawURL(idea) }
        private var clips: [(take: Int, name: String)] { RecordingQueue.clips(for: idea) }
        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                MKPanel(title: "\(idea.id) · \(idea.category.title.uppercased()) · \(idea.language.title.uppercased())") {
                    Text(idea.hook).font(HarborFont.display(22)).foregroundStyle(HarborColor.text)
                    if idea.verify { Label("VERIFY: a claim in this idea needs checking before you record it.", systemImage: "exclamationmark.triangle.fill").font(.system(size: 12.5)).foregroundStyle(HarborColor.waiting) }
                    Text(idea.brief).font(.system(size: 14)).foregroundStyle(HarborColor.text).textSelection(.enabled)
                    if !idea.proof.isEmpty { Label(idea.proof, systemImage: "rectangle.on.rectangle").font(.system(size: 13, weight: .semibold)).foregroundStyle(HarborColor.accentText) }
                    HStack { Button { prompt() } label: { Label("Teleprompter", systemImage: "play.rectangle") }.buttonStyle(HarborButtonStyle()); CopyButton(text: idea.hook + "\n\n" + idea.brief, label: "Copy brief") }
                }
                MKPanel(title: "FILE NAME FOR TAKE \(RecordingQueue.nextTake(idea))") {
                    Text(name).font(HarborFont.mono(13)).foregroundStyle(HarborColor.text).textSelection(.enabled)
                    HStack { CopyButton(text: name, label: "Copy file name"); CopyButton(text: url.path, label: "Copy path") }
                    Text("Save the raw clip to ~/Desktop/HarborContent/raw/").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
                    HStack {
                        Button { revealFolder() } label: { Label("Open raw folder", systemImage: "folder") }.buttonStyle(HarborButtonStyle(primary: false))
                        if FileManager.default.fileExists(atPath: url.path) { Button { NSWorkspace.shared.open(url) } label: { Label("Open this clip", systemImage: "film") }.buttonStyle(HarborButtonStyle(primary: false)) }
                    }
                }
                MKPanel(title: "RAW CLIPS FOUND", trailing: AnyView(Button("Check folder") { mk.objectWillChange.send() }.buttonStyle(.plain).foregroundStyle(HarborColor.accentText))) {
                    if clips.isEmpty { MKEmpty(text: "No \(idea.id)_… clip in the raw folder yet.") }
                    ForEach(clips, id: \.name) { c in
                        HStack {
                            Button { NSWorkspace.shared.open(RecordingQueue.rawFolder().appendingPathComponent(c.name)) } label: { Label(c.name, systemImage: "film") }.buttonStyle(.plain).foregroundStyle(HarborColor.accentText)
                            Spacer(); if idea.takes.contains(where: { $0.n == c.take }) { SignalPill("Logged", color: HarborColor.dirty) }
                        }
                    }
                    Button { logClips() } label: { Label("Mark recorded", systemImage: "checkmark.circle") }.buttonStyle(HarborButtonStyle())
                    Text(clips.isEmpty ? "Marks \(idea.id) as recorded (take \(RecordingQueue.nextTake(idea))) even if the clip is not in the folder yet." : "Logs every clip above as a take and moves \(idea.id) to Recorded.")
                        .font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
                }
            }
        }
        private func revealFolder() {
            let f = RecordingQueue.rawFolder(); try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true); NSWorkspace.shared.open(f)
        }
        private func logClips() {
            let found = clips, now = Date()
            mk.edit { d in
                if found.isEmpty { d.recordTake(idea: idea.id, take: Take(n: RecordingQueue.nextTake(idea), file: name, at: now)) }
                for c in found { d.recordTake(idea: idea.id, take: Take(n: c.take, file: c.name, at: now)) }
            }
        }
    }
}

/// Big readable text that scrolls by itself. Space starts and stops it.
struct Teleprompter: View {
    let idea: Idea
    @Environment(\.dismiss) private var dismiss
    @State private var size = 44.0
    @State private var speed = 40.0
    @State private var offset = 0.0
    @State private var running = false
    @State private var mirrored = false
    private let tick = Timer.publish(every: 1.0 / 30, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                VStack(alignment: .leading, spacing: size * 0.8) {
                    Text(idea.hook).font(.system(size: size * 1.15, weight: .heavy))
                    Text(idea.brief).font(.system(size: size, weight: .semibold))
                    if !idea.proof.isEmpty { Text("ON SCREEN: " + idea.proof).font(.system(size: size * 0.7, weight: .bold)).foregroundStyle(Color(boxHex: 0xFB923C)) }
                    Text("— end —").font(.system(size: size * 0.6)).foregroundStyle(.gray)
                }
                .foregroundStyle(.white).frame(width: geo.size.width - 80, alignment: .leading).padding(.horizontal, 40)
                .offset(y: geo.size.height * 0.35 - offset).scaleEffect(x: mirrored ? -1 : 1, y: 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).clipped()
                Rectangle().fill(Color(boxHex: 0xF97316).opacity(0.5)).frame(height: 2).offset(y: geo.size.height * 0.35)   // the reading line
            }.background(Color.black)
            HStack(spacing: 18) {
                Button { running.toggle() } label: { Label(running ? "Pause" : "Start", systemImage: running ? "pause.fill" : "play.fill") }.keyboardShortcut(.space, modifiers: []).buttonStyle(HarborButtonStyle())
                Button("Top") { offset = 0; running = false }.buttonStyle(HarborButtonStyle(primary: false))
                Label("Speed", systemImage: "gauge.with.dots.needle.33percent"); Slider(value: $speed, in: 10...140).frame(width: 130)
                Label("Size", systemImage: "textformat.size"); Slider(value: $size, in: 28...90).frame(width: 130)
                Toggle("Mirror", isOn: $mirrored)
                Spacer(); Button("Close") { dismiss() }.buttonStyle(HarborButtonStyle(primary: false)).keyboardShortcut(.cancelAction)
            }.padding(14).background(HarborColor.canvas)
        }
        .frame(minWidth: 900, minHeight: 620)
        .onReceive(tick) { _ in if running { offset += speed / 30 } }
    }
}
