import XCTest

/// Walks every main screen with canned AI and food data (no network), saving screenshots to /tmp/clearbite-shots.
final class FlowTests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(_ args: [String]) {
        app.launchArguments = ["-uiTest", "-mockAI", "-mockFood", "-resetAll"] + args
        app.launch()
    }

    private func snap(_ name: String) {
        let dir = URL(fileURLWithPath: "/tmp/clearbite-shots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: dir.appendingPathComponent("\(name).png"))
    }

    private func pause(_ seconds: Double = 0.8) {
        Thread.sleep(forTimeInterval: seconds)
    }

    private let singles: [String: String] = [
        "age": "16_19", "sex": "female", "cycle": "sometimes", "skinType": "oily", "severity": "moderate", "duration": "1_3",
        "family": "yes", "dairy": "2_3", "milkType": "low", "whey": "sometimes", "sugaryDrinks": "2_3", "sweets": "daily",
        "refined": "some", "fastFood": "2_3", "chocolate": "weekly", "veggies": "2_3", "fish": "rarely", "alcohol": "never",
        "exercise": "1_2", "shower": "sometimes", "pillow": "biweekly", "touch": "often", "treatment": "no", "makeup": "sometimes",
        "goal": "triggers",
    ]
    private let multis: [String: [String]] = [
        "types": ["whiteheads", "red", "marks"], "suspects": ["dairy", "sugar"], "routine": ["cleanser", "moisturizer"],
    ]
    private let shotsAt: Set<String> = ["age", "skinType", "severity", "types", "zones", "dairy", "suspects", "sleep", "stress", "routine", "goal"]

    func test1_quiz() {
        launch([])
        XCTAssertTrue(app.buttons["startQuiz"].waitForExistence(timeout: 10))
        snap("01-welcome")
        app.buttons["startQuiz"].tap()
        pause()

        var intros = 0
        var answered: [String] = []
        for _ in 0..<90 {
            if app.buttons["buildProfile"].exists { break }
            let go = app.buttons["sectionGo"]
            if go.exists, go.isHittable {
                intros += 1
                if intros <= 2 { snap(String(format: "02-intro-%d", intros)) }
                go.tap()
                pause()
                continue
            }
            let title = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'q.'")).firstMatch
            guard title.waitForExistence(timeout: 4) else { continue }
            let id = String(title.identifier.dropFirst(2))
            if answered.last == id { pause(0.5); continue }
            answered.append(id)

            if id == "zones" {
                for zone in ["zone.jawline", "zone.chin", "zone.forehead", "zone.back"] { app.descendants(matching: .any)[zone].firstMatch.tap() }
                snap("03-q-zones")
                app.buttons["continue"].tap()
            } else if let picks = multis[id] {
                for p in picks { app.buttons["option.\(p)"].firstMatch.tap() }
                if shotsAt.contains(id) { snap("03-q-\(id)") }
                app.buttons["continue"].tap()
            } else if ["sleep", "stress", "water"].contains(id) {
                if id == "sleep" { app.sliders["slider.sleep"].adjust(toNormalizedSliderPosition: 0.42) }
                if id == "stress" { app.sliders["slider.stress"].adjust(toNormalizedSliderPosition: 0.8) }
                if shotsAt.contains(id) { snap("03-q-\(id)") }
                app.buttons["continue"].tap()
            } else {
                let option = app.buttons["option.\(singles[id] ?? "")"].firstMatch
                let pick = option.exists ? option : app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'option.'")).firstMatch
                if shotsAt.contains(id) { snap("03-q-\(id)") }
                pick.tap()
                if shotsAt.contains(id) {
                    pause(0.15)
                    snap("03-q-\(id)-picked")
                }
            }
            pause()
        }
        XCTAssertTrue(app.buttons["buildProfile"].waitForExistence(timeout: 5), "never reached the end; answered \(answered)")
        XCTAssertGreaterThanOrEqual(answered.count, 28, "answered \(answered)")
        snap("04-ready")
        app.buttons["buildProfile"].tap()
        pause(1.6)
        snap("05-analyzing")
        let headline = app.staticTexts["profileHeadline"]
        XCTAssertTrue(headline.waitForExistence(timeout: 20))
        pause(1.2)
        snap("06-reveal")
        app.swipeUp()
        pause(0.6)
        snap("06-reveal-2")
        app.swipeUp()
        pause(0.6)
        snap("06-reveal-3")
        app.buttons["startScanning"].tap()
        XCTAssertTrue(app.buttons["scanBarcode"].waitForExistence(timeout: 5))
        pause(0.6)
        snap("07-scan-empty")
    }

    private func lookUp(_ code: String) {
        app.buttons["typeBarcode"].tap()
        let field = app.textFields["barcodeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        pause(0.6)
        field.tap()
        field.typeText(code)
        app.buttons["lookUp"].tap()
        XCTAssertTrue(app.staticTexts["resultTitle"].waitForExistence(timeout: 10))
    }

    func test2_barcode() {
        launch(["-seedProfile"])
        XCTAssertTrue(app.buttons["scanBarcode"].waitForExistence(timeout: 10))
        lookUp("5449000000996")
        XCTAssertTrue(app.staticTexts["aiSummary"].waitForExistence(timeout: 10))
        pause(1.2)
        snap("10-result-coke")
        app.swipeUp()
        pause(0.5)
        snap("11-result-coke-2")
        app.buttons["ateThis"].tap()
        XCTAssertTrue(app.staticTexts["checkInLine"].waitForExistence(timeout: 5))
        pause(0.5)
        snap("12-result-coke-eaten")
        app.buttons["closeResult"].tap()
        pause(1)
        snap("13-scan-today")

        lookUp("0748927052138")
        XCTAssertTrue(app.staticTexts["aiSummary"].waitForExistence(timeout: 10))
        pause(1.2)
        snap("14-result-whey")
        app.buttons["closeResult"].tap()
        pause(1)

        lookUp("0030000010402")
        XCTAssertTrue(app.staticTexts["aiSummary"].waitForExistence(timeout: 10))
        pause(1.2)
        snap("15-result-oats")
        app.buttons["closeResult"].tap()
        pause(1)

        // A barcode the database doesn't have.
        app.buttons["typeBarcode"].tap()
        let field = app.textFields["barcodeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        pause(0.6)
        field.tap()
        field.typeText("1234567890128")
        app.buttons["lookUp"].tap()
        pause(1.5)
        snap("16-not-found")
    }

    func test3_photo() {
        launch(["-seedProfile", "-noCamera"])
        XCTAssertTrue(app.buttons["snapFood"].waitForExistence(timeout: 10))
        app.buttons["snapFood"].tap()
        XCTAssertTrue(app.buttons["samplePhoto"].waitForExistence(timeout: 5))
        snap("20-no-camera")
        app.buttons["samplePhoto"].tap()
        pause(0.7)
        snap("21-photo-analyzing")
        XCTAssertTrue(app.staticTexts["resultTitle"].waitForExistence(timeout: 10))
        pause(1.2)
        snap("22-result-photo")
        app.swipeUp()
        pause(0.5)
        snap("23-result-photo-2")
    }

    func test4_checkIns() {
        launch(["-seedProfile", "-seedHistory", "-tab", "2"])
        XCTAssertTrue(app.buttons["answer.worse"].waitForExistence(timeout: 10))
        pause(0.6)
        snap("30-checkins")
        app.buttons["answer.worse"].tap()
        pause(1)
        snap("31-checkins-answered")
    }

    func test5_historyAndProfile() {
        launch(["-seedProfile", "-seedHistory", "-tab", "1"])
        pause(1.5)
        snap("40-history")
        app.tabBars.buttons["Scan"].tap()
        pause(1)
        snap("41-scan-home")
        app.tabBars.buttons["Profile"].tap()
        pause(1)
        snap("42-profile")
        app.swipeUp()
        pause(0.5)
        snap("43-profile-2")
        app.swipeUp()
        app.swipeUp()
        pause(0.5)
        snap("44-profile-3")
    }
}
