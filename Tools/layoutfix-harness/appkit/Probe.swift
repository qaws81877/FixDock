// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import AppKit
import Foundation
import Network

func argument(_ name: String) -> String? {
    let args = CommandLine.arguments
    for index in args.indices {
        if args[index] == name, index + 1 < args.count { return args[index + 1] }
        if args[index].hasPrefix(name + "=") { return String(args[index].dropFirst(name.count + 1)) }
    }
    return nil
}

let netQueue = DispatchQueue(label: "layoutfix.probe.http")

func splitTarget(_ target: String) -> (path: String, query: [String: String]) {
    let pieces = target.split(separator: "?", maxSplits: 1).map(String.init)
    var query: [String: String] = [:]
    if pieces.count == 2 {
        for pair in pieces[1].split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count == 2 { query[kv[0]] = kv[1].removingPercentEncoding ?? kv[1] }
        }
    }
    return (pieces.first ?? "/", query)
}

func httpJSON(_ status: Int, _ object: [String: Any]) -> Data {
    let body = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
    let reason: String
    switch status {
    case 200: reason = "OK"
    case 400: reason = "Bad Request"
    case 404: reason = "Not Found"
    default: reason = "Error"
    }
    let head = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
    var data = Data(head.utf8)
    data.append(body)
    return data
}

func readRequest(_ connection: NWConnection, _ buffer: Data) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, isComplete, error in
        var next = buffer
        if let data { next.append(data) }
        if let marker = next.range(of: Data([13, 10, 13, 10])) {
            let head = next.subdata(in: 0..<marker.lowerBound)
            let response = DispatchQueue.main.sync { ProbeModel.shared.respond(to: head) }
            connection.send(content: response, completion: .contentProcessed { _ in
                connection.cancel()
            })
            return
        }
        if isComplete || error != nil || next.count > 8192 {
            connection.cancel()
            return
        }
        readRequest(connection, next)
    }
}

func accept(_ connection: NWConnection) {
    connection.start(queue: netQueue)
    readRequest(connection, Data())
}

func quiet(_ view: NSTextView) {
    view.isAutomaticQuoteSubstitutionEnabled = false
    view.isAutomaticDashSubstitutionEnabled = false
    view.isAutomaticDataDetectionEnabled = false
    view.isAutomaticLinkDetectionEnabled = false
    view.isAutomaticTextReplacementEnabled = false
    view.isAutomaticSpellingCorrectionEnabled = false
    view.isContinuousSpellCheckingEnabled = false
    view.enabledTextCheckingTypes = 0
}

final class ProbeModel: @unchecked Sendable {
    static let shared = ProbeModel()
    var window: NSWindow!
    var textView: NSTextView!
    var textField: NSTextField!
    var logs: [String: [[String: Any]]] = ["textview": [], "textfield": []]
    var suppress = false

    func nowMs() -> Double { ProcessInfo.processInfo.systemUptime * 1000 }

    func text(of id: String) -> String {
        id == "textfield" ? textField.stringValue : textView.string
    }

    func marked(of id: String) -> String? {
        let view: NSTextView?
        if id == "textview" {
            view = textView
        } else {
            view = window.fieldEditor(false, for: textField) as? NSTextView
        }
        guard let view, view.hasMarkedText() else { return nil }
        let range = view.markedRange()
        guard range.location != NSNotFound else { return nil }
        let ns = view.string as NSString
        guard NSMaxRange(range) <= ns.length else { return nil }
        let marked = ns.substring(with: range)
        return marked.isEmpty ? nil : marked
    }

    func focusedID() -> String {
        if window.firstResponder === textView { return "textview" }
        if window.firstResponder === textField { return "textfield" }
        if let editor = window.fieldEditor(false, for: textField), window.firstResponder === editor {
            return "textfield"
        }
        return "textview"
    }

    func append(_ id: String, _ event: [String: Any]) {
        if suppress || logs[id] == nil { return }
        logs[id, default: []].append(event)
    }

    func noteKey(_ event: NSEvent) {
        let id = focusedID()
        var record: [String: Any] = [
            "t": nowMs(),
            "type": "keyDown",
            "keyCode": Int(event.keyCode),
            "characters": event.characters ?? "",
            "text": text(of: id),
            "dom": text(of: id),
        ]
        if let marked = marked(of: id) { record["marked"] = marked }
        append(id, record)
        let index = (logs[id]?.count ?? 1) - 1
        DispatchQueue.main.async {
            guard var events = self.logs[id], events.indices.contains(index) else { return }
            events[index]["text"] = self.text(of: id)
            events[index]["dom"] = self.text(of: id)
            if let marked = self.marked(of: id) { events[index]["marked"] = marked }
            self.logs[id] = events
        }
    }

    func noteText(_ id: String) {
        if suppress { return }
        var record: [String: Any] = [
            "t": nowMs(),
            "type": "text",
            "text": text(of: id),
            "dom": text(of: id),
        ]
        if let marked = marked(of: id) {
            record["marked"] = marked
            append(id, record)
            append(id, [
                "t": nowMs(),
                "type": "marked",
                "data": marked,
                "text": text(of: id),
                "dom": text(of: id),
            ])
        } else {
            append(id, record)
        }
    }

    func reset(_ id: String) -> Bool {
        guard logs[id] != nil else { return false }
        suppress = true
        defer { suppress = false }
        if id == "textview" { textView.string = "" }
        if id == "textfield" { textField.stringValue = "" }
        logs[id] = []
        return true
    }

    func focus(_ id: String) -> Bool {
        // The driver asks from the background: a cooperative activate() is
        // ignored while another app is in front, as Electron's focus is not.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        if id == "textview" {
            window.makeFirstResponder(textView)
            quiet(textView)
            return true
        }
        if id == "textfield" {
            window.makeFirstResponder(textField)
            if let editor = window.fieldEditor(false, for: textField) as? NSTextView {
                editor.setAccessibilityIdentifier("textfield")
                quiet(editor)
            }
            return true
        }
        return false
    }

    func state() -> [String: Any] {
        [
            "app": "appkit",
            "pid": Int(ProcessInfo.processInfo.processIdentifier),
            "fields": [
                "textview": ["text": text(of: "textview"), "dom": text(of: "textview"), "events": logs["textview"] ?? []],
                "textfield": ["text": text(of: "textfield"), "dom": text(of: "textfield"), "events": logs["textfield"] ?? []],
            ],
        ]
    }

    func respond(to raw: Data) -> Data {
        guard let text = String(data: raw, encoding: .utf8) else {
            return httpJSON(400, ["error": "bad request"])
        }
        let line = text.split(separator: "\r\n", maxSplits: 1).first.map(String.init) ?? ""
        let parts = line.split(separator: " ")
        guard parts.count >= 2 else { return httpJSON(400, ["error": "bad request"]) }
        let method = String(parts[0])
        let (path, query) = splitTarget(String(parts[1]))
        if method == "GET" && path == "/state" { return httpJSON(200, state()) }
        if method == "POST" && (path == "/reset" || path == "/focus") {
            guard let field = query["field"] else { return httpJSON(400, ["error": "missing field"]) }
            let ok = path == "/reset" ? reset(field) : focus(field)
            return httpJSON(ok ? 200 : 404, ["ok": ok])
        }
        return httpJSON(404, ["error": "not found"])
    }
}

final class ProbeDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let built = makeWindow()
        ProbeModel.shared.window = built.window
        ProbeModel.shared.textView = built.textView
        ProbeModel.shared.textField = built.textField
        built.window.makeKeyAndOrderFront(nil)
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            ProbeModel.shared.noteKey(event)
            return event
        }
        NotificationCenter.default.addObserver(
            forName: NSText.didChangeNotification, object: built.textView, queue: .main
        ) { _ in
            ProbeModel.shared.noteText("textview")
        }
        NotificationCenter.default.addObserver(
            forName: NSControl.textDidChangeNotification, object: built.textField, queue: .main
        ) { _ in
            ProbeModel.shared.noteText("textfield")
        }
        startServer()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

func makeWindow() -> (window: NSWindow, textView: NSTextView, textField: NSTextField) {
    let window = NSWindow(
        contentRect: NSRect(x: 240, y: 240, width: 640, height: 420),
        styleMask: [.titled, .closable, .miniaturizable, .resizable],
        backing: .buffered,
        defer: false
    )
    window.title = "LayoutFix Probe (AppKit)"
    window.isReleasedWhenClosed = false
    let content = NSView()
    window.contentView = content

    let scroll = NSTextView.scrollableTextView()
    let textView = scroll.documentView as! NSTextView
    textView.isRichText = false
    textView.isEditable = true
    textView.isSelectable = true
    textView.font = NSFont.systemFont(ofSize: 16)
    textView.setAccessibilityIdentifier("textview")
    quiet(textView)

    let textField = NSTextField(string: "")
    textField.font = NSFont.systemFont(ofSize: 16)
    textField.setAccessibilityIdentifier("textfield")

    let viewLabel = NSTextField(labelWithString: "textview")
    let fieldLabel = NSTextField(labelWithString: "textfield")
    for view in [viewLabel, scroll, fieldLabel, textField] {
        view.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(view)
    }
    NSLayoutConstraint.activate([
        viewLabel.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
        viewLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
        scroll.topAnchor.constraint(equalTo: viewLabel.bottomAnchor, constant: 4),
        scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
        scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
        scroll.heightAnchor.constraint(equalToConstant: 140),
        fieldLabel.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 12),
        fieldLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
        textField.topAnchor.constraint(equalTo: fieldLabel.bottomAnchor, constant: 4),
        textField.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
        textField.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
    ])
    return (window, textView, textField)
}

func startServer() {
    guard let stateDir = argument("--state-dir") else {
        fputs("missing --state-dir\n", stderr)
        NSApp.terminate(nil)
        return
    }
    let params = NWParameters(tls: nil, tcp: NWProtocolTCP.Options())
    params.requiredInterfaceType = .loopback
    guard let listener = try? NWListener(using: params, on: .any) else {
        fputs("control listener was not created\n", stderr)
        NSApp.terminate(nil)
        return
    }
    listener.newConnectionHandler = { connection in
        accept(connection)
    }
    listener.stateUpdateHandler = { state in
        guard case .ready = state, let port = listener.port else { return }
        let url = URL(fileURLWithPath: stateDir).appendingPathComponent("appkit.port")
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? "\(port.rawValue)\n".write(to: url, atomically: true, encoding: .utf8)
    }
    listener.start(queue: netQueue)
    ProbeDelegate.keepListener = listener
}

extension ProbeDelegate {
    static var keepListener: NWListener?
}

guard argument("--state-dir") != nil else {
    fputs("missing --state-dir\n", stderr)
    exit(2)
}

let app = NSApplication.shared
let delegate = ProbeDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
