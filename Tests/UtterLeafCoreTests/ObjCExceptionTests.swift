import XCTest
import Foundation
import UtterLeafObjC

final class ObjCExceptionTests: XCTestCase {
    func testObjectiveCExceptionBecomesSwiftError() {
        XCTAssertThrowsError(try ULObjC.catching {
            NSException(name: .invalidArgumentException, reason: "Input HW format is invalid", userInfo: nil).raise()
        }) { error in
            XCTAssertEqual((error as NSError).localizedDescription, "Input HW format is invalid")
        }
        XCTAssertNoThrow(try ULObjC.catching {})
    }

    /// The 2026-11-27 crash: an exception escaping a main-actor task left the executor state corrupt and
    /// the next button action crashed in MainActor.assumeIsolated. Caught exceptions must leave it intact.
    @MainActor func testMainActorStaysUsableAfterCaughtExceptionInTask() async {
        let task = Task { @MainActor in
            (try? ULObjC.catching { NSException(name: .genericException, reason: "synthetic", userInfo: nil).raise() }) == nil
        }
        let caught = await task.value
        XCTAssertTrue(caught)
        let value = MainActor.assumeIsolated { 42 }
        XCTAssertEqual(value, 42)
    }
}
