// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DocStudy",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(
            name: "DocStudy",
            path: "Sources/DocStudy"
        ),
        // MCP server for Claude Desktop; forwards tool calls to the running app.
        .executableTarget(
            name: "docstudy-mcp",
            path: "Sources/DocStudyMCP"
        ),
    ],
    swiftLanguageModes: [.v5]
)
