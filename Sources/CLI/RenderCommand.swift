import AppKit
import ArgumentParser
import Foundation

/// Render a JavaScript-heavy page through an offscreen WKWebView.
struct RenderCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "render",
        abstract: L10n.CLI.renderAbstract,
    )

    @Option(name: .long, help: ArgumentHelp(L10n.CLI.renderURLHelp))
    var url: String

    @Option(name: .long, help: ArgumentHelp(L10n.CLI.renderTimeoutHelp))
    var timeout = 20.0

    @Option(name: .customLong("max-chars"), help: ArgumentHelp(L10n.CLI.renderMaxCharsHelp))
    var maxChars = 2_000_000

    mutating func run() throws {
        guard
            let target = URL(string: url),
            let scheme = target.scheme?.lowercased(),
            ["http", "https"].contains(scheme),
            target.host != nil
        else {
            let page = RenderedPage(
                ok: false,
                status: "invalid_url",
                requestedURL: url,
                finalURL: "",
                html: "",
                truncated: false,
                textChars: 0,
                elapsedMS: 0,
                error: "only absolute http/https URLs are supported",
            )
            print(page.json)
            Darwin.exit(1)
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let renderer = OffscreenPageRenderer(
            url: target,
            timeout: timeout,
            maxChars: maxChars,
        ) { page in
            print(page.json)
            Darwin.exit(page.ok ? 0 : 1)
        }
        renderer.start()
        app.run()
    }
}
