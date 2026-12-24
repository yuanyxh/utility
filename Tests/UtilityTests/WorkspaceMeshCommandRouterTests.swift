import XCTest

@testable import utility

@MainActor
final class WorkspaceMeshCommandRouterTests: XCTestCase {
    private let controlStart = #"{"kind":"control","payload":{"action":"start"}}"#

    private func makeWorkspace(mainSessionID: String? = "m1") -> Workspace {
        Workspace(
            id: "ws-1", name: "proj", path: "/tmp/proj", mainSessionID: mainSessionID,
        )
    }

    private func makeRuntime(
        mainSessionID: String? = "m1",
        foreground: String = "zsh",
    ) -> FakeWorkspaceMeshRuntime {
        let runtime = FakeWorkspaceMeshRuntime()
        runtime.workspaces = [makeWorkspace(mainSessionID: mainSessionID)]
        runtime.effectiveCommand = "claude --continue"
        runtime.environmentValue = ["MESH_SERVICE_ID": "ws-1"]
        if let mainSessionID {
            runtime.snapshot = WorkspaceMeshSessionSnapshot(
                live: [mainSessionID], foreground: [mainSessionID: foreground],
            )
        }
        return runtime
    }

    private func taskMessage(id: String, sender: String, kind: String, text: String) -> String {
        """
        {"id":"\(id)","sender":"\(sender)","kind":"\(kind)","payload":{"text":"\(text)"}}
        """
    }

    func testControlStartSendsAgentLaunchCommandOnce() {
        let runtime = makeRuntime()
        let router = WorkspaceMeshCommandRouter(
            runtime: runtime, agentCheckIntervalNanoseconds: 60_000_000_000,
        )

        router.handleMeshMessage(serviceID: "ws-1", text: controlStart)
        router.handleMeshMessage(serviceID: "ws-1", text: controlStart)

        XCTAssertEqual(runtime.sendCalls.count, 1)
        XCTAssertEqual(runtime.sendCalls.first?.sessionID, "m1")
        XCTAssertEqual(
            runtime.sendCalls.first?.command,
            "(cd '/tmp/proj' && MESH_SERVICE_ID='ws-1' claude --continue)",
        )
        XCTAssertTrue(runtime.startCalls.isEmpty)
        XCTAssertEqual(runtime.protocolChangedCount, 1)
        XCTAssertEqual(runtime.stateChangedCount, 0)
    }

    func testControlStartStartsMainSessionOnceWhenNoLiveSession() {
        let runtime = makeRuntime(mainSessionID: nil)
        let router = WorkspaceMeshCommandRouter(
            runtime: runtime, agentCheckIntervalNanoseconds: 60_000_000_000,
        )

        router.handleMeshMessage(serviceID: "ws-1", text: controlStart)
        router.handleMeshMessage(serviceID: "ws-1", text: controlStart)

        XCTAssertEqual(runtime.startCalls.count, 1)
        XCTAssertEqual(runtime.startCalls.first?.serviceID, "ws-1")
        XCTAssertEqual(runtime.startCalls.first?.initialCommand, "claude --continue")
        XCTAssertTrue(runtime.sendCalls.isEmpty)
        XCTAssertEqual(runtime.stateChangedCount, 1)
        XCTAssertEqual(runtime.protocolChangedCount, 1)
    }

    func testControlStartBlockedWhenPaneIsBusy() {
        let runtime = makeRuntime(foreground: "claude")
        runtime.effectiveCommand = "codex"
        let router = WorkspaceMeshCommandRouter(
            runtime: runtime, agentCheckIntervalNanoseconds: 60_000_000_000,
        )

        router.handleMeshMessage(serviceID: "ws-1", text: controlStart)

        XCTAssertTrue(runtime.sendCalls.isEmpty)
        XCTAssertTrue(runtime.startCalls.isEmpty)
        XCTAssertEqual(runtime.protocolChangedCount, 1)
    }

    func testTaskIsSentDirectlyWhenAgentIsReady() {
        let runtime = makeRuntime(foreground: "claude")
        runtime.effectiveCommand = "claude"
        let router = WorkspaceMeshCommandRouter(runtime: runtime)

        router.handleMeshMessage(
            serviceID: "ws-1", text: taskMessage(id: "t1", sender: "ws-a", kind: "task", text: "hello"),
        )

        XCTAssertEqual(runtime.sendCalls.count, 1)
        XCTAssertEqual(runtime.sendCalls.first?.sessionID, "m1")
        XCTAssertTrue(runtime.sendCalls.first?.command.contains("MESH TASK t1 from ws-a") == true)
        XCTAssertTrue(runtime.sendCalls.first?.command.contains("hello") == true)
        XCTAssertTrue(runtime.sendCalls.first?.command.contains("reply_to=\"t1\"") == true)
        XCTAssertTrue(runtime.startCalls.isEmpty)
        XCTAssertEqual(runtime.protocolChangedCount, 0)
    }

    func testReplyOmitsReplyInstructions() {
        let runtime = makeRuntime(foreground: "claude")
        runtime.effectiveCommand = "claude"
        let router = WorkspaceMeshCommandRouter(runtime: runtime)

        router.handleMeshMessage(
            serviceID: "ws-1",
            text: taskMessage(id: "r1", sender: "ws-a", kind: "reply", text: "done"),
        )

        XCTAssertEqual(runtime.sendCalls.count, 1)
        let command = runtime.sendCalls.first?.command ?? ""
        XCTAssertTrue(command.contains("MESH REPLY r1 from ws-a: done"))
        XCTAssertFalse(command.contains("When done"))
    }

    func testTaskQueuesUntilAgentBecomesReady() async {
        let runtime = makeRuntime(foreground: "zsh")
        runtime.effectiveCommand = "claude"
        let router = WorkspaceMeshCommandRouter(
            runtime: runtime,
            agentCheckIntervalNanoseconds: 10_000_000,
            taskSendGapNanoseconds: 1_000_000,
        )

        router.handleMeshMessage(
            serviceID: "ws-1", text: taskMessage(id: "t1", sender: "ws-a", kind: "task", text: "hello"),
        )
        XCTAssertEqual(runtime.sendCalls.count, 1)
        XCTAssertTrue(
            runtime.sendCalls.first?.command.contains("claude") == true,
        )

        runtime.snapshot = WorkspaceMeshSessionSnapshot(
            live: ["m1"], foreground: ["m1": "claude"],
        )
        try? await Task.sleep(nanoseconds: 100_000_000)

        XCTAssertEqual(runtime.sendCalls.count, 2)
        let prompt = runtime.sendCalls.last?.command ?? ""
        XCTAssertTrue(prompt.contains("MESH TASK t1 from ws-a: hello"))
        XCTAssertEqual(
            prompt,
            "MESH TASK t1 from ws-a: hello - When done, reply with service_send(sender=\"ws-1\", recipient=\"ws-a\", kind=\"reply\", reply_to=\"t1\", payload=\"<summary>\")."
        )
        XCTAssertTrue(runtime.startCalls.isEmpty)
    }

    func testNotifyMessagePublishesNotification() {
        let runtime = makeRuntime()
        let router = WorkspaceMeshCommandRouter(runtime: runtime)

        router.handleMeshMessage(
            serviceID: "ws-1",
            text: #"{"id":"n1","sender":"ws-a","kind":"notify","payload":{"text":"ping"}}"#,
        )

        XCTAssertEqual(runtime.notifications.count, 1)
        XCTAssertEqual(runtime.notifications.first?.title, "ws-a")
        XCTAssertEqual(runtime.notifications.first?.body, "ping")
        XCTAssertTrue(runtime.sendCalls.isEmpty)
        XCTAssertTrue(runtime.startCalls.isEmpty)
    }
}
