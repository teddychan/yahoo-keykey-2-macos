import XCTest
import KeyKeyEngine
@testable import KeyKeyApp

// Covers Preferences (typed UserDefaults accessors + clamping), the CangjieVersion enum, and the
// 注音鍵盤 choice (ZhuyinLayout, whose cases the engine owns).
// Each test writes explicit values into UserDefaults.standard (the domain Preferences reads),
// so ordering between tests does not matter.
final class PreferencesTests: XCTestCase {
    private let defaults = UserDefaults.standard

    override func tearDown() {
        for key in ["candidateFontSize", "associatedPhrasesEnabled", "fullWidthPunctuationEnabled",
                    "outputSimplifiedEnabled", "cangjieVersion", "associationContinuationOnly",
                    "codeHintEnabled", "associationSelectionTrigger", "strokeConfirmationEnabled",
                    "adaptiveCandidateOrderEnabled", "zhuyinLayout", "zhuyinSmartEnabled",
                    "shiftSpaceFullWidthSpaceEnabled", "completionsEnabled",
                    "ambiguousCodeSpaceHoldEnabled", "capsLockSwitchEnabled",
                    "quickEnglishEnabled"] {
            defaults.removeObject(forKey: key)
        }
        super.tearDown()
    }

    // MARK: candidateFontSize clamping

    func testFontSizeGetterClampsBelowMin() {
        defaults.set(5.0, forKey: "candidateFontSize")       // raw, below min
        XCTAssertEqual(Preferences.candidateFontSize, 14)    // clamped up to minFontSize
    }

    func testFontSizeGetterClampsAboveMax() {
        defaults.set(40.0, forKey: "candidateFontSize")      // raw, above max
        XCTAssertEqual(Preferences.candidateFontSize, 28)    // clamped down to maxFontSize
    }

    func testFontSizeGetterPreservesInRange() {
        defaults.set(20.0, forKey: "candidateFontSize")
        XCTAssertEqual(Preferences.candidateFontSize, 20)
    }

    func testFontSizeSetterClampsBothEnds() {
        Preferences.candidateFontSize = 100                  // setter clamps before storing
        XCTAssertEqual(defaults.double(forKey: "candidateFontSize"), 28)
        Preferences.candidateFontSize = 1
        XCTAssertEqual(defaults.double(forKey: "candidateFontSize"), 14)
    }

    func testFontSizeConstants() {
        XCTAssertEqual(Preferences.minFontSize, 14)
        XCTAssertEqual(Preferences.maxFontSize, 28)
        XCTAssertEqual(Preferences.defaultFontSize, 18)
    }

    // MARK: bool accessors round-trip

    func testBoolAccessorsRoundTrip() {
        Preferences.associatedPhrasesEnabled = true
        XCTAssertTrue(Preferences.associatedPhrasesEnabled)
        Preferences.associatedPhrasesEnabled = false
        XCTAssertFalse(Preferences.associatedPhrasesEnabled)

        Preferences.fullWidthPunctuationEnabled = true
        XCTAssertTrue(Preferences.fullWidthPunctuationEnabled)
        Preferences.fullWidthPunctuationEnabled = false
        XCTAssertFalse(Preferences.fullWidthPunctuationEnabled)

        Preferences.outputSimplifiedEnabled = true
        XCTAssertTrue(Preferences.outputSimplifiedEnabled)
        Preferences.outputSimplifiedEnabled = false
        XCTAssertFalse(Preferences.outputSimplifiedEnabled)

        Preferences.associationContinuationOnly = true
        XCTAssertTrue(Preferences.associationContinuationOnly)
        Preferences.associationContinuationOnly = false
        XCTAssertFalse(Preferences.associationContinuationOnly)

        Preferences.codeHintEnabled = true
        XCTAssertTrue(Preferences.codeHintEnabled)
        Preferences.codeHintEnabled = false
        XCTAssertFalse(Preferences.codeHintEnabled)

        Preferences.strokeConfirmationEnabled = true
        XCTAssertTrue(Preferences.strokeConfirmationEnabled)
        Preferences.strokeConfirmationEnabled = false
        XCTAssertFalse(Preferences.strokeConfirmationEnabled)

        Preferences.ambiguousCodeSpaceHoldEnabled = true
        XCTAssertTrue(Preferences.ambiguousCodeSpaceHoldEnabled)
        Preferences.ambiguousCodeSpaceHoldEnabled = false
        XCTAssertFalse(Preferences.ambiguousCodeSpaceHoldEnabled)

        Preferences.completionsEnabled = true
        XCTAssertTrue(Preferences.completionsEnabled)
        Preferences.completionsEnabled = false
        XCTAssertFalse(Preferences.completionsEnabled)

        Preferences.adaptiveCandidateOrderEnabled = false
        XCTAssertFalse(Preferences.adaptiveCandidateOrderEnabled)
        Preferences.adaptiveCandidateOrderEnabled = true
        XCTAssertTrue(Preferences.adaptiveCandidateOrderEnabled)

        Preferences.shiftSpaceFullWidthSpaceEnabled = true
        XCTAssertTrue(Preferences.shiftSpaceFullWidthSpaceEnabled)
        Preferences.shiftSpaceFullWidthSpaceEnabled = false
        XCTAssertFalse(Preferences.shiftSpaceFullWidthSpaceEnabled)

        Preferences.capsLockSwitchEnabled = true
        XCTAssertTrue(Preferences.capsLockSwitchEnabled)
        Preferences.capsLockSwitchEnabled = false
        XCTAssertFalse(Preferences.capsLockSwitchEnabled)

        Preferences.quickEnglishEnabled = false
        XCTAssertFalse(Preferences.quickEnglishEnabled)
        Preferences.quickEnglishEnabled = true
        XCTAssertTrue(Preferences.quickEnglishEnabled)
    }

    // Issue #61: absent (never set) must read false, so an existing install keeps today's
    // Space behaviour until the user opts in.
    func testStrokeConfirmationDefaultsOffWhenAbsent() {
        defaults.removeObject(forKey: "strokeConfirmationEnabled")
        XCTAssertFalse(Preferences.strokeConfirmationEnabled)
    }

    // Issue #189: absent (never set) must read false, so Space keeps committing the first
    // candidate of an ambiguous 倉頡 code until the user opts in.
    func testAmbiguousCodeSpaceHoldDefaultsOffWhenAbsent() {
        defaults.removeObject(forKey: "ambiguousCodeSpaceHoldEnabled")
        XCTAssertFalse(Preferences.ambiguousCodeSpaceHoldEnabled)
    }

    // Absent (never set) must read false, so each code keeps offering only its own characters
    // until the user turns completions on.
    func testCompletionsDefaultOffWhenAbsent() {
        defaults.removeObject(forKey: "completionsEnabled")
        XCTAssertFalse(Preferences.completionsEnabled)
    }

    // Issue #135: absent (never set) must read false, so Shift + Space keeps behaving like Space
    // on an existing install until the user opts in.
    func testShiftSpaceFullWidthSpaceDefaultsOffWhenAbsent() {
        defaults.removeObject(forKey: "shiftSpaceFullWidthSpaceEnabled")
        XCTAssertFalse(Preferences.shiftSpaceFullWidthSpaceEnabled)
    }

    // Package.swift defines KEYKEY_USER_PHRASES for the debug configuration, and every test of the
    // Debug-only phrase file sits behind it. This fails if the define goes missing, rather than
    // letting those tests drop out of the run without a word.
    func testTheUserPhraseFlagIsOnInDebugTestBuilds() {
        #if DEBUG && !KEYKEY_USER_PHRASES
        XCTFail("KEYKEY_USER_PHRASES is not defined in a debug build of Packages/KeyKeyApp")
        #endif
    }

    #if KEYKEY_USER_PHRASES
    // 只用我的詞語 (issue #188, Debug builds only): registered off, and round-trips.
    func testUserPhrasesOnlyIsRegisteredOffAndRoundTrips() {
        defaults.removeObject(forKey: "userPhrasesOnlyEnabled")
        defer { defaults.removeObject(forKey: "userPhrasesOnlyEnabled") }
        Preferences.registerDefaults()
        XCTAssertEqual(defaults.object(forKey: "userPhrasesOnlyEnabled") as? Bool, false)
        XCTAssertFalse(Preferences.userPhrasesOnlyEnabled)
        Preferences.userPhrasesOnlyEnabled = true
        XCTAssertTrue(Preferences.userPhrasesOnlyEnabled)
        XCTAssertTrue(defaults.bool(forKey: "userPhrasesOnlyEnabled"))
        Preferences.userPhrasesOnlyEnabled = false
        XCTAssertFalse(Preferences.userPhrasesOnlyEnabled)
    }
    #endif

    // Issues #203, #205: the Caps Lock switch is OFF by default, so an existing install keeps Caps
    // Lock as a capitals key until the user opts in; 臨時英數 is ON, as it always was. The
    // registration is what an install that never touched them relies on, so it is checked
    // directly: an unregistered key would read false.
    func testCapsLockSwitchIsRegisteredOffAndQuickEnglishOn() {
        Preferences.registerDefaults()
        let registered = defaults.volatileDomain(forName: UserDefaults.registrationDomain)
        XCTAssertEqual(registered["capsLockSwitchEnabled"] as? Bool, false)
        XCTAssertEqual(registered["quickEnglishEnabled"] as? Bool, true)
        defaults.removeObject(forKey: "capsLockSwitchEnabled")
        defaults.removeObject(forKey: "quickEnglishEnabled")
        XCTAssertFalse(Preferences.capsLockSwitchEnabled)
        XCTAssertTrue(Preferences.quickEnglishEnabled)
    }

    // A user's own choice survives registration: registering again never rewrites a stored value.
    func testStoredChoicesSurviveRegistration() {
        Preferences.quickEnglishEnabled = false
        Preferences.capsLockSwitchEnabled = true
        Preferences.registerDefaults()
        XCTAssertFalse(Preferences.quickEnglishEnabled)
        XCTAssertTrue(Preferences.capsLockSwitchEnabled)
    }

    // Issue #85: this is the one new toggle that defaults ON, so the registered default is what
    // an existing install relies on. Written explicitly rather than removing the key and reading,
    // because `bool(forKey:)` on a truly absent key with no registration returns false — the
    // opposite of the intended default. testRegisterDefaultsSuppliesSensibleFirstLaunchValues
    // covers the registration itself.
    func testAdaptiveCandidateOrderRoundTripsBothWays() {
        defaults.set(false, forKey: "adaptiveCandidateOrderEnabled")
        XCTAssertFalse(Preferences.adaptiveCandidateOrderEnabled)
        defaults.set(true, forKey: "adaptiveCandidateOrderEnabled")
        XCTAssertTrue(Preferences.adaptiveCandidateOrderEnabled)
    }

    // MARK: cangjieVersion

    func testCangjieVersionRoundTrip() {
        Preferences.cangjieVersion = .v3
        XCTAssertEqual(Preferences.cangjieVersion, .v3)
        Preferences.cangjieVersion = .v5
        XCTAssertEqual(Preferences.cangjieVersion, .v5)
    }

    func testCangjieVersionUnknownRawFallsBackToV5() {
        defaults.set("99", forKey: "cangjieVersion")         // not a valid case
        XCTAssertEqual(Preferences.cangjieVersion, .v5)
    }

    func testCangjieVersionAbsentFallsBackToV5() {
        defaults.removeObject(forKey: "cangjieVersion")
        XCTAssertEqual(Preferences.cangjieVersion, .v5)
    }

    // MARK: associationSelectionTrigger

    func testAssociationTriggerRoundTrip() {
        Preferences.associationSelectionTrigger = .shift
        XCTAssertEqual(Preferences.associationSelectionTrigger, .shift)
        Preferences.associationSelectionTrigger = .number
        XCTAssertEqual(Preferences.associationSelectionTrigger, .number)
        // 大千 by default: the layout on a Taiwanese keyboard, and the original Yahoo! KeyKey's.
        XCTAssertEqual(Preferences.zhuyinLayout, .dachen)
    }

    func testAssociationTriggerUnknownRawFallsBackToNumber() {
        defaults.set("zzz", forKey: "associationSelectionTrigger")   // not a valid case
        XCTAssertEqual(Preferences.associationSelectionTrigger, .number)
        // 大千 by default: the layout on a Taiwanese keyboard, and the original Yahoo! KeyKey's.
        XCTAssertEqual(Preferences.zhuyinLayout, .dachen)
    }

    func testAssociationTriggerAbsentFallsBackToNumber() {
        defaults.removeObject(forKey: "associationSelectionTrigger")
        XCTAssertEqual(Preferences.associationSelectionTrigger, .number)
        // 大千 by default: the layout on a Taiwanese keyboard, and the original Yahoo! KeyKey's.
        XCTAssertEqual(Preferences.zhuyinLayout, .dachen)
    }

    func testAssociationTriggerRawValues() {
        XCTAssertEqual(AssociationTrigger.number.rawValue, "number")
        XCTAssertEqual(AssociationTrigger.shift.rawValue, "shift")
    }

    func testAssociationTriggerInitFromRawValue() {
        XCTAssertEqual(AssociationTrigger(rawValue: "number"), .number)
        XCTAssertEqual(AssociationTrigger(rawValue: "shift"), .shift)
        XCTAssertNil(AssociationTrigger(rawValue: "x"))
    }

    // MARK: registerDefaults

    func testRegisterDefaultsSuppliesSensibleFirstLaunchValues() {
        for key in ["candidateFontSize", "associatedPhrasesEnabled", "fullWidthPunctuationEnabled",
                    "outputSimplifiedEnabled", "cangjieVersion", "associationContinuationOnly",
                    "codeHintEnabled", "associationSelectionTrigger", "strokeConfirmationEnabled",
                    "adaptiveCandidateOrderEnabled", "zhuyinLayout", "zhuyinSmartEnabled",
                    "shiftSpaceFullWidthSpaceEnabled", "completionsEnabled",
                    "ambiguousCodeSpaceHoldEnabled", "capsLockSwitchEnabled",
                    "quickEnglishEnabled"] {
            defaults.removeObject(forKey: key)
        }
        Preferences.registerDefaults()
        XCTAssertTrue(Preferences.associatedPhrasesEnabled)
        XCTAssertTrue(Preferences.fullWidthPunctuationEnabled)
        XCTAssertFalse(Preferences.outputSimplifiedEnabled)
        XCTAssertFalse(Preferences.associationContinuationOnly)
        XCTAssertFalse(Preferences.codeHintEnabled)
        XCTAssertFalse(Preferences.strokeConfirmationEnabled)
        XCTAssertFalse(Preferences.ambiguousCodeSpaceHoldEnabled)
        // ON by default (issue #85): 2.13.0 must not change how an existing install ranks
        // candidates. Asserted HERE and not only via tearDown, because a registered default
        // outlives removeObject — a key missing from the removal list above could otherwise pass
        // on a value some earlier test left behind.
        XCTAssertTrue(Preferences.adaptiveCandidateOrderEnabled)
        XCTAssertFalse(Preferences.shiftSpaceFullWidthSpaceEnabled)
        XCTAssertFalse(Preferences.capsLockSwitchEnabled)
        XCTAssertTrue(Preferences.quickEnglishEnabled)
        XCTAssertFalse(Preferences.completionsEnabled)
        XCTAssertEqual(Preferences.cangjieVersion, .v5)
        XCTAssertEqual(Preferences.associationSelectionTrigger, .number)
        // 大千 by default: the layout on a Taiwanese keyboard, and the original Yahoo! KeyKey's.
        XCTAssertEqual(Preferences.zhuyinLayout, .dachen)
        // 智慧選字 is off by default, so existing ㄅ半 users keep one character at a time until they opt in.
        XCTAssertFalse(Preferences.zhuyinSmartEnabled)
        XCTAssertEqual(Preferences.candidateFontSize, 18)    // defaultFontSize
    }

    // MARK: CangjieVersion enum

    func testCangjieVersionRawValues() {
        XCTAssertEqual(CangjieVersion.v5.rawValue, "5")
        XCTAssertEqual(CangjieVersion.v3.rawValue, "3")
    }

    func testCangjieVersionInitFromRawValue() {
        XCTAssertEqual(CangjieVersion(rawValue: "5"), .v5)
        XCTAssertEqual(CangjieVersion(rawValue: "3"), .v3)
        XCTAssertNil(CangjieVersion(rawValue: "x"))
    }

    // MARK: zhuyinLayout (注音鍵盤)

    func testZhuyinLayoutRoundTrip() {
        Preferences.zhuyinLayout = .eten
        XCTAssertEqual(Preferences.zhuyinLayout, .eten)
        XCTAssertEqual(defaults.string(forKey: "zhuyinLayout"), "eten")
        Preferences.zhuyinLayout = .dachen
        XCTAssertEqual(Preferences.zhuyinLayout, .dachen)
    }

    func testZhuyinLayoutUnknownRawFallsBackToDachen() {
        defaults.set("ibm", forKey: "zhuyinLayout")   // a layout this app does not ship
        XCTAssertEqual(Preferences.zhuyinLayout, .dachen)
    }

    func testZhuyinLayoutAbsentFallsBackToDachen() {
        defaults.removeObject(forKey: "zhuyinLayout")
        XCTAssertEqual(Preferences.zhuyinLayout, .dachen)
    }

    // The raw values are what is on disk, so changing one resets every user's keyboard.
    func testZhuyinLayoutRawValues() {
        XCTAssertEqual(ZhuyinLayout.dachen.rawValue, "dachen")
        XCTAssertEqual(ZhuyinLayout.eten.rawValue, "eten")
        XCTAssertEqual(ZhuyinLayout(rawValue: "dachen"), .dachen)
        XCTAssertEqual(ZhuyinLayout.hsu.rawValue, "hsu")
        XCTAssertEqual(ZhuyinLayout(rawValue: "eten"), .eten)
        XCTAssertEqual(ZhuyinLayout(rawValue: "hsu"), .hsu)
        XCTAssertNil(ZhuyinLayout(rawValue: "ibm"))   // a layout this app does not ship
    }

    func testZhuyinSmartRoundTripsThroughDefaults() {
        Preferences.zhuyinSmartEnabled = false
        XCTAssertFalse(Preferences.zhuyinSmartEnabled)
        XCTAssertEqual(defaults.object(forKey: "zhuyinSmartEnabled") as? Bool, false)
        Preferences.zhuyinSmartEnabled = true
        XCTAssertTrue(Preferences.zhuyinSmartEnabled)
    }
}
