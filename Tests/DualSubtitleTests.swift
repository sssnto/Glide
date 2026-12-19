import Foundation
import Testing
@testable import ZoetCore

struct DualSubtitleTests {
    @Test func primaryMemoryKeyPreservesLegacyIdentityAndSecondaryIsSeparate() {
        let key = "source:account:root:video"
        #expect(SubtitleLane.primary.memoryKey(key) == key)
        #expect(SubtitleLane.secondary.memoryKey(key) != key)
        #expect(SubtitleLane.secondary.memoryKey(key) != SubtitleLane.secondary.memoryKey(key + "other"))
    }
    @Test func legacyMemoryAndSecondaryOffsetsRoundTripIndependently() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SubtitleMemoryStore(directory: directory), base = "legacy-video"
        let primary = SubtitleMemory(sourceID: UUID(), videoID: "v", revision: nil, choice: .sidecar(name: "film.zh.srt", digest: "zh"), delay: 1.2)
        let secondary = SubtitleMemory(sourceID: primary.sourceID, videoID: "v", revision: nil, choice: .sidecar(name: "film.en.vtt", digest: "en"), delay: -0.7)
        try store.set(primary, for: base)
        try store.set(secondary, for: SubtitleLane.secondary.memoryKey(base))
        let saved = try store.load().value
        #expect(saved[base] == primary)
        #expect(saved[SubtitleLane.secondary.memoryKey(base)] == secondary)
        try store.set(nil, for: SubtitleLane.secondary.memoryKey(base))
        #expect(try store.load().value[base] == primary)
    }
    @Test func twoImportedCopiesSurviveOffAndOtherLaneReplacement() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SubtitleMemoryStore(directory: directory)
        let a = try store.makeImportedCopy(Data("zh".utf8), extension: "srt")
        let main = SubtitleMemory(sourceID: nil, videoID: "v", revision: nil, choice: .imported(file: a, name: "zh.srt", digest: "a"), delay: 0)
        // Persist each import as soon as created, just like the production session.
        try store.set(main, for: "v")
        let b = try store.makeImportedCopy(Data("en".utf8), extension: "vtt")
        let next = SubtitleMemory(sourceID: nil, videoID: "v", revision: nil, choice: .off, delay: 2, importedCopy: ImportedSubtitleCopy(file: b, name: "en.vtt", digest: "b"))
        try store.set(next, for: SubtitleLane.secondary.memoryKey("v"))
        try store.set(SubtitleMemory(sourceID: nil, videoID: "v", revision: nil, choice: .off, delay: 0, importedCopy: main.choice.importedCopy), for: "v")
        #expect(FileManager.default.fileExists(atPath: try store.importedURL(a).path))
        #expect(FileManager.default.fileExists(atPath: try store.importedURL(b).path))
    }
    @Test func videoRemovalClearsBothLanesWithoutRemovingAnotherVideo() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SubtitleMemoryStore(directory: directory)
        for key in ["v", SubtitleLane.secondary.memoryKey("v"), "other"] {
            try store.set(SubtitleMemory(sourceID: nil, videoID: key == "other" ? "other" : "v", revision: nil, choice: .off, delay: 0), for: key)
        }
        try store.remove(videoID: "v")
        #expect(Set(try store.load().value.keys) == ["other"])
    }
    @Test func sharedClockRespectsIndependentPositiveAndNegativeDelays() {
        let zh = [SubtitleCue(start: 1, end: 3, text: "中文")], en = [SubtitleCue(start: 2, end: 4, text: "English")]
        #expect(SubtitleCue.visible(zh, time: 2, delay: 1) == "中文")
        #expect(SubtitleCue.visible(en, time: 2, delay: -1) == "English")
        #expect(SubtitleCue.visible(zh, time: 4, delay: 1) == nil)
        #expect(SubtitleCue.visible(en, time: 3, delay: -1) == nil)
        #expect(SubtitleCue.visible(zh, time: 0, delay: -1) == "中文")
    }
    @Test func pendingImportSurvivesOtherLaneCollectionAndReleasesWhenAbandoned() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SubtitleMemoryStore(directory: directory)
        let name = try store.makeImportedCopy(Data("pending".utf8), extension: "srt")
        let file = try store.importedURL(name)
        var lease: SubtitleImportLease? = SubtitleImportLease(file: file)
        try withExtendedLifetime(lease) {
            try store.set(SubtitleMemory(sourceID: nil, videoID: "other", revision: nil, choice: .off, delay: 0), for: "other")
            #expect(FileManager.default.fileExists(atPath: file.path))
        }
        lease = nil
        try store.set(nil, for: "other")
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func subtitleScriptConversionConvertsCuesBothWaysAndFastPathsOriginal() {
        let traditional = [
            SubtitleCue(start: 0, end: 2, text: "歡迎來到繁體世界"),
            SubtitleCue(start: 3, end: 5, text: "電影院與電梯")
        ]
        #expect(SubtitleScriptConverter.convertCues(traditional, mode: .original) == traditional)

        let simplified = SubtitleScriptConverter.convertCues(traditional, mode: .simplified)
        #expect(simplified.count == 2)
        #expect(simplified[0].start == 0 && simplified[0].end == 2)
        #expect(simplified[0].text == "欢迎来到繁体世界")
        #expect(simplified[1].text == "电影院与电梯")

        let backToTraditional = SubtitleScriptConverter.convertCues(simplified, mode: .traditional)
        #expect(backToTraditional[0].text.contains("歡迎") && backToTraditional[0].text.contains("繁體"))
        #expect(backToTraditional[1].text.contains("電影院"))
    }

    @Test func assDialogueConversionPreservesStylesFontsTagsEscapesAndCommas() {
        let ass = """
        [Script Info]
        Title: 繁體測試影片
        ScriptType: v4.00+

        [V4+ Styles]
        Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
        Style: Default,方正黑體_GBK,20,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,2,2,10,10,10,1

        [Events]
        Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        Dialogue: 0,0:00:01.00,0:00:04.00,Default,說話者,0,0,0,,{\\pos(320,50)\\fn華康少女體\\fad(200,200)}歡迎來到\\N台灣, 朋友們！
        """

        #expect(SubtitleScriptConverter.convertASSDialogue(ass, mode: .original) == ass)

        let converted = SubtitleScriptConverter.convertASSDialogue(ass, mode: .simplified)
        // [Script Info] and [V4+ Styles] font names MUST remain untouched
        #expect(converted.contains("Title: 繁體測試影片"))
        #expect(converted.contains("Style: Default,方正黑體_GBK,20"))
        // Fields 1..9 (including Name field 說話者) MUST remain untouched
        #expect(converted.contains("Dialogue: 0,0:00:01.00,0:00:04.00,Default,說話者,0,0,0,,"))
        // Override block {\pos(320,50)\fn華康少女體\fad(200,200)} and \N MUST remain verbatim
        #expect(converted.contains("{\\pos(320,50)\\fn華康少女體\\fad(200,200)}"))
        #expect(converted.contains("欢迎来到\\N台湾, 朋友们！"))
    }

    @Test func onlineSubtitleQueryCleansNoisyFilenamesAndAppendsEpisodeCode() {
        #expect(OnlineSubtitleQuery.suggestedQuery(title: "Dune.Part.Two.2024.2160p.WEB-DL.H265.DV.HDR.DDP5.1.strm") == "Dune Part Two 2024")
        #expect(OnlineSubtitleQuery.suggestedQuery(title: "[SubGroup] Severance.S01E02.1080p.BluRay.x265.HEVC.mkv") == "Severance S01E02")
        #expect(OnlineSubtitleQuery.suggestedQuery(title: "第 2 集", seriesTitle: "三体", season: 1, episode: 2) == "三体 S01E02")
        #expect(OnlineSubtitleQuery.suggestedQuery(title: "Andor.S02E03.1080p.WEB-DL.mkv", season: 2, episode: 3) == "Andor S02E03")
    }
}
