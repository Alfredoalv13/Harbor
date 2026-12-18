import SwiftUI
import HarborDesign

// MARK: - The tour

/// How much of the tour to show.
enum TourDepth: String, CaseIterable, Identifiable {
    case full, essentials
    var id: String { rawValue }
}

/// One step of the guided tour. Copy and order mirror the onboarding design canvas.
struct TourStep: Identifiable, Equatable {
    enum Target: Equatable {
        case section(AppSection)         // go to a section
        case scene(SceneView)            // Landscape, in one of its three views
        case dashboard(DashTab)          // the first project's dashboard, on a tab
    }
    enum Presentation: Equatable { case coach, modal }

    let id: String
    let chapter: String
    let title: String
    let body: String
    let tip: String?
    let target: Target
    let presentation: Presentation
    let essential: Bool
}

enum Tour {
    static let all: [TourStep] = [
        TourStep(id: "how", chapter: "HOW HARBOR WORKS", title: "Local and read-only, by design.",
                 body: "Harbor builds its picture of your work from places you already use. It has no account and no server, and it never changes anything for you.",
                 tip: nil, target: .section(.home), presentation: .modal, essential: false),
        TourStep(id: "archipelago", chapter: "LANDSCAPE", title: "Archipelago",
                 body: "Every project is an island in one shared sea. Islands cluster by kind, grow with recent activity, and carry badges for what needs you: a question Claude is waiting on, failing CI, an open PR, uncommitted work.",
                 tip: "Click an island to open its inspector, then press Open to jump to its dashboard.",
                 target: .scene(.archi), presentation: .coach, essential: true),
        TourStep(id: "port", chapter: "LANDSCAPE", title: "Container port",
                 body: "Projects become container stacks on a quay, with a crane and ships. Read it as a pipeline: what is loading, what is shipping, what is sitting idle. A good fit for release weeks.",
                 tip: "Switch views with the control at the top. Your filters and time of day carry over.",
                 target: .scene(.port), presentation: .coach, essential: false),
        TourStep(id: "town", chapter: "LANDSCAPE", title: "Small town",
                 body: "Projects are buildings with attention props. Smoke means stale work, a flag means open pull requests, and a lit lamp means Claude asked you something. It is the calmest way to see who needs you.",
                 tip: "Drag the time of day to night. Lamps and windows are easier to read in the dark.",
                 target: .scene(.town), presentation: .coach, essential: false),
        TourStep(id: "home", chapter: "HOME", title: "Home: what needs you",
                 body: "The pulse strip totals asks, open PRs and failing CI across every project. Below it, one project is lifted: the one that needs you most right now. Compare and Shipped sit underneath.",
                 tip: "Click the lifted card to open that project's dashboard.",
                 target: .section(.home), presentation: .coach, essential: true),
        TourStep(id: "apps", chapter: "APPS", title: "A dashboard for every app",
                 body: "Ten tabs, from Overview to Founder's pitch. Code, Revenue and Traffic show real numbers once their sources are connected. Until then they say Not connected, never a made-up zero.",
                 tip: "Open any app from the sidebar, then try the Tasks tab.",
                 target: .dashboard(.overview), presentation: .coach, essential: true),
        TourStep(id: "tasks", chapter: "TASKS AND NOTES", title: "Never lose the next step",
                 body: "Capture tasks, notes and ideas per project, on a board or a list. Harbor also pulls unfinished tasks and unanswered questions out of your Claude Code conversations, so nothing slips.",
                 tip: "Type a task, choose Task, Note or Idea, and press Add.",
                 target: .dashboard(.tasks), presentation: .coach, essential: true),
        TourStep(id: "marketing", chapter: "MARKETING", title: "A content desk, not an autoposter",
                 body: "Plan ideas, record them, schedule posts, log what went out, read the numbers and answer comments, across ten tabs from Library to Agent feed. Harbor never posts or replies for you.",
                 tip: "Press Demo in Library to explore with invented content. Your real data stays untouched.",
                 target: .section(.marketing), presentation: .coach, essential: false),
        TourStep(id: "connections", chapter: "CONNECTIONS", title: "Bring your own accounts",
                 body: "Each source unlocks specific cards: folders and Claude Code for projects and questions, GitHub for PRs and CI, Stripe or Lemon Squeezy for revenue, Plausible or Google Analytics for traffic. Keys go to your Keychain and every request is read-only.",
                 tip: "Add sources one at a time, any time. Next we set up the first two.",
                 target: .section(.connections), presentation: .coach, essential: true),
        TourStep(id: "extras", chapter: "OPTIONAL EXTRA", title: "Let your own agent help.",
                 body: "The agent bridge is optional and off by default.",
                 tip: nil, target: .section(.connections), presentation: .modal, essential: false),
    ]

    static func steps(for depth: TourDepth) -> [TourStep] { depth == .full ? all : all.filter(\.essential) }
    static func step(_ id: String) -> TourStep? { all.first { $0.id == id } }

    static func index(of id: String, depth: TourDepth) -> Int? { steps(for: depth).firstIndex { $0.id == id } }
    static func next(after id: String, depth: TourDepth) -> TourStep? {
        let s = steps(for: depth); guard let i = s.firstIndex(where: { $0.id == id }), i + 1 < s.count else { return nil }
        return s[i + 1]
    }
    static func previous(before id: String, depth: TourDepth) -> TourStep? {
        let s = steps(for: depth); guard let i = s.firstIndex(where: { $0.id == id }), i > 0 else { return nil }
        return s[i - 1]
    }
    /// "LANDSCAPE · 2 OF 10"
    static func eyebrow(for id: String, depth: TourDepth) -> String {
        guard let st = step(id), let i = index(of: id, depth: depth) else { return "" }
        return "\(st.chapter) · \(i + 1) OF \(steps(for: depth).count)"
    }

    /// Chapters offered in Help, Harbor tour: a title and the step each one starts at.
    static let chapters: [(title: String, firstStep: String, range: String)] = [
        ("Landscape views", "archipelago", "2 to 4"), ("Home", "home", "5"), ("Apps and dashboards", "apps", "6"),
        ("Notes and tasks", "tasks", "7"), ("Marketing", "marketing", "8"), ("Connections", "connections", "9"), ("Agent bridge", "extras", "10"),
    ]
}

// MARK: - What the user has done

/// Saved on this Mac only. Pure value so the rules can be tested.
struct OnboardingProgress: Equatable {
    var completed = false
    var dismissed = false           // "Skip for good": no chip, no auto start
    var resumeStep: String?         // "Resume later": the step to come back to
    var depth: TourDepth = .full
    var welcomeSeen = false         // the welcome screen has been answered (tour, sample data, setup or skip)
    var chipEnabled = true          // Settings: show the Take the tour chip on Home
    var sampleData = true           // Settings: show sample data until a folder is connected

    var shouldAutoStart: Bool { !completed && !dismissed && !welcomeSeen && resumeStep == nil }
    var chipVisible: Bool { chipEnabled && !dismissed && (!completed || resumeStep != nil) }

    enum Key {
        static let completed = "onboarding.completed", dismissed = "onboarding.dismissed", resume = "onboarding.resume", seen = "onboarding.welcomeSeen"
        static let depth = "onboarding.depth", chip = "onboarding.chip", sample = "onboarding.sample"
    }
    static func register(in d: UserDefaults = .standard) {
        d.register(defaults: [Key.chip: true, Key.sample: true, Key.depth: TourDepth.full.rawValue])
    }
    static func load(from d: UserDefaults = .standard) -> OnboardingProgress {
        register(in: d)
        return OnboardingProgress(completed: d.bool(forKey: Key.completed), dismissed: d.bool(forKey: Key.dismissed),
                                  resumeStep: d.string(forKey: Key.resume).flatMap { Tour.step($0) }?.id,
                                  depth: TourDepth(rawValue: d.string(forKey: Key.depth) ?? "") ?? .full, welcomeSeen: d.bool(forKey: Key.seen),
                                  chipEnabled: d.bool(forKey: Key.chip), sampleData: d.bool(forKey: Key.sample))
    }
    func save(to d: UserDefaults = .standard) {
        d.set(completed, forKey: Key.completed); d.set(dismissed, forKey: Key.dismissed); d.set(welcomeSeen, forKey: Key.seen)
        if let r = resumeStep { d.set(r, forKey: Key.resume) } else { d.removeObject(forKey: Key.resume) }
        d.set(depth.rawValue, forKey: Key.depth); d.set(chipEnabled, forKey: Key.chip); d.set(sampleData, forKey: Key.sample)
    }
}

// MARK: - The controller

/// Drives the welcome screen, the tour and the skip dialog. Navigation of the app itself goes through `model`, so the rules here stay testable without one.
@MainActor
final class OnboardingController: ObservableObject {
    enum Screen: Equatable { case welcome, depth, tour(String) }

    @Published private(set) var screen: Screen?
    @Published var leaveOpen = false
    @Published private(set) var progress: OnboardingProgress { didSet { if progress != oldValue { progress.save(to: defaults) } } }
    weak var model: AppModel?
    private let defaults: UserDefaults
    private var autoStarted = false   // the welcome screen opens at most once per launch, even if the scene reloads

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        progress = OnboardingProgress.load(from: defaults)
    }

    var isActive: Bool { screen != nil }
    var depth: TourDepth { progress.depth }
    var currentStep: TourStep? { if case let .tour(id) = screen { return Tour.step(id) } else { return nil } }
    var chipVisible: Bool { progress.chipVisible && !isActive }
    var resumeStep: TourStep? { progress.resumeStep.flatMap { Tour.step($0) } }
    func setChipEnabled(_ on: Bool) { progress.chipEnabled = on }
    func setSampleData(_ on: Bool) { progress.sampleData = on; if on { model?.loadSampleIfEmpty() } else { model?.clearSample() } }

    /// First launch with nothing set up. Returns whether the welcome screen took over.
    @discardableResult
    func autoStartIfFirstRun() -> Bool {
        guard progress.shouldAutoStart else { return false }
        if autoStarted { return true }
        autoStarted = true; screen = .welcome; return true
    }
    /// Forget what the user did (completed, skipped, resume point) without showing anything.
    func resetProgress() { progress.completed = false; progress.dismissed = false; progress.welcomeSeen = false; progress.resumeStep = nil }
    /// Replay from Help or Settings: starts again at the welcome screen.
    func replay() { progress.completed = false; progress.dismissed = false; progress.resumeStep = nil; leaveOpen = false; screen = .welcome }
    /// Replay one chapter from Help, always with the full tour so every step is there.
    func replayChapter(from stepID: String) {
        guard Tour.step(stepID) != nil else { return }
        progress.depth = .full; progress.resumeStep = nil; leaveOpen = false; model?.loadSampleIfEmpty(); show(stepID)
    }
    /// The chip on Home: back to where the user stopped, or to the start.
    func resumeOrStart() {
        leaveOpen = false
        if let r = resumeStep { progress.resumeStep = nil; show(r.id) } else { screen = .welcome }
    }

    func chooseDepth() { leaveOpen = false; progress.welcomeSeen = true; screen = .depth }
    func begin(_ depth: TourDepth) {
        progress.depth = depth; progress.resumeStep = nil
        model?.loadSampleIfEmpty()
        if let first = Tour.steps(for: depth).first { show(first.id) }
    }
    /// "Just connect": no tour, straight to setup.
    func connectOnly() { progress.welcomeSeen = true; close(); model?.openWizard("folders") }
    func trySampleData() { progress.welcomeSeen = true; progress.sampleData = true; close(); model?.loadSampleIfEmpty() }

    func next() {
        guard case let .tour(id) = screen else { return }
        if let n = Tour.next(after: id, depth: depth) { show(n.id) } else { finishTour() }
    }
    func back() {
        switch screen {
        case .tour(let id): if let p = Tour.previous(before: id, depth: depth) { show(p.id) } else { screen = .depth }
        case .depth: screen = .welcome
        default: break
        }
    }
    func requestLeave() { if isActive { leaveOpen = true } }
    func keepGoing() { leaveOpen = false }
    /// "Resume later": remember the step; Home keeps a chip that returns here.
    func resumeLater() {
        if case let .tour(id) = screen { progress.resumeStep = id }
        progress.welcomeSeen = true
        leaveOpen = false; close(); model?.loadSampleIfEmpty()
    }
    /// "Skip for good": no chip, no auto start. Replay stays in Help.
    func skipForGood() {
        progress.dismissed = true; progress.welcomeSeen = true; progress.resumeStep = nil
        leaveOpen = false; close(); model?.loadSampleIfEmpty(); model?.markSetupSeen()
    }
    func finishTour() {
        progress.completed = true; progress.resumeStep = nil
        close()
        if model?.config.root.isEmpty ?? true { model?.openWizard("folders") }
    }

    private func close() { screen = nil; leaveOpen = false }
    private func show(_ id: String) {
        guard let st = Tour.step(id) else { return }
        screen = .tour(id)
        model?.navigate(to: st.target)
    }
}

// MARK: - App navigation used by the tour

extension AppModel {
    func navigate(to target: TourStep.Target) {
        wizard = nil
        switch target {
        case .section(let s): go(s)
        case .scene(let v): go(.landscape); view = v
        case .dashboard(let tab):
            if let p = orderedProjects.first { openDashboard(p.id, tab: tab) } else { go(.apps) }
        }
    }
    /// True while no real projects folder is chosen and the user wants the fictional portfolio.
    static func sampleWanted() -> Bool { SetupConfig.load().root.isEmpty && OnboardingProgress.load().sampleData }
    /// Shows the fictional portfolio when nothing real is loaded. The scene reloads, because its islands are built from the data it starts with.
    func loadSampleIfEmpty() {
        guard onboarding.progress.sampleData, config.root.isEmpty, projects.isEmpty else { return }
        webView?.reloadProjects()
    }
    /// Takes the fictional portfolio away again (the user turned sample data off).
    func clearSample() {
        guard SampleScan.isSample(ids: projects.map(\.id)) else { return }
        webView?.reloadProjects()
    }
    /// Closing onboarding counts as having seen setup, so the plain wizard does not open on top next launch.
    func markSetupSeen() { if config.wizardDone != true { config.wizardDone = true; config.save() } }
}
