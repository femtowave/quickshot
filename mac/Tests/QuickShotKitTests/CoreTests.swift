import XCTest
@testable import QuickShotKit

final class CoreTests: XCTestCase {
    func testClockRecoversOnlyShortStaticGaps() {
        XCTAssertEqual(Recorder.stillTicks(next: 30, frame: 41, changed: false), 30..<41)
        XCTAssertTrue(Recorder.stillTicks(next: 30, frame: 41, changed: true).isEmpty)
        XCTAssertTrue(Recorder.stillTicks(next: 0, frame: 4, changed: false).isEmpty)
        XCTAssertTrue(Recorder.stillTicks(next: 60, frame: 60, changed: false).isEmpty)
        XCTAssertTrue(Recorder.stillTicks(next: 60, frame: 76, changed: false).isEmpty)
    }

    func testSelectionMatchesWindows() {
        var s = Selection(width: 800, height: 600, pointer: Point(0, 0))
        s.begin(Point(799, 599), 6); s.end(Point(0, 0))
        XCTAssertEqual(s.r, Box(0, 0, 800, 600))
        s.begin(Point(0, 0), 6); s.end(Point(60, 30))
        XCTAssertEqual(s.r, Box(left: 60, top: 30, right: 800, bottom: 600))
        s.begin(Point(200, 200), 6); s.end(Point(-200, -200))
        XCTAssertEqual(s.r, Box(0, 0, 740, 570))
        s.begin(Point(740, 200), 6); s.end(Point(760, 200))
        XCTAssertEqual(s.r.width, 760)
        s.begin(Point(781, 580), 6); s.end(Point(781, 580))
        XCTAssertFalse(s.valid)
    }

    func testToolbarFitAndTargets() {
        let targets: [(Int, Action)] = [(66, .copy), (181, .save), (293, .record), (379, .tool(.arrow)),
                                        (431, .tool(.box)), (483, .tool(.mask)), (535, .tool(.undo)), (584, .cancel)]
        for w in [640, 768, 1080, 1366, 1920, 3840] {
            for zoom in [1, 1.25, 1.5, 2, 2.5, 3] as [CGFloat] {
                for x in [-w, 0, 1920] {
                    let m = Box(x, 120, w, 1080)
                    for r in [m, Box(x, 120, 32, 32), Box(x + w - 32, 1168, 32, 32)] {
                        let t = Toolbar(selection: r, screen: m, scale: zoom), b = t.bounds
                        XCTAssert(b.left >= m.left && b.right <= m.right && b.top >= m.top && b.bottom <= m.bottom)
                        if CGFloat(w) >= 638 * zoom { XCTAssertEqual(t.zoom, zoom) }
                        let y = b.top + t.px(28)
                        for (center, action) in targets {
                            XCTAssertEqual(t.hit(Point(b.left + t.px(center), y)), action)
                        }
                        XCTAssertEqual(t.hit(Point(b.left - 1, y)), Action.none)
                        XCTAssertEqual(t.hit(Point(b.right, y)), Action.none)
                    }
                }
            }
        }
    }

    func testBadgesStayVisibleAndApart() {
        for (w, h) in [(1280, 800), (1440, 900), (2560, 1600), (3024, 1964), (5120, 2880)] {
            let m = Box(0, 0, w, h)
            for scale in [1, 2] as [CGFloat] {
                for r in [m, Box(0, 0, 40, 40), Box(w - 40, h - 40, 40, 40), Box(w / 4, h / 4, w / 2, h / 2)] {
                    let t = Toolbar(selection: r, screen: m, scale: scale)
                    let b = t.badges(selection: r, screen: m)
                    for x in [b.size, b.audio] {
                        XCTAssert(x.left >= 0 && x.top >= 0 && x.right <= w && x.bottom <= h)
                        XCTAssertFalse(x.intersects(t.bounds))
                    }
                    XCTAssertFalse(b.size.intersects(b.audio))
                }
            }
        }
    }

    func testRecordingArea() {
        XCTAssertFalse(RecordingArea.allowed(Box(0, 0, 31, 100)))
        XCTAssertTrue(RecordingArea.allowed(Box(0, 0, 32, 32)))
        XCTAssertTrue(RecordingArea.allowed(Box(0, 0, 4096, 2160)))
        for (w, h) in [(5120, 2880), (4112, 2658), (6016, 3384), (2880, 5120), (4096, 2161)] {
            let size = RecordingArea.outputSize(Box(0, 0, w, h))
            XCTAssertTrue(RecordingArea.allowed(Box(0, 0, w, h)))
            XCTAssert(size.width <= 4096 && size.height <= 4096 && size.width * size.height <= 4096 * 2160)
            XCTAssert(size.width % 2 == 0 && size.height % 2 == 0)
            XCTAssertEqual(Double(size.width) / Double(size.height), Double(w) / Double(h), accuracy: 0.002)
        }
        XCTAssert(RecordingArea.outputSize(Box(0, 0, 401, 251)) == (402, 252))
        XCTAssertFalse(RecordingArea.allowed(Box(0, 0, 6000, 32)))
        XCTAssertEqual(RecordingArea.even(Box(10, 10, 33, 34), screenWidth: 100, screenHeight: 100), Box(10, 10, 34, 34))
        XCTAssertEqual(RecordingArea.even(Box(67, 0, 33, 101), screenWidth: 100, screenHeight: 101), Box(66, 0, 34, 100))
        let m = Box(0, 0, 1440, 900)
        for a in [m, Box(0, 0, 700, 900), Box(740, 0, 700, 900), Box(100, 100, 50, 50)] {
            let p = RecordingArea.controlOrigin(a, screen: m, width: 279, height: 48, gap: 10)
            XCTAssert(p.x >= 0 && p.y >= 0 && p.x + 279 <= 1440 && p.y + 48 <= 900)
        }
    }

    func testShortcutsSurviveInputMethods() {
        XCTAssertEqual(shortcutLetter("S", keyCode: 1), "s")
        XCTAssertEqual(shortcutLetter("ㄋ", keyCode: 1), "s")
        XCTAssertEqual(shortcutLetter("ㄐ", keyCode: 15), "r")
        XCTAssertEqual(shortcutLetter("r", keyCode: 31), "r") // Dvorak position
        XCTAssertNil(shortcutLetter("1", keyCode: 18))
    }

    func testLanguages() {
        for t in ["zh-Hant-TW", "zh-TW", "zh_HK", "zh-Hant", "zh-MO"] { XCTAssertEqual(Language.resolve(t), .traditional, t) }
        for t in ["zh-Hans-CN", "zh-CN", "zh", "zh-Hans-HK"] { XCTAssertEqual(Language.resolve(t), .simplified, t) }
        for t in ["en-US", "ja", ""] { XCTAssertEqual(Language.resolve(t), .english, t) }
        for lang in Language.allCases { XCTAssertEqual(Language.resolve(lang.tag), lang) }
    }

    func testMixerFillsGapsAndSums() {
        var m = Mixer()
        m.add(source: 0, at: 0, [Float](repeating: 0.5, count: 200))
        m.add(source: 1, at: 50, [Float](repeating: 0.75, count: 200))
        let out = m.take(until: 200)
        XCTAssertEqual(out.count, 400)
        XCTAssertEqual([out[0], out[100], out[298], out[300]], [0.5, 1, 0.75, 0])
    }

    func testMixerJitterGapsAndLateSamples() {
        var m = Mixer()
        let block = [Float](repeating: 0.25, count: 960)
        m.add(source: 0, at: 0, block)
        m.add(source: 0, at: 500, block) // 20 frames late: joined
        m.add(source: 0, at: 5000, block) // a real gap
        let out = m.take(until: 6000)
        XCTAssert(out[..<1920].allSatisfy { $0 == 0.25 })
        XCTAssert(out[1920..<10000].allSatisfy { $0 == 0 })
        XCTAssert(out[10000..<10960].allSatisfy { $0 == 0.25 })

        var late = Mixer()
        XCTAssertEqual(late.take(until: 100), [Float](repeating: 0, count: 200))
        late.add(source: 0, at: 50, [Float](repeating: 0.5, count: 200))
        let rest = late.take(until: 200)
        XCTAssert(rest[..<100].allSatisfy { $0 == 0.5 } && rest[100...].allSatisfy { $0 == 0 })
        late.add(source: 1, at: 0, [Float](repeating: .nan, count: 1000))
        XCTAssert(late.take(until: 400).allSatisfy { $0.isFinite })
    }
}
