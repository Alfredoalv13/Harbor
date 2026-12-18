import XCTest
import SwiftUI
@testable import Harbor

final class TourTests: XCTestCase {
    func testFullTourHasTenUniqueSteps() {
        let ids = Tour.all.map(\.id)
        XCTAssertEqual(ids.count, 10); XCTAssertEqual(Set(ids).count, 10)
        XCTAssertEqual(Tour.steps(for: .full), Tour.all)
    }
    func testEssentialsAreFiveStepsInTheSameOrder() {
        XCTAssertEqual(Tour.steps(for: .essentials).map(\.id), ["archipelago", "home", "apps", "tasks", "connections"])
        let full = Tour.all.map(\.id)
        let order = Tour.steps(for: .essentials).compactMap { full.firstIndex(of: $0.id) }
        XCTAssertEqual(order, order.sorted())
    }
    func testNextAndPreviousStopAtTheEnds() {
        XCTAssertNil(Tour.previous(before: "how", depth: .full)); XCTAssertEqual(Tour.next(after: "how", depth: .full)?.id, "archipelago")
        XCTAssertNil(Tour.next(after: "extras", depth: .full)); XCTAssertEqual(Tour.previous(before: "extras", depth: .full)?.id, "connections")
        XCTAssertEqual(Tour.next(after: "archipelago", depth: .essentials)?.id, "home", "essentials skip port and town")
        XCTAssertNil(Tour.next(after: "port", depth: .essentials), "a step outside the depth has no neighbours")
    }
    func testEyebrowCountsWithinTheChosenDepth() {
        XCTAssertEqual(Tour.eyebrow(for: "archipelago", depth: .full), "LANDSCAPE · 2 OF 10")
        XCTAssertEqual(Tour.eyebrow(for: "home", depth: .essentials), "HOME · 2 OF 5")
        XCTAssertEqual(Tour.eyebrow(for: "nope", depth: .full), "")
    }
    func testEveryHelpChapterStartsAtARealStep() {
        for ch in Tour.chapters { XCTAssertNotNil(Tour.step(ch.firstStep), ch.title) }
        XCTAssertEqual(Set(Tour.chapters.map(\.firstStep)).count, Tour.chapters.count)
    }
    func testModalStepsAreTheTwoCardScreens() {
        XCTAssertEqual(Tour.all.filter { $0.presentation == .modal }.map(\.id), ["how", "extras"])
    }
    func testCopyNeverPromisesADuration() {
        // Long-sounding tours get skipped: no step may mention minutes.
        for s in Tour.all { XCTAssertFalse(("\(s.title) \(s.body) \(s.tip ?? "")").lowercased().contains("minute"), s.id) }
    }
}

final class OnboardingProgressTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let name = "onboarding-tests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!; d.removePersistentDomain(forName: name); return d
    }
    func testAutoStartOnlyWhenNothingHasHappened() {
        var p = OnboardingProgress(); XCTAssertTrue(p.shouldAutoStart)
        p.resumeStep = "home"; XCTAssertFalse(p.shouldAutoStart)
        p = OnboardingProgress(completed: true); XCTAssertFalse(p.shouldAutoStart)
        p = OnboardingProgress(dismissed: true); XCTAssertFalse(p.shouldAutoStart)
        p = OnboardingProgress(welcomeSeen: true); XCTAssertFalse(p.shouldAutoStart, "the welcome screen is shown once")
    }
    func testChipHidesAfterSkipForGoodOrCompletionOrWhenTurnedOff() {
        XCTAssertTrue(OnboardingProgress().chipVisible)
        XCTAssertFalse(OnboardingProgress(dismissed: true).chipVisible)
        XCTAssertFalse(OnboardingProgress(completed: true).chipVisible)
        XCTAssertFalse(OnboardingProgress(chipEnabled: false).chipVisible)
        XCTAssertTrue(OnboardingProgress(resumeStep: "apps").chipVisible)
        XCTAssertTrue(OnboardingProgress(completed: true, resumeStep: "apps").chipVisible, "a finished tour replayed in part can still be resumed")
        XCTAssertFalse(OnboardingProgress(dismissed: true, resumeStep: "apps").chipVisible)
    }
    func testRoundTripAndUnknownResumeStepIsDropped() {
        let d = defaults()
        let p = OnboardingProgress(completed: false, dismissed: false, resumeStep: "apps", depth: .essentials, welcomeSeen: true, chipEnabled: false, sampleData: false)
        p.save(to: d); XCTAssertEqual(OnboardingProgress.load(from: d), p)
        d.set("a-step-that-was-removed", forKey: OnboardingProgress.Key.resume)
        XCTAssertNil(OnboardingProgress.load(from: d).resumeStep)
    }
    func testDefaultsOnAFreshInstall() {
        let p = OnboardingProgress.load(from: defaults())
        XCTAssertEqual(p, OnboardingProgress())
    }
}

@MainActor
final class OnboardingControllerTests: XCTestCase {
    private func make() -> (OnboardingController, UserDefaults) {
        let name = "onboarding-ctl-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!; d.removePersistentDomain(forName: name)
        return (OnboardingController(defaults: d), d)
    }
    func testFirstRunShowsWelcomeOnce() {
        let (c, _) = make()
        XCTAssertTrue(c.autoStartIfFirstRun()); XCTAssertEqual(c.screen, .welcome); XCTAssertTrue(c.isActive)
        let (done, _) = make(); done.skipForGood()
        XCTAssertFalse(done.autoStartIfFirstRun(), "a user who skipped for good is never interrupted")
    }
    func testWelcomeOpensOncePerLaunchAndOnlyUntilAnswered() {
        let (c, d) = make()
        XCTAssertTrue(c.autoStartIfFirstRun()); c.requestLeave(); c.keepGoing()
        XCTAssertTrue(c.autoStartIfFirstRun(), "asking again in the same launch (scene reload) does not restart anything")
        c.trySampleData()
        XCTAssertNil(c.screen); XCTAssertTrue(OnboardingProgress.load(from: d).welcomeSeen)
        let next = OnboardingController(defaults: d)
        XCTAssertFalse(next.autoStartIfFirstRun(), "an answered welcome screen does not come back on the next launch")
        XCTAssertTrue(next.chipVisible, "but the Take the tour chip is still there")
    }
    func testWelcomeDepthTourFlow() {
        let (c, _) = make(); c.autoStartIfFirstRun()
        c.chooseDepth(); XCTAssertEqual(c.screen, .depth)
        c.begin(.essentials); XCTAssertEqual(c.screen, .tour("archipelago")); XCTAssertEqual(c.depth, .essentials)
        c.next(); XCTAssertEqual(c.screen, .tour("home"))
        c.back(); c.back(); XCTAssertEqual(c.screen, .depth, "back from the first step returns to the depth picker")
        c.back(); XCTAssertEqual(c.screen, .welcome)
    }
    func testFinishingTheTourCompletesAndCloses() {
        let (c, d) = make(); c.begin(.essentials)
        for _ in 0..<4 { c.next() }
        XCTAssertEqual(c.screen, .tour("connections"))
        c.next()
        XCTAssertNil(c.screen); XCTAssertTrue(c.progress.completed); XCTAssertFalse(c.chipVisible)
        XCTAssertTrue(OnboardingProgress.load(from: d).completed, "saved to disk")
    }
    func testResumeLaterKeepsTheStepAndTheChip() {
        let (c, d) = make(); c.begin(.full); c.next(); c.next()
        let stopped = c.currentStep?.id
        c.requestLeave(); XCTAssertTrue(c.leaveOpen)
        c.resumeLater()
        XCTAssertNil(c.screen); XCTAssertFalse(c.leaveOpen); XCTAssertEqual(c.progress.resumeStep, stopped); XCTAssertTrue(c.chipVisible)
        XCTAssertEqual(OnboardingProgress.load(from: d).resumeStep, stopped)
        c.resumeOrStart(); XCTAssertEqual(c.screen, .tour(stopped!)); XCTAssertNil(c.progress.resumeStep)
    }
    func testSkipForGoodHidesEverythingButReplayStillWorks() {
        let (c, _) = make(); c.begin(.full); c.requestLeave(); c.skipForGood()
        XCTAssertNil(c.screen); XCTAssertTrue(c.progress.dismissed); XCTAssertFalse(c.chipVisible); XCTAssertFalse(c.progress.shouldAutoStart)
        c.replay(); XCTAssertEqual(c.screen, .welcome); XCTAssertFalse(c.progress.dismissed)
    }
    func testKeepGoingJustClosesTheDialog() {
        let (c, _) = make(); c.begin(.full); c.next()
        c.requestLeave(); c.keepGoing()
        XCTAssertFalse(c.leaveOpen); XCTAssertEqual(c.screen, .tour("archipelago"))
    }
    func testLeaveDialogIsIgnoredWhenNothingIsShowing() {
        let (c, _) = make(); c.requestLeave(); XCTAssertFalse(c.leaveOpen)
    }
    func testReplayChapterAlwaysUsesTheFullTour() {
        let (c, _) = make(); c.begin(.essentials); c.skipForGood()
        c.replayChapter(from: "marketing")
        XCTAssertEqual(c.screen, .tour("marketing")); XCTAssertEqual(c.depth, .full)
        c.replayChapter(from: "no-such-step"); XCTAssertEqual(c.screen, .tour("marketing"), "an unknown chapter changes nothing")
    }
    func testResetProgressForgetsEverythingWithoutShowingAScreen() {
        let (c, _) = make(); c.begin(.full); c.skipForGood(); c.resetProgress()
        XCTAssertNil(c.screen); XCTAssertTrue(c.progress.shouldAutoStart)
    }
}

final class SampleScanTests: XCTestCase {
    func testSampleIsValidJSONOfFictionalProjects() throws {
        let list = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(SampleScan.json.utf8)) as? [[String: Any]])
        XCTAssertGreaterThanOrEqual(list.count, 8)
        XCTAssertEqual(SampleScan.ids.count, list.count)
        for p in list { XCTAssertTrue((p["repo"] as? String ?? "").hasPrefix("your-handle/") || p["repo"] is NSNull, "no real repositories") }
    }
    func testIsSampleNeedsEveryIdToBeFictional() {
        let any = SampleScan.ids.first!
        XCTAssertTrue(SampleScan.isSample(ids: [any])); XCTAssertFalse(SampleScan.isSample(ids: []))
        XCTAssertFalse(SampleScan.isSample(ids: [any, "my-real-project"]), "a real project in the list means it is not sample data")
    }
}

/// Renders every onboarding screen to a PNG so the layout can be reviewed without launching the app.
/// Skipped unless HB_SHOTS_DIR is set:  HB_SHOTS_DIR=/tmp/shots swift test --filter OnboardingSnapshotTests
@MainActor
final class OnboardingSnapshotTests: XCTestCase {
    func testRenderScreens() throws {
        guard let dir = ProcessInfo.processInfo.environment["HB_SHOTS_DIR"] else { throw XCTSkip("set HB_SHOTS_DIR to render screenshots") }
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        func shot(_ name: String, _ c: OnboardingController) throws {
            let view = ZStack { Color(red: 0.97, green: 0.94, blue: 0.9); OnboardingOverlay(onboarding: c) }.frame(width: 1200, height: 760)
            let r = ImageRenderer(content: view); r.scale = 1
            let rep = try XCTUnwrap(r.nsImage.flatMap { NSBitmapImageRep(data: $0.tiffRepresentation ?? Data()) })
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
        let name = "shots-\(UUID().uuidString)"; let d = UserDefaults(suiteName: name)!
        let c = OnboardingController(defaults: d)
        c.autoStartIfFirstRun(); try shot("01-welcome", c)
        c.chooseDepth(); try shot("02-depth", c)
        c.begin(.full); for step in Tour.all { c.replayChapter(from: step.id); try shot("tour-\(step.id)", c) }
        c.requestLeave(); try shot("03-leave", c)
    }
}
