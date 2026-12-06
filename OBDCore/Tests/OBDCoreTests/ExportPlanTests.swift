import XCTest
@testable import OBDCore

final class ExportPlanTests: XCTestCase {

    private let day = "2026-11-02"
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func file(_ name: String, bytes: Int? = 1000, at seconds: TimeInterval = 0, day: String? = nil) -> ExportPlanFile {
        ExportPlanFile(
            path: ExportPlan.relativePath(day: day ?? self.day, fileName: name),
            bytes: bytes,
            modified: bytes == nil ? nil : start.addingTimeInterval(seconds)
        )
    }

    /// A finished recording's files as the app lists them, the CSV first.
    private func recording(_ name: String, day: String? = nil) -> [ExportPlanFile] {
        [
            file(name + ".csv", bytes: 50_000, day: day),
            file(name + ".csv.meta.json", bytes: 900, day: day),
            file(name + ".gps.csv", bytes: 8000, day: day),
            file(name + ".marks.csv", bytes: 120, day: day),
        ]
    }

    func testANewRecordingIsCopiedWholeWithItsCSVLast() {
        let source = recording("drive-0900")
        let plan = ExportPlan.make(source: source, folder: [], inProgress: nil)
        XCTAssertEqual(Set(plan.copies.map(\.path)), Set(source.map(\.path)))
        XCTAssertEqual(plan.copies.last?.path, day + "/drive-0900.csv")
        XCTAssertEqual(plan.recordings, 1)
        XCTAssertEqual(plan.recordingsLeft, 1)
    }

    func testAnUnchangedRecordingIsSkipped() {
        let source = recording("drive-0900")
        let plan = ExportPlan.make(source: source, folder: source, inProgress: nil)
        XCTAssertTrue(plan.copies.isEmpty)
        XCTAssertEqual(plan.recordings, 1)
        XCTAssertEqual(plan.recordingsLeft, 0)
    }

    func testACopyWrittenAfterTheOriginalCountsAsCurrent() {
        let source = recording("drive-0900")
        let copies = source.map { ExportPlanFile(path: $0.path, bytes: $0.bytes, modified: $0.modified?.addingTimeInterval(60)) }
        XCTAssertTrue(ExportPlan.make(source: source, folder: copies, inProgress: nil).copies.isEmpty)
    }

    func testASideFileAddedLaterIsCopiedAlone() {
        let copied = recording("drive-0900")
        let summary = file("drive-0900.summary.json", bytes: 700, at: 30)
        let plan = ExportPlan.make(source: copied + [summary], folder: copied, inProgress: nil)
        XCTAssertEqual(plan.copies, [summary])
        XCTAssertEqual(plan.recordingsLeft, 1)
    }

    func testAGrownFileIsCopiedAgain() {
        let copied = recording("drive-0900")
        var source = copied
        source[3] = file("drive-0900.marks.csv", bytes: 180, at: 20)
        let plan = ExportPlan.make(source: source, folder: copied, inProgress: nil)
        XCTAssertEqual(plan.copies, [source[3]])
    }

    func testANewerFileInTheFolderIsSomeoneElsesAndIsLeftAlone() {
        // The report tool can save a summary into the folder. It is a different size
        // from the app's, and newer: the app must not put its own over it.
        let copied = recording("drive-0900")
        let own = file("drive-0900.summary.json", bytes: 700, at: 30)
        let theirs = file("drive-0900.summary.json", bytes: 815, at: 3600)
        let plan = ExportPlan.make(source: copied + [own], folder: copied + [theirs], inProgress: nil)
        XCTAssertTrue(plan.copies.isEmpty)
        // Once the app's own is made again after it, the app's is the newer and goes over.
        let later = file("drive-0900.summary.json", bytes: 702, at: 7200)
        XCTAssertEqual(ExportPlan.make(source: copied + [later], folder: copied + [theirs], inProgress: nil).copies, [later])
    }

    func testAFileChangedAtTheSameSizeIsCopiedAgain() {
        let copied = recording("drive-0900")
        var source = copied
        source[1] = file("drive-0900.csv.meta.json", bytes: 900, at: 45)
        XCTAssertEqual(ExportPlan.make(source: source, folder: copied, inProgress: nil).copies, [source[1]])
        // Within the tolerance a file system's rounding allows, it is the same file.
        source[1] = file("drive-0900.csv.meta.json", bytes: 900, at: 1)
        XCTAssertTrue(ExportPlan.make(source: source, folder: copied, inProgress: nil).copies.isEmpty)
    }

    func testTheRecordingInProgressIsSkippedWithItsSideFiles() {
        let finished = recording("drive-0900")
        let underWay = recording("drive-1000")
        let plan = ExportPlan.make(source: underWay + finished, folder: [], inProgress: day + "/drive-1000.csv")
        XCTAssertEqual(Set(plan.copies.map(\.path)), Set(finished.map(\.path)))
        XCTAssertEqual(plan.recordings, 1)
        XCTAssertEqual(plan.recordingsLeft, 1)
    }

    func testOnlyTheDayOfTheRecordingInProgressIsSkipped() {
        // The same name on another day is another recording.
        let other = recording("drive-1000", day: "2026-11-01")
        let plan = ExportPlan.make(source: other, folder: [], inProgress: day + "/drive-1000.csv")
        XCTAssertEqual(plan.copies.count, other.count)
    }

    func testAnICloudPlaceholderCountsAsPresent() {
        let source = recording("drive-0900")
        let placeholders = source.map { (copy: ExportPlanFile) -> ExportPlanFile in
            let name = copy.path.split(separator: "/").last.map(String.init) ?? ""
            return ExportPlanFile(path: day + "/." + name + ".icloud", bytes: nil, modified: nil)
        }
        let plan = ExportPlan.make(source: source, folder: placeholders, inProgress: nil)
        XCTAssertTrue(plan.copies.isEmpty)
        XCTAssertEqual(plan.recordingsLeft, 0)
    }

    func testAPlaceholderThatKnowsTheSizeStillCatchesAGrownFile() {
        let source = [file("drive-0900.marks.csv", bytes: 180, at: 20)]
        let placeholder = ExportPlanFile(path: day + "/.drive-0900.marks.csv.icloud", bytes: 120, modified: nil)
        XCTAssertEqual(ExportPlan.make(source: source, folder: [placeholder], inProgress: nil).copies, source)
    }

    func testTheFileItselfBeatsItsPlaceholder() {
        let source = [file("drive-0900.marks.csv", bytes: 180)]
        let placeholder = ExportPlanFile(path: day + "/.drive-0900.marks.csv.icloud", bytes: nil, modified: nil)
        let stale = file("drive-0900.marks.csv", bytes: 120)
        XCTAssertEqual(ExportPlan.make(source: source, folder: [placeholder, stale], inProgress: nil).copies, source)
        XCTAssertEqual(ExportPlan.make(source: source, folder: [stale, placeholder], inProgress: nil).copies, source)
    }

    func testFilesTheAppDidNotPutThereAreNeverInThePlan() {
        let theirs = [
            file("drive-0900.report.html", bytes: 30_000),
            ExportPlanFile(path: "_notes/drive-0900.csv", bytes: 10, modified: start),
            ExportPlanFile(path: "_notes/2026-11-02/drive-0900.csv", bytes: 10, modified: start),
            ExportPlanFile(path: day + "/_index.csv", bytes: 10, modified: start),
            ExportPlanFile(path: day + "/.DS_Store", bytes: 10, modified: start),
            ExportPlanFile(path: "readme.txt", bytes: 10, modified: start),
        ]
        let source = recording("drive-0900")

        // As what the folder holds, they neither stand for a recording's file nor make
        // anything count as copied.
        let plan = ExportPlan.make(source: source, folder: theirs, inProgress: nil)
        XCTAssertEqual(Set(plan.copies.map(\.path)), Set(source.map(\.path)))
        for path in theirs.map(\.path) {
            XCTAssertNil(ExportPlan.presentPath(forListed: path), path)
        }

        // Even listed as the app's own, they are never copied over the Mac side's files.
        let mixed = ExportPlan.make(source: theirs + source, folder: source, inProgress: nil)
        XCTAssertTrue(mixed.copies.isEmpty)
        XCTAssertEqual(mixed.recordings, 1)
        let all = ExportPlan.make(source: theirs, folder: [], inProgress: nil)
        XCTAssertTrue(all.copies.isEmpty)
        XCTAssertEqual(all.recordings, 0)
    }

    func testRecordingsLeftAreCountedOnceEach() {
        let source = recording("drive-0800") + recording("drive-0900") + recording("drive-0700", day: "2026-11-01")
        let folder = recording("drive-0700", day: "2026-11-01")
        let plan = ExportPlan.make(source: source, folder: folder, inProgress: nil)
        XCTAssertEqual(plan.recordings, 3)
        XCTAssertEqual(plan.recordingsLeft, 2)
        XCTAssertEqual(plan.copies.count, 8)
        // A recording at a time.
        XCTAssertEqual(plan.copies.prefix(4).map { ExportPlan.recordingID(of: $0.path) }, Array(repeating: day + "/drive-0800", count: 4))
    }

    func testPaths() {
        XCTAssertEqual(ExportPlan.relativePath(day: "2026-11-14", fileName: "drive-0815.gps.csv"), "2026-11-14/drive-0815.gps.csv")
        XCTAssertEqual(ExportPlan.recordingID(of: "2026-11-14/drive-0815.csv.meta.json"), "2026-11-14/drive-0815")
        XCTAssertNil(ExportPlan.recordingID(of: "drive-0815.csv"))
        XCTAssertEqual(ExportPlan.presentPath(forListed: "2026-11-14/.drive-0815.csv.icloud"), "2026-11-14/drive-0815.csv")
        XCTAssertEqual(ExportPlan.presentPath(forListed: "2026-11-14/drive-0815.csv"), "2026-11-14/drive-0815.csv")
        let temporary = ExportPlan.temporaryName(for: "drive-0815.csv")
        XCTAssertTrue(temporary.hasPrefix("."))
        XCTAssertNil(ExportPlan.presentPath(forListed: "2026-11-14/" + temporary), "a half-written copy is not a copy")
    }

    // MARK: The status line

    func testStatusWithNoFolder() {
        let line = ExportPlanStatus.line(folderChosen: false, recordings: 14, recordingsLeft: 3, copying: false, problem: "x")
        XCTAssertEqual(line, ExportPlanStatus(text: "No folder chosen", isProblem: false))
    }

    func testStatusWhenEverythingIsCopied() {
        XCTAssertEqual(
            ExportPlanStatus.line(folderChosen: true, recordings: 14, recordingsLeft: 0, copying: false, problem: nil),
            ExportPlanStatus(text: "All 14 recordings copied", isProblem: false)
        )
        XCTAssertEqual(
            ExportPlanStatus.line(folderChosen: true, recordings: 1, recordingsLeft: 0, copying: false, problem: nil).text,
            "The one recording is copied"
        )
        XCTAssertEqual(
            ExportPlanStatus.line(folderChosen: true, recordings: 0, recordingsLeft: 0, copying: false, problem: nil).text,
            "No recordings to copy yet"
        )
    }

    func testStatusWhileCopying() {
        XCTAssertEqual(
            ExportPlanStatus.line(folderChosen: true, recordings: 14, recordingsLeft: 2, copying: true, problem: ExportPlanStatus.unreachable),
            ExportPlanStatus(text: "Copying, 2 left", isProblem: false)
        )
    }

    func testStatusWithAProblem() {
        XCTAssertEqual(
            ExportPlanStatus.line(folderChosen: true, recordings: 14, recordingsLeft: 2, copying: false, problem: ExportPlanStatus.unreachable),
            ExportPlanStatus(text: "The folder can't be reached. Choose it again.", isProblem: true)
        )
        XCTAssertEqual(
            ExportPlanStatus.fileProblem(fileName: "drive-0900.gps.csv", reason: "No space left."),
            "drive-0900.gps.csv could not be copied: No space left."
        )
    }

    func testStatusBeforeTheFolderHasBeenLookedAt() {
        XCTAssertEqual(
            ExportPlanStatus.line(folderChosen: true, recordings: nil, recordingsLeft: 0, copying: true, problem: nil),
            ExportPlanStatus(text: "Looking at the folder", isProblem: false)
        )
    }

    func testStatusWithRecordingsWaiting() {
        XCTAssertEqual(
            ExportPlanStatus.line(folderChosen: true, recordings: 14, recordingsLeft: 1, copying: false, problem: nil).text,
            "1 recording still to copy"
        )
        XCTAssertEqual(
            ExportPlanStatus.line(folderChosen: true, recordings: 14, recordingsLeft: 3, copying: false, problem: nil).text,
            "3 recordings still to copy"
        )
    }
}
