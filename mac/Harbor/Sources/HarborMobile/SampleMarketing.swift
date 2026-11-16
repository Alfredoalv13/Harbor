import Foundation
import HarborMarketing

/// The same invented demo content the Mac's Demo mode uses, so the phone can show Marketing before a Mac is connected.
enum SampleMarketing {
    static func make(now: Date = Date()) -> MarketingSnapshot { MarketingSnapshot.build(DemoContent.make(now: now), now: now) }
}
