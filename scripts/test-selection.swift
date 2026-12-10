// Native UI smoke test on a disposable GitHub runner. Drive the shipped app
// through the window server and verify the actual pasteboard, including ranges.
import AppKit
import ApplicationServices

struct Failure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

func waitFor<T>(_ name: String, _ read: () -> T?) throws -> T {
    let deadline = Date().addingTimeInterval(10)
    repeat {
        if let result = read() { return result }
        Thread.sleep(forTimeInterval: 0.1)
    } while Date() < deadline
    throw Failure("Timed out waiting for \(name)")
}

func key(_ code: CGKeyCode, command: Bool = false) {
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
        event.flags = command ? .maskCommand : []
        event.post(tap: .cghidEventTap)
    }
    Thread.sleep(forTimeInterval: 0.15)
}

func mouse(_ type: CGEventType, _ at: CGPoint, clicks: Int64 = 1) {
    let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: at, mouseButton: .left)!
    event.setIntegerValueField(.mouseEventClickState, value: clicks)
    event.post(tap: .cghidEventTap)
    Thread.sleep(forTimeInterval: 0.08)
}

func attr(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, key as CFString, &value)
    return value
}

func find(_ element: AXUIElement, matching: (AXUIElement) -> Bool) -> AXUIElement? {
    if matching(element) { return element }
    for child in attr(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
        if let result = find(child, matching: matching) { return result }
    }
    return nil
}

func frame(_ element: AXUIElement) -> CGRect? {
    guard let p = attr(element, kAXPositionAttribute), let s = attr(element, kAXSizeAttribute) else { return nil }
    var origin = CGPoint.zero
    var size = CGSize.zero
    guard AXValueGetValue(p as! AXValue, .cgPoint, &origin),
          AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
    return CGRect(origin: origin, size: size)
}

func labels(_ element: AXUIElement) -> [String] {
    [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute].compactMap { attr(element, $0) as? String }
}

func dumpTree(_ element: AXUIElement, depth: Int = 0) {
    guard depth < 10 else { return }
    print(String(repeating: " ", count: depth), attr(element, kAXRoleAttribute) ?? "?" as CFString,
          labels(element), frame(element) ?? .zero)
    for child in attr(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] { dumpTree(child, depth: depth + 1) }
}

func seedTasks() throws {
    let store = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                            appropriateFor: nil, create: true).appendingPathComponent("BCTask")
    try FileManager.default.createDirectory(at: store, withIntermediateDirectories: true)
    let now = Date().timeIntervalSince1970
    var tasks: [[String: Any]] = []
    for (index, item) in [
        ("Review onboarding copy", "Confirm the empty state with Ana.", "todo"),
        ("Polish the menu bar", "Check keyboard navigation and contrast.", "doing"),
        ("Share the release notes", "The draft is ready for review.", "done"),
        ("Archive project notes", "Keep the handover for reference.", "done")
    ].enumerated() {
        var task: [String: Any] = ["id": UUID().uuidString, "title": item.0, "notes": item.1,
                                  "status": item.2, "createdAt": now - 9000, "updatedAt": now - Double(index),
                                  "isPinned": item.2 == "doing"]
        if item.2 == "done" { task["completedAt"] = index == 3 ? now - 7200 : now - 60 }
        if index == 3 { task["archivedAt"] = now - 3600 }
        tasks.append(task)
    }
    let data = try JSONSerialization.data(withJSONObject: ["schemaVersion": 2, "tasks": tasks])
    try data.write(to: store.appendingPathComponent("tasks.json"), options: .withoutOverwriting)
}

func run() throws {
    guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true", CommandLine.arguments.count == 3 else {
        throw Failure("This test uses the clipboard and mouse of a disposable GitHub runner.")
    }
    let app = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
    let images = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
    try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
    try seedTasks()
    let proc = Process()
    proc.executableURL = app.appendingPathComponent("Contents/MacOS/BCTask")
    try proc.run()
    defer { if proc.isRunning { proc.terminate() } }
    let pid = proc.processIdentifier
    let ax = AXUIElementCreateApplication(pid)
    print("AX trusted: \(AXIsProcessTrusted()); posting events: \(CGPreflightPostEventAccess())")
    let window = try waitFor("main window") { (attr(ax, kAXWindowsAttribute) as? [AXUIElement])?.first }
    let title = "Review onboarding copy"
    let pasteboard = NSPasteboard.general
    Thread.sleep(forTimeInterval: 0.6)
    dumpTree(window)
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    if let id = windows?.first(where: {
        ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == 0
    })?[kCGWindowNumber as String] as? UInt32 {
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        capture.arguments = ["-x", "-o", "-l", String(id), images.appendingPathComponent("list.png").path]
        try capture.run()
        capture.waitUntilExit()
    }
    let titleFrame = try waitFor("fixture title") {
        find(window) { element in
            let role = attr(element, kAXRoleAttribute) as? String
            return ["AXStaticText", "AXTextField", "AXTextArea"].contains(role ?? "")
                && labels(element).contains(title)
        }.flatMap(frame)
    }
    // Double-click the first word of the title. A full-title copy also fails.
    let point = CGPoint(x: titleFrame.minX + 12, y: titleFrame.midY)
    pasteboard.clearContents()
    mouse(.leftMouseDown, point)
    mouse(.leftMouseUp, point)
    mouse(.leftMouseDown, point, clicks: 2)
    mouse(.leftMouseUp, point, clicks: 2)
    key(8, command: true)
    let copied = pasteboard.string(forType: .string)
    guard copied == "Review" else { throw Failure("Expected selected word 'Review', copied \(String(describing: copied))") }
    print("List title: copied the selected word through Command-C")
}

do { try run() } catch {
    FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
    exit(1)
}
