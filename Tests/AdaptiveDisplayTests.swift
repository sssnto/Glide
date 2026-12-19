import Foundation
import CoreGraphics
import Testing
@testable import ZoetCore

struct AdaptiveDisplayTests {
    @Test func playerHeaderIgnoresSideStatusRegionOutsideItsBand() {
        let size = CGSize(width: 382, height: 644)
        #expect(PlayerChromeInsets.avoiding(size: size, headerHeight: 44, occlusions: [CGRect(x: 388, y: 86, width: 64, height: 64)]) == PlayerChromeInsets())
        #expect(PlayerChromeInsets.avoiding(size: size, headerHeight: 44, occlusions: [CGRect(x: 330, y: 86, width: 52, height: 64)]) == PlayerChromeInsets())
    }
    @Test func playerHeaderAvoidsOnlyTheIntersectingPartOfTopOcclusion() {
        let result = PlayerChromeInsets.avoiding(size: CGSize(width: 390, height: 800), headerHeight: 44, occlusions: [CGRect(x: 150, y: -20, width: 90, height: 55)])
        #expect(result == PlayerChromeInsets(top: 35))
    }
    @Test func playerHeaderKeepsAsymmetricSideBarsOutOfItsButtons() {
        let size = CGSize(width: 678, height: 432)
        let right = PlayerChromeInsets.avoiding(size: size, headerHeight: 44, occlusions: [CGRect(x: 594, y: -5, width: 100, height: 500)])
        let left = PlayerChromeInsets.avoiding(size: size, headerHeight: 44, occlusions: [CGRect(x: -20, y: -5, width: 68, height: 500)])
        #expect(right == PlayerChromeInsets(trailing: 84))
        #expect(left == PlayerChromeInsets(leading: 48))
    }
    @Test func compactAndExpandedUseAvailableWidth() {
        let phone = MediaGridPlan.make(width: 360, minimum: 100)
        let inner = MediaGridPlan.make(width: 860, minimum: 140)
        #expect(phone.widths.count == 3)
        #expect(inner.widths.count == 5)
        #expect(abs(phone.widths.reduce(0,+) + phone.spacings.reduce(0,+) - 360) < 0.001)
        #expect(abs(inner.widths.reduce(0,+) + inner.spacings.reduce(0,+) - 860) < 0.001)
    }
    @Test func activeDivisionUsesAsymmetricSidesAndKeepsGutterClear() {
        let plan = MediaGridPlan.make(width: 900, minimum: 130, verticalDivision: DisplayDivision(lower: 400, upper: 450))
        #expect(plan.widths.count == 5)
        #expect(abs(plan.widths[0] - 194) < 0.001)
        #expect(abs(plan.widths[2] - 142) < 0.001)
        #expect(plan.spacings[1] == 50)
        #expect(abs(plan.widths.reduce(0,+) + plan.spacings.reduce(0,+) - 900) < 0.001)
    }
    @Test func posterDensityFollowsUsableSpace() {
        func count(_ width: Double, _ density: MediaDensity = .standard, largeText: Bool = false) -> Int {
            let minimum = density.minimum(for: .poster, width: width, largeText: largeText)
            return MediaGridPlan.make(width: width, minimum: minimum).widths.count
        }
        #expect(count(350) == 3)
        #expect(count(564) == 4)
        #expect(count(564, .compact) == 5)
        #expect(count(564, .spacious) == 3)
        #expect(count(564, largeText: true) == 3)
        #expect(MediaGridPlan.make(width: 564, minimum: 140).widths == [180, 180, 180])
        #expect(MediaGridPlan.make(width: 860, minimum: 140, singleColumn: true).widths == [860])
    }

    @Test func wideningTheGridNeverRemovesColumns() {
        for kind in [MediaGridKind.folder, .poster, .video] {
            for density in MediaDensity.allCases {
                var last = 0
                for width in 250...1100 {
                    let offered = Double(width)
                    let minimum = density.minimum(for: kind, width: offered)
                    let plan = MediaGridPlan.make(width: offered, minimum: minimum)
                    #expect(plan.widths.count >= last)
                    #expect(abs(plan.widths.reduce(0,+) + plan.spacings.reduce(0,+) - offered) < 0.001)
                    last = plan.widths.count
                }
            }
        }
    }

    @Test func asymmetricDivisionUsesBothSidesIndependently() {
        let hinge = DisplayDivision(lower: 158, upper: 182)
        let grid = MediaGridPlan.make(width: 564, minimum: 124, verticalDivision: hinge)
        #expect(grid.widths == [158, 185, 185])
        #expect(grid.spacings == [24, 12, 0])
        let list = MediaGridPlan.make(width: 564, minimum: 124, singleColumn: true, verticalDivision: hinge)
        #expect(list.widths == [382] && list.leadingInset == 182)
        let sliver = MediaGridPlan.make(width: 564, minimum: 124, verticalDivision: .init(lower: 20, upper: 44))
        #expect(sliver.leadingInset == 44 && sliver.widths.count == 3)
    }
    @Test func invalidGeometryAndLargeFiniteInputsAreBounded() {
        for width in [0, -1, Double.nan, .infinity] { #expect(MediaGridPlan.make(width: width, minimum: 100).widths.isEmpty) }
        #expect(MediaGridPlan.make(width: 1000, minimum: 0).widths.isEmpty)
        #expect(MediaGridPlan.make(width: 1e100, minimum: 1).widths.count == 10)
    }
    @Test func resizingKeepsZoomFocalPointWithinBounds() {
        let result = VideoViewport.offset(CGSize(width: 50, height: -100), from: CGSize(width: 400, height: 800), to: CGSize(width: 800, height: 400), zoom: 2)
        #expect(result == CGSize(width: 100, height: -50))
        #expect(VideoViewport.offset(CGSize(width: 999, height: -999), from: CGSize(width: 400, height: 800), to: CGSize(width: 800, height: 400), zoom: 2) == CGSize(width: 400, height: -200))
        #expect(VideoViewport.offset(CGSize(width: 1, height: 1), from: CGSize(width: 0, height: 0), to: CGSize(width: 800, height: 400), zoom: 2) == CGSize(width: 0, height: 0))
        #expect(VideoViewport.offset(CGSize(width: 1, height: 1), from: CGSize(width: 400, height: 800), to: CGSize(width: CGFloat.infinity, height: 400), zoom: 2) == CGSize(width: 0, height: 0))
    }
    @Test func navigationDestinationRoundTripsAcrossSceneStorage() throws {
        for section in AppSection.allCases {
            #expect(AppSection(rawValue: section.rawValue) == section)
            #expect(try JSONDecoder().decode(AppSection.self, from: JSONEncoder().encode(section)) == section)
        }
    }
    @Test func legacyNavigationRestoresToVisibleDestination() throws {
        let oldValues=["downloads":AppSection.tasks,"sources":.library,"settings":.library,"home":.home,"library":.library,"personal":.personal]
        for (stored,expected) in oldValues {
            let decoded=try JSONDecoder().decode(AppSection.self,from:Data(("\""+stored+"\"").utf8))
            #expect(decoded.primaryDestination == expected)
            #expect(AppSection.primary.contains(decoded.primaryDestination))
        }
        #expect(Set(AppSection.primary).count == 4)
    }

    @Test func primaryTabsExposeUpdatedTitlesAndSymbols() {
        #expect(AppSection.primary == [.home, .library, .personal, .tasks])
        #expect(AppSection.primary.map(\.title) == ["在看", "片库", "珍藏", "随身"])
        #expect(AppSection.primary.map(\.symbol) == [
            "play.rectangle.fill",
            "square.stack.fill",
            "sparkles.rectangle.stack.fill",
            "arrow.down.circle.fill"
        ])
        #expect(AppSection.downloads.primaryDestination == .tasks)
        #expect(AppSection.downloads.title == "随身")
        #expect(AppSection.sources.title == "片库")
        #expect(AppSection.settings.title == "片库")
    }

}
