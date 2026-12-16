import Foundation
import Testing
@testable import GlideCore

struct DualAngleTimelineTests {
    @Test func sameOriginAndOverlapOnly() throws {
        let timeline = try #require(DualAngleTimeline(a: 120, b: 78))
        #expect(timeline.duration == 78)
        #expect(timeline.times(at: -1) == (0, 0))
        #expect(timeline.times(at: 19) == (19, 19))
        #expect(timeline.times(at: 100) == (78, 78))
        #expect(timeline.times(at: .nan) == (0, 0))
        #expect(DualAngleTimeline(a: .infinity, b: 100) == nil)
        #expect(DualAngleTimeline(a: 100, b: 0) == nil)
    }

    @Test func adjustingOffsetPreservesAAndBoundsBothStreams() throws {
        var range = try #require(DualAngleTimeline(a: 60, b: 40))
        var position = range.adjust(to: 3, at: 7)
        #expect(range.duration == 37)
        #expect(range.times(at: position) == (7, 10))
        position = range.adjust(to: -2, at: position)
        #expect(range.duration == 40)
        #expect(range.times(at: position) == (7, 5))
        #expect(range.times(at: 0) == (2, 0))
        position = range.adjust(to: 0, at: position)
        #expect(position == 7)
        for shift in [-300.0, -59.9, 0.1, 39.9, 300, .nan] {
            position = range.adjust(to: shift, at: position)
            #expect(range.duration > 0)
            let (a, b) = range.times(at: position)
            #expect((0...60).contains(a) && (0...40).contains(b))
        }
    }

    @Test func stallOrDriftWaitsForSlowerAngle() throws {
        var range = try #require(DualAngleTimeline(a: 40, b: 60))
        _ = range.adjust(to: 5, at: 0)
        #expect(range.sample(a: 6, b: 11.02, bothPlaying: true, previous: 5) == .progress(6))
        #expect(range.sample(a: 6, b: 11.2, bothPlaying: true, previous: 5) == .realign(6))
        #expect(range.sample(a: 7, b: 11, bothPlaying: true, previous: 5) == .realign(6))
        #expect(range.sample(a: 6, b: 11, bothPlaying: false, previous: 5) == .realign(6))
        #expect(range.sample(a: 40, b: 45, bothPlaying: false, previous: 39) == .ended)
        #expect(range.sample(a: .nan, b: 7, bothPlaying: true, previous: 2) == .realign(2))
    }

    @Test func requiresTwoDistinctHomeVideosInOrder() throws {
        let server = MediaServer(name: "fixture", kind: .jellyfin, address: URL(string: "http://localhost")!, username: "")
        let a = Video(id: "a", title: "A", subtitle: "", sourceID: server.id, remoteID: "1", mediaType: "Video")
        let b = Video(id: "b", title: "B", subtitle: "", sourceID: server.id, remoteID: "2", mediaType: "Video")
        #expect(DualAnglePair([b, a], server: server)?.a == b)
        #expect(DualAnglePair([a, a], server: server) == nil)
        #expect(DualAnglePair([a], server: server) == nil)
        #expect(DualAnglePair([a, b, a], server: server) == nil)
        var other = b
        other.sourceID = UUID()
        #expect(DualAnglePair([a, other], server: server) == nil)
        other = b
        other.mediaType = "Movie"
        #expect(DualAnglePair([a, other], server: server) == nil)
    }
}
