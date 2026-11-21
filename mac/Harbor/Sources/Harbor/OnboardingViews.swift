import SwiftUI
import HarborDesign

/// Everything the first-run experience draws: welcome, depth picker, the tour, and the skip dialog.
/// It sits on top of the whole window. Coach steps leave the rest of the app clickable so the "Try it" hints work.
struct OnboardingOverlay: View {
    @ObservedObject var onboarding: OnboardingController

    var body: some View {
        ZStack {
            switch onboarding.screen {
            case .welcome: WelcomeScreen(c: onboarding).transition(.opacity)
            case .depth: DepthScreen(c: onboarding).transition(.opacity)
            case .tour: if let step = onboarding.currentStep { TourLayer(c: onboarding, step: step).transition(.opacity) }
            case nil: EmptyView()
            }
            if onboarding.leaveOpen { LeaveDialog(c: onboarding).transition(.opacity) }
        }
        .animation(.easeInOut(duration: 0.18), value: onboarding.screen)
        .animation(.easeInOut(duration: 0.18), value: onboarding.leaveOpen)
        .onExitCommand { onboarding.leaveOpen ? onboarding.keepGoing() : onboarding.requestLeave() }
    }
}

// MARK: - Shared pieces

private func eyebrow(_ text: String) -> some View {
    Text(text).font(HarborFont.mono(11, weight: .bold)).tracking(1).foregroundStyle(HarborColor.accentText)
}

private struct StepDots: View {
    let count: Int, current: Int
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                Capsule().fill(i == current ? HarborColor.accent : HarborColor.line).frame(width: i == current ? 22 : 8, height: 8)
            }
        }.accessibilityLabel("Step \(current + 1) of \(count)")
    }
}

private struct HarborMark: View {
    var size: CGFloat = 30
    var body: some View {
        ZStack {
            Circle().fill(Color(boxHex: 0xF59E0B)).frame(width: size * 0.3, height: size * 0.3).offset(y: -size * 0.14)
            Capsule().fill(Color(boxHex: 0x2A7DA8)).frame(width: size * 0.9, height: size * 0.08).offset(y: size * 0.14)
            Capsule().fill(Color(boxHex: 0x1E5F85)).frame(width: size * 0.9, height: size * 0.08).offset(y: size * 0.3)
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

private struct OnbCard<Content: View>: View {
    var highlighted = false
    @ViewBuilder var content: Content
    var body: some View {
        content.padding(22).frame(maxWidth: .infinity, alignment: .leading)
            .background(HarborColor.surface, in: RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous).stroke(highlighted ? HarborColor.accent : HarborColor.line, lineWidth: highlighted ? 2 : 1))
    }
}

// MARK: - Welcome

private struct WelcomeScreen: View {
    @ObservedObject var c: OnboardingController
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 10) { HarborMark(); eyebrow("WELCOME TO HARBOR") }
                Text("Every project you build, in one view.").font(HarborFont.display(52)).foregroundStyle(HarborColor.text).fixedSize(horizontal: false, vertical: true)
                Text("Harbor shows the real status of everything you are working on: commits, pull requests, open tasks, questions Claude is waiting on, revenue and traffic. It runs on your Mac and only ever reads.")
                    .font(.system(size: 17)).foregroundStyle(HarborColor.textSecondary).lineSpacing(3).frame(maxWidth: 500, alignment: .leading)
                HStack(spacing: 8) { ForEach(["Keys stay in your Keychain", "Nothing is uploaded", "Open source, MIT"], id: \.self) { pill($0) } }
                HStack(spacing: 12) {
                    Button("Take the tour") { c.chooseDepth() }.buttonStyle(HarborButtonStyle()).keyboardShortcut(.defaultAction)
                    Button("Try it with sample data") { c.trySampleData() }.buttonStyle(HarborButtonStyle(primary: false))
                }.padding(.top, 6)
                HStack(spacing: 12) {
                    Button("Skip setup, I will explore") { c.requestLeave() }.buttonStyle(.plain).font(.system(size: 14, weight: .semibold)).foregroundStyle(HarborColor.text)
                    Text("You can replay this any time from Help, Harbor tour.").font(.system(size: 13)).foregroundStyle(HarborColor.textSecondary)
                }
            }
            .padding(.leading, 72).padding(.trailing, 40).frame(maxWidth: .infinity, alignment: .leading)
            IslandArt().frame(width: 460).padding(.vertical, 40).padding(.trailing, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(HarborColor.canvas.ignoresSafeArea())
    }
    private func pill(_ t: String) -> some View {
        Text(t).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(HarborColor.text).padding(.horizontal, 12).padding(.vertical, 7)
            .background(HarborColor.surface, in: Capsule()).overlay(Capsule().stroke(HarborColor.line))
    }
}

/// A small sea with five islands, drawn from shapes so it follows the app's palette and needs no assets.
private struct IslandArt: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color(boxHex: 0x1B4F6E))
                Circle().fill(Color(boxHex: 0xF5B544)).frame(width: w * 0.24).position(x: w * 0.78, y: h * 0.17)
                ForEach([0.36, 0.5, 0.78, 0.9], id: \.self) { y in
                    Capsule().fill(Color(boxHex: 0x2A7DA8).opacity(0.6)).frame(width: w * 0.8, height: 5).position(x: w * 0.5, y: h * y)
                }
                island(w * 0.32, h * 0.42, 0.42, Color(boxHex: 0xF97316), badge: Color(boxHex: 0xF5B544), w: w, h: h)
                island(w * 0.72, h * 0.62, 0.34, Color(boxHex: 0xE0475B), badge: nil, w: w, h: h)
                island(w * 0.28, h * 0.74, 0.30, Color(boxHex: 0xB45309), badge: Color(boxHex: 0x6EA8FF), w: w, h: h)
                island(w * 0.7, h * 0.86, 0.36, Color(boxHex: 0xD4506A), badge: nil, w: w, h: h)
                island(w * 0.8, h * 0.38, 0.2, Color(boxHex: 0xE8794B), badge: nil, w: w, h: h)
            }
        }.accessibilityLabel("Illustration: five projects as islands in a sea").accessibilityElement(children: .ignore)
    }
    private func island(_ x: CGFloat, _ y: CGFloat, _ scale: CGFloat, _ color: Color, badge: Color?, w: CGFloat, h: CGFloat) -> some View {
        let s = w * scale
        return ZStack {
            Ellipse().fill(Color(boxHex: 0xF4E4C8)).frame(width: s * 1.1, height: s * 0.42).offset(y: s * 0.2)
            RoundedRectangle(cornerRadius: s * 0.24, style: .continuous).fill(color).frame(width: s * 0.78, height: s * 0.66).offset(y: -s * 0.12)
            if let badge { Circle().fill(badge).frame(width: s * 0.15).offset(x: s * 0.34, y: -s * 0.42) }
        }.position(x: x, y: y)
    }
}

// MARK: - Depth

private struct DepthScreen: View {
    @ObservedObject var c: OnboardingController
    enum Choice { case full, essentials, connect }
    @State private var choice: Choice = .full

    var body: some View {
        VStack(spacing: 28) {
            VStack(spacing: 10) {
                eyebrow("BEFORE WE START")
                Text("How much do you want to see?").font(HarborFont.display(40)).foregroundStyle(HarborColor.text)
                Text("Pick a length. Each step is one screen, and you can leave at any time.").font(.system(size: 16)).foregroundStyle(HarborColor.textSecondary)
            }
            HStack(alignment: .top, spacing: 18) {
                option(.full, "Full tour", "Every section in 10 short steps: the three Landscape views, Home, Apps, Tasks, Marketing, Connections, iPhone and agents.", "10 STEPS", recommended: true)
                option(.essentials, "Essentials", "Landscape, Home, Apps, Tasks and Connections. Skips Marketing, iPhone and agents. Come back to them later.", "5 STEPS")
                option(.connect, "Just connect", "Skip the tour and go straight to choosing your projects folder and connecting GitHub, Stripe and the rest.", "SETUP ONLY")
            }.frame(maxWidth: 980)
            HStack {
                Button("Back") { c.back() }.buttonStyle(HarborButtonStyle(primary: false))
                Spacer()
                Text("Replay any chapter later from Help, Harbor tour.").font(.system(size: 13)).foregroundStyle(HarborColor.textSecondary)
                Spacer()
                Button(primaryLabel) { go() }.buttonStyle(HarborButtonStyle()).keyboardShortcut(.defaultAction)
            }.frame(maxWidth: 980)
        }
        .padding(40).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(HarborColor.canvas.ignoresSafeArea())
    }
    private var primaryLabel: String { switch choice { case .full: "Start the full tour"; case .essentials: "Start Essentials"; case .connect: "Go to setup" } }
    private func go() { switch choice { case .full: c.begin(.full); case .essentials: c.begin(.essentials); case .connect: c.connectOnly() } }
    private func option(_ id: Choice, _ title: String, _ body: String, _ meta: String, recommended: Bool = false) -> some View {
        Button { choice = id } label: {
            OnbCard(highlighted: choice == id) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack { Text(title).font(HarborFont.display(24)).foregroundStyle(HarborColor.text); Spacer()
                        if recommended { Text("Recommended").font(.system(size: 11.5, weight: .bold)).foregroundStyle(HarborColor.onAccent).padding(.horizontal, 9).padding(.vertical, 4).background(HarborColor.accent, in: Capsule()) } }
                    Text(body).font(.system(size: 14)).foregroundStyle(HarborColor.textSecondary).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Text(meta).font(HarborFont.mono(11.5, weight: .bold)).foregroundStyle(HarborColor.textSecondary)
                }.frame(height: 190, alignment: .topLeading)
            }
        }.buttonStyle(.plain).accessibilityAddTraits(choice == id ? .isSelected : [])
    }
}

// MARK: - Tour

private struct TourLayer: View {
    @ObservedObject var c: OnboardingController
    let step: TourStep
    var body: some View {
        ZStack {
            if step.presentation == .modal {
                Color.black.opacity(0.5).ignoresSafeArea()
                if step.id == "how" { HowItWorksCard(c: c, step: step) } else { ExtrasCard(c: c, step: step) }
            } else {
                CoachCard(c: c, step: step).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(24)
            }
        }
    }
}

private struct TourFooter: View {
    @ObservedObject var c: OnboardingController
    let step: TourStep
    private var steps: [TourStep] { Tour.steps(for: c.depth) }
    private var index: Int { Tour.index(of: step.id, depth: c.depth) ?? 0 }
    private var isLast: Bool { index == steps.count - 1 }
    var body: some View {
        HStack {
            StepDots(count: steps.count, current: index)
            Spacer()
            Button("Back") { c.back() }.buttonStyle(HarborButtonStyle(primary: false))
            Button(isLast ? "Finish, set up my projects" : "Next") { c.next() }.buttonStyle(HarborButtonStyle()).keyboardShortcut(.defaultAction)
        }
    }
}

private struct CoachCard: View {
    @ObservedObject var c: OnboardingController
    let step: TourStep
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                eyebrow(Tour.eyebrow(for: step.id, depth: c.depth))
                Spacer()
                Button("Skip tour") { c.requestLeave() }.buttonStyle(.plain).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(HarborColor.textSecondary)
            }
            Text(step.title).font(HarborFont.display(26)).foregroundStyle(HarborColor.text).fixedSize(horizontal: false, vertical: true)
            Text(step.body).font(.system(size: 14.5)).foregroundStyle(HarborColor.text.opacity(0.85)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            if let tip = step.tip {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "cursorarrow.click.2").foregroundStyle(HarborColor.accentText)
                    (Text("Try it. ").bold() + Text(tip)).font(.system(size: 13)).foregroundStyle(HarborColor.text).fixedSize(horizontal: false, vertical: true)
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(HarborColor.surfaceRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(HarborColor.line))
            }
            TourFooter(c: c, step: step).padding(.top, 2)
        }
        .padding(22).frame(width: 380)
        .background(HarborColor.surface, in: RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous).stroke(HarborColor.line))
        .shadow(color: .black.opacity(0.22), radius: 24, y: 10)
    }
}

private struct HowItWorksCard: View {
    @ObservedObject var c: OnboardingController
    let step: TourStep
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack { eyebrow(Tour.eyebrow(for: step.id, depth: c.depth)); Spacer()
                Button("Skip tour") { c.requestLeave() }.buttonStyle(.plain).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(HarborColor.textSecondary) }
            Text(step.title).font(HarborFont.display(36)).foregroundStyle(HarborColor.text)
            Text(step.body).font(.system(size: 15.5)).foregroundStyle(HarborColor.text.opacity(0.85)).frame(maxWidth: 620, alignment: .leading)
            HStack(alignment: .top, spacing: 14) {
                pillar("folder", "What it reads", "Your project folders and git history, titles and task lists from your Claude Code conversations, and the accounts you choose to connect.")
                pillar("lock", "Where it lives", "On this Mac. Keys go to the macOS Keychain, never to files. Nothing is uploaded. The optional iPhone sync uses your own private iCloud.")
                pillar("eye", "What it never does", "Write to GitHub, Stripe, Lemon Squeezy or your analytics. Post anything for you. Send your data anywhere.")
            }.fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) { Text("Unknown is not zero.").bold(); Text("If a source is not connected, a card says Connect instead of showing a made-up number.") }
                .font(.system(size: 13.5)).padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(HarborColor.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            TourFooter(c: c, step: step)
        }
        .padding(32).frame(width: 800)
        .background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.3), radius: 30, y: 12)
    }
    private func pillar(_ symbol: String, _ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(HarborColor.accentText)
            Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(HarborColor.text)
            Text(body).font(.system(size: 13.5)).foregroundStyle(HarborColor.textSecondary).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(HarborColor.surfaceRaised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(HarborColor.line))
    }
}

private struct ExtrasCard: View {
    @ObservedObject var c: OnboardingController
    let step: TourStep
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack { eyebrow(Tour.eyebrow(for: step.id, depth: c.depth)); Spacer()
                Button("Skip tour") { c.requestLeave() }.buttonStyle(.plain).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(HarborColor.textSecondary) }
            Text(step.title).font(HarborFont.display(34)).foregroundStyle(HarborColor.text)
            HStack(alignment: .top, spacing: 16) {
                extra("iphone", "iPhone companion", "A read-only copy of your portfolio: Today, Apps, the Landscape and Marketing. Synced through your own private iCloud, encrypted. No server in between.", "Needs your own Apple Developer build. Setup guide: docs, Phone sync.", "Sync through iCloud: off")
                extra("folder.badge.gearshape", "Agent bridge", "Share a sanitized copy of your portfolio in a folder your own AI agent can read, and let it log work to a per-app change log. No file paths, no keys.", "Folder: Harbor Agent in your home folder. You approve anything an agent proposes.", "Share with agents: off")
            }
            Text("Both live in Settings. Nothing is turned on for you.").font(.system(size: 13)).foregroundStyle(HarborColor.textSecondary)
            TourFooter(c: c, step: step)
        }
        .padding(32).frame(width: 860)
        .background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.3), radius: 30, y: 12)
    }
    private func extra(_ symbol: String, _ title: String, _ body: String, _ note: String, _ toggle: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) { Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(HarborColor.accentText)
                Text(title).font(.system(size: 18, weight: .bold)).foregroundStyle(HarborColor.text)
                Text("Optional").font(.system(size: 11, weight: .bold)).padding(.horizontal, 8).padding(.vertical, 3).background(HarborColor.line, in: Capsule()) }
            Text(body).font(.system(size: 14)).foregroundStyle(HarborColor.text.opacity(0.85)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            Text(note).font(.system(size: 12.5)).foregroundStyle(HarborColor.textSecondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            HStack(spacing: 8) { Capsule().fill(HarborColor.line).frame(width: 40, height: 22).overlay(alignment: .leading) { Circle().fill(.white).frame(width: 18).padding(.leading, 2) }
                Text(toggle).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(HarborColor.text) }
        }.padding(20).frame(maxWidth: .infinity, minHeight: 230, maxHeight: 230, alignment: .topLeading)
        .background(HarborColor.surfaceRaised, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(HarborColor.line))
    }
}

// MARK: - Leave dialog

private struct LeaveDialog: View {
    @ObservedObject var c: OnboardingController
    private var position: String? {
        guard let s = c.currentStep, let i = Tour.index(of: s.id, depth: c.depth) else { return nil }
        return "STEP \(i + 1) OF \(Tour.steps(for: c.depth).count) · \(s.chapter)"
    }
    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea().onTapGesture { c.keepGoing() }
            VStack(alignment: .leading, spacing: 16) {
                eyebrow(position ?? "SKIP SETUP")
                Text(c.currentStep == nil ? "Skip setup?" : "Leave the tour?").font(HarborFont.display(30)).foregroundStyle(HarborColor.text)
                Text("Harbor keeps working with a sample portfolio, so nothing looks empty. Your choice is saved on this Mac only.")
                    .font(.system(size: 14.5)).foregroundStyle(HarborColor.textSecondary).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 10) {
                    row("Keep going", c.currentStep == nil ? "Back to the welcome screen" : "Back to the tour, nothing lost", primary: true) { c.keepGoing() }
                    row("Resume later", "A Take the tour chip on Home brings you back", primary: false) { c.resumeLater() }
                    row("Skip for good", "Hides the chip. Replay any time from Help, Harbor tour", primary: false) { c.skipForGood() }
                }
                Toggle("Show sample data until I connect my projects", isOn: Binding(get: { c.progress.sampleData }, set: { c.setSampleData($0) })).font(.system(size: 13.5))
            }
            .padding(30).frame(width: 500)
            .background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: .black.opacity(0.3), radius: 30, y: 12)
        }
    }
    private func row(_ title: String, _ detail: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15.5, weight: .bold)).foregroundStyle(primary ? HarborColor.onAccent : HarborColor.text)
                Text(detail).font(.system(size: 13)).foregroundStyle(primary ? HarborColor.onAccent : HarborColor.textSecondary)
            }.padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
            .background(primary ? HarborColor.accent : HarborColor.surfaceRaised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(primary ? .clear : HarborColor.line))
        }.buttonStyle(.plain)
    }
}

// MARK: - The chip on Home

/// Shown on Home while onboarding is not finished: sample-data notice, a way back into the tour, and a way to connect.
struct OnboardingChip: View {
    @ObservedObject var model: AppModel
    @ObservedObject var onboarding: OnboardingController
    private var sample: Bool { SampleScan.isSample(ids: model.projects.map(\.id)) }
    var body: some View {
        if onboarding.chipVisible || sample {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(sample ? "You are looking at sample data" : "Finish the tour when you have a minute").font(.system(size: 14.5, weight: .bold)).foregroundStyle(HarborColor.text)
                    Text(sample ? "Take a quick tour of what Harbor can do, or connect your own projects folder." : "It picks up where you stopped.")
                        .font(.system(size: 13)).foregroundStyle(HarborColor.textSecondary)
                }
                Spacer(minLength: 8)
                if onboarding.chipVisible { Button(onboarding.resumeStep == nil ? "Take the tour" : "Resume the tour") { onboarding.resumeOrStart() }.buttonStyle(HarborButtonStyle()) }
                if sample { Button("Connect my projects") { model.openWizard("folders") }.buttonStyle(HarborButtonStyle(primary: false)) }
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(HarborColor.accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(HarborColor.accent.opacity(0.45)))
        }
    }
}
