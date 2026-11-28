import XCTest
@testable import MusicNotch

final class PresetTests: XCTestCase {
    func testEveryBuiltInAppliesAndIsRecognisedAsActive() {
        let settings = Settings.shared
        let original = settings.snapshot()
        defer { settings.restore(original) }

        for preset in BuiltInPresets.all {
            settings.apply(preset)
            XCTAssertTrue(settings.isActive(preset), "\(preset.name) should be active right after applying")
            XCTAssertEqual(BuiltInPresets.all.filter(settings.isActive).map(\.id), [preset.id],
                           "only \(preset.name) should match")
        }
    }

    func testBuiltInsAreAllDifferent() {
        let values = BuiltInPresets.all.map(\.values)
        for (i, a) in values.enumerated() {
            for b in values[(i + 1)...] { XCTAssertNotEqual(a, b) }
        }
    }

    func testTweakingBreaksTheMatchAndUndoRestores() {
        let settings = Settings.shared
        let original = settings.snapshot()
        defer { settings.restore(original) }

        let neon = BuiltInPresets.all.first { $0.id == "neon" }!
        let before = settings.snapshot()
        settings.apply(neon)
        settings.glowStrength = 0.5
        XCTAssertFalse(settings.isActive(neon))
        settings.restore(before)
        XCTAssertEqual(settings.snapshot(), before)
    }

    func testUserPresetSaveUpdateDelete() {
        let settings = Settings.shared
        let original = settings.snapshot(), saved = settings.userPresets
        defer { settings.restore(original); settings.userPresets = saved }

        settings.saveCurrent(named: "Mine", accent: .systemPink)
        let mine = settings.userPresets.last!
        XCTAssertTrue(settings.isActive(mine))
        settings.size = settings.size == .large ? .compact : .large
        XCTAssertFalse(settings.isActive(mine))
        settings.updateUserPreset(mine)
        XCTAssertTrue(settings.isActive(settings.userPresets.last!))
        settings.delete(mine)
        XCTAssertFalse(settings.userPresets.contains { $0.id == mine.id })
    }

    func testOldSavedPresetMissingNewKeysStillLoads() throws {
        let json = #"{"glow":false,"size":"large"}"#.data(using: .utf8)!
        let s = try JSONDecoder().decode(SettingsSnapshot.self, from: json)
        XCTAssertEqual(s.glow, false)
        XCTAssertEqual(s.size, .large)
        XCTAssertEqual(s.islandStyle, SettingsSnapshot().islandStyle)
    }
}
