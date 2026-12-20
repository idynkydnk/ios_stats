import XCTest
import UIKit

final class RankingLayoutUITests: XCTestCase {
    @MainActor
    func testNumbersMatchPlayerTextSize() throws {
        let app = XCUIApplication()
        app.launchEnvironment = ["QA_WIDTH": "402", "QA_TEXT_SIZE": "large", "QA_RECORDS": "readability"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.scrollViews["ranking-viewport"].waitForExistence(timeout: 15))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Daily and season stats at default text size"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        for name in ["Alex Lee", "Sam Kim"] {
            let nameHeight = try textHeight(app.staticTexts["ranking-\(name)-name"])
            XCTAssertGreaterThan(nameHeight, 9)
            let metrics = ["rank", "rating", "wins", "losses"] + (name == "Alex Lee" ? ["plusminus"] : [])
            for metric in metrics {
                let height = try textHeight(app.staticTexts["ranking-\(name)-\(metric)"])
                XCTAssertGreaterThanOrEqual(height, nameHeight * 0.85, "\(name) \(metric) shrank below row text size")
            }
        }
    }

    // A cell's frame can be full height while its digits are drawn much smaller.
    // Count rows of visible text against the fixture's dark card background.
    @MainActor
    private func textHeight(_ element: XCUIElement) throws -> CGFloat {
        XCTAssertTrue(element.isHittable)
        let image = element.screenshot().image
        let cg = try XCTUnwrap(image.cgImage)
        let stride = cg.width * 4
        let bitmap = try XCTUnwrap(CGContext(data: nil, width: cg.width, height: cg.height,
            bitsPerComponent: 8, bytesPerRow: stride, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        bitmap.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        let pixels = try XCTUnwrap(bitmap.data).assumingMemoryBound(to: UInt8.self)
        let visible = (0..<cg.height).filter { row in
            (0..<cg.width).contains { column in
                let i = row * stride + column * 4
                return max(pixels[i], pixels[i + 1], pixels[i + 2]) > 120
            }
        }
        return CGFloat(visible.count) / image.scale
    }

    @MainActor
    func testStandardAndAccessibleMetrics() throws {
        let sizes = ["large", "xxxLarge", "accessibility1", "accessibility3", "accessibility5"]
        try checkScenarios([320, 375, 390].flatMap { width in sizes.map { (width, $0, false) } })
        let remainingSizes = ["xSmall", "small", "medium", "xLarge", "xxLarge", "accessibility2", "accessibility4"]
        try checkScenarios(remainingSizes.map { (375, $0, false) })
    }

    @MainActor
    func testLargeRecordMetrics() throws {
        try checkScenarios([320, 375, 390].map { ($0, "large", true) })
    }

    @MainActor
    private func checkScenarios(_ scenarios: [(Int, String, Bool)]) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        for (width, size, largeRecords) in scenarios {
                app.launchEnvironment = ["QA_WIDTH": "\(width)", "QA_TEXT_SIZE": size, "QA_RECORDS": largeRecords ? "large" : "daily"]
                app.launch()
                let viewport = app.scrollViews["ranking-viewport"]
                XCTAssertTrue(viewport.waitForExistence(timeout: 15))
                let viewportFrame = viewport.frame
                let usesTable = !size.hasPrefix("accessibility")
                let table = app.scrollViews["ranking-table-scroll"]
                XCTAssertEqual(table.exists, usesTable, "Unexpected standings layout at \(width)/\(size)")
                let initial = XCTAttachment(screenshot: app.screenshot())
                initial.name = "\(width)-\(size)-\(largeRecords ? "large-records" : "daily")-top"
                initial.lifetime = .keepAlways
                add(initial)
                for (name, values) in [
                    ("Alexandra Montgomery", ["81.35", "12", "3", "+137", "80%", "15"]),
                    ("Christopher Longlastname", largeRecords ? ["100.00", "1234", "1000", "-1234", "100%", "2234"] : ["100.00", "4", "7", "-13", "100%", "11"])
                ] {
                    if usesTable {
                        for _ in 0..<3 { table.swipeRight() }
                        // Essential daily stats must be visible before any horizontal scroll.
                        for metric in ["rating", "wins", "losses", "plusminus"] {
                            let element = app.staticTexts.matching(identifier: "ranking-\(name)-\(metric)").firstMatch
                            XCTAssertTrue(element.isHittable, "\(metric) must be visible without scrolling")
                            XCTAssertGreaterThanOrEqual(element.frame.minX, table.frame.minX - 1)
                            XCTAssertLessThanOrEqual(element.frame.maxX, table.frame.maxX + 1, "\(metric) requires scrolling at \(width) points")
                        }
                    }
                    let nameY: CGFloat? = usesTable ? app.staticTexts.matching(identifier: "ranking-\(name)-name").firstMatch.frame.midY : nil
                    var rowY: CGFloat?
                    for (metric, value) in zip(["rating", "wins", "losses", "plusminus", "winpct", "games"], values) {
                        let element = app.descendants(matching: .any).matching(identifier: "ranking-\(name)-\(metric)").firstMatch
                        var attempts = 0
                        while (!element.isHittable || element.frame.maxX > viewportFrame.maxX + 1) && attempts < 12 {
                            if usesTable {
                                table.swipeLeft(velocity: .slow)
                            } else {
                                viewport.swipeUp(velocity: .slow)
                            }
                            attempts += 1
                        }
                        if !element.exists { print(app.debugDescription) }
                        XCTAssertTrue(element.exists, "Missing \(name) \(metric), \(width)/\(size)")
                        XCTAssertTrue(element.isHittable, "Cannot reach \(metric) by scrolling, \(width)/\(size)")
                        let frame = element.frame
                        XCTAssertGreaterThanOrEqual(frame.minX, viewportFrame.minX - 1, "Left clipping \(metric)")
                        XCTAssertLessThanOrEqual(frame.maxX, viewportFrame.maxX + 1, "Right clipping \(metric)")
                        let spokenValue = element.label.replacingOccurrences(of: ",", with: "")
                        XCTAssertTrue(spokenValue.contains(value), "Incomplete value: \(element.label), expected \(value)")
                        if usesTable {
                            if let y = rowY { XCTAssertEqual(frame.midY, y, accuracy: 1, "Standard-size metrics must share one row") }
                            rowY = frame.midY
                            let heightLimit: CGFloat = ["xLarge", "xxLarge", "xxxLarge"].contains(size) ? 30 : 24
                            XCTAssertLessThan(frame.height, heightLimit, "Value wrapped onto multiple lines at \(size)")
                            XCTAssertEqual(try XCTUnwrap(nameY), frame.midY, accuracy: 1, "Player and stats must share a table row")
                        }
                        if metric == "plusminus" {
                        let attachment = XCTAttachment(screenshot: app.screenshot())
                        attachment.name = "\(width)-\(size)-\(name)-\(metric)"
                        attachment.lifetime = .keepAlways
                        add(attachment)
                        }
                    }
                }
                app.terminate()
        }
    }
}
