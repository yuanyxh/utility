import XCTest

@testable import utility

final class InternalTasksTests: XCTestCase {
    func testSummaryTaskUsesGatewayModuleAndCronHour() {
        let task = InternalTasks.summaryTask(hour: 9, serverURL: "http://127.0.0.1:9001")
        XCTAssertEqual(task.name, InternalTasks.summaryName)
        XCTAssertEqual(task.trigger, "0 9 * * *")
        XCTAssertEqual(task.mode, .cron)
        guard case .sh(let command) = task.exec else {
            return XCTFail("summary task must use shell exec")
        }
        XCTAssertTrue(command.contains(GatewayEntry.summarize))
        XCTAssertTrue(command.contains("MEMORY_SERVER_URL"))
    }

    func testTaskProcessEnvironmentStripsTenantTable() {
        let env = TaskExecConfig.sanitizedEnvironment(from: [
            "GATEWAY_TENANTS": "[]",
            "GATEWAY_TENANT_ID": "local",
            "PATH": "/usr/bin",
        ])
        XCTAssertNil(env["GATEWAY_TENANTS"])
        XCTAssertEqual(env["GATEWAY_TENANT_ID"], "local")
        XCTAssertEqual(env["PATH"], "/usr/bin")
        let process = TaskExecConfig.sh("echo ok").toProcess().task
        XCTAssertNil(process.environment?["GATEWAY_TENANTS"])
    }

    func testRSSDailyTaskModeFollowsCronPresence() {
        let scheduled = InternalTasks.rssDailyTask(executable: "/tmp/utility", cron: " 5 8 * * * ")
        XCTAssertEqual(scheduled.name, InternalTasks.rssDailyName)
        XCTAssertEqual(scheduled.trigger, "5 8 * * *")
        XCTAssertEqual(scheduled.mode, .cron)
        let manual = InternalTasks.rssDailyTask(executable: "/tmp/utility", cron: "  ")
        XCTAssertEqual(manual.mode, .manual)
        guard case .sh(let command) = manual.exec else {
            return XCTFail("rss task must use shell exec")
        }
        XCTAssertTrue(command.contains("rss --digest --fetch"))
    }
}
