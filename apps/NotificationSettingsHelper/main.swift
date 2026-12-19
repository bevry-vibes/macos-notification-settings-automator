import Foundation
import AppKit
import ApplicationServices
import CoreGraphics
import MacosTCC

let CMD = "/tmp/nc_helper_cmd.json"
let RES = "/tmp/nc_helper_result.json"
let STATUS = "/tmp/nc_helper_status.json"
let SETTINGS_BUNDLES = ["com.apple.systempreferences", "com.apple.Notifications-Settings.extension"]

func writeJSON(_ path: String, _ obj: [String: Any]) {
	do {
		let data = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys])
		let tmp = path + ".tmp"
		try data.write(to: URL(fileURLWithPath: tmp))
		_ = try? FileManager.default.removeItem(atPath: path)
		try FileManager.default.moveItem(atPath: tmp, toPath: path)
	} catch {
		NSLog("writeJSON failed: \(error)")
	}
}

func attr(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
	var value: CFTypeRef?
	let err = AXUIElementCopyAttributeValue(el, name as CFString, &value)
	return err == .success ? value : nil
}

func str(_ el: AXUIElement, _ name: String) -> String? {
	guard let v = attr(el, name) else { return nil }
	if let s = v as? String { return s }
	if let n = v as? NSNumber { return n.stringValue }
	return nil
}

func bool(_ el: AXUIElement, _ name: String) -> Bool? {
	guard let v = attr(el, name) else { return nil }
	if let n = v as? NSNumber { return n.boolValue }
	return nil
}

func children(_ el: AXUIElement) -> [AXUIElement] {
	guard let v = attr(el, "AXChildren") else { return [] }
	return (v as? [AXUIElement]) ?? []
}

func actions(_ el: AXUIElement) -> [String] {
	var names: CFArray?
	let err = AXUIElementCopyActionNames(el, &names)
	guard err == .success, let arr = names as? [String] else { return [] }
	return arr
}

func geom(_ el: AXUIElement, _ name: String) -> [String: Double]? {
	guard let v = attr(el, name), CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
	var p = CGPoint.zero
	if AXValueGetValue(v as! AXValue, .cgPoint, &p) { return ["x": Double(p.x), "y": Double(p.y)] }
	var s = CGSize.zero
	if AXValueGetValue(v as! AXValue, .cgSize, &s) { return ["w": Double(s.width), "h": Double(s.height)] }
	return nil
}

func valueDescription(_ v: CFTypeRef?) -> Any? {
	guard let v = v else { return nil }
	if CFGetTypeID(v) == AXValueGetTypeID() {
		var p = CGPoint.zero
		if AXValueGetValue(v as! AXValue, .cgPoint, &p) { return ["x": Double(p.x), "y": Double(p.y)] }
		var s = CGSize.zero
		if AXValueGetValue(v as! AXValue, .cgSize, &s) { return ["w": Double(s.width), "h": Double(s.height)] }
		return "<AXValue>"
	}
	if let s = v as? String { return s }
	if let n = v as? NSNumber { return n }
	return String(describing: v)
}

func describe(_ el: AXUIElement, _ depth: Int, _ maxDepth: Int, _ path: [Int], _ counter: inout Int, _ maxNodes: Int) -> [String: Any]? {
	if depth > maxDepth || counter >= maxNodes { return nil }
	counter += 1
	var n: [String: Any] = ["path": path]
	if let v = str(el, "AXRole") { n["role"] = v }
	if let v = str(el, "AXSubrole") { n["subrole"] = v }
	if let v = str(el, "AXTitle") { n["title"] = v }
	if let v = str(el, "AXDescription") { n["desc"] = v }
	if let v = str(el, "AXIdentifier") { n["identifier"] = v }
	if let v = valueDescription(attr(el, "AXValue")) { n["value"] = v }
	if let v = geom(el, "AXPosition") { n["pos"] = v }
	if let v = geom(el, "AXSize") { n["size"] = v }
	if let v = bool(el, "AXFocused") { n["focused"] = v }
	if let v = bool(el, "AXEnabled") { n["enabled"] = v }
	let acts = actions(el)
	if !acts.isEmpty { n["actions"] = acts }
	if depth < maxDepth {
		let kids = children(el)
		if !kids.isEmpty {
			var out: [[String: Any]] = []
			for (i, k) in kids.enumerated() {
				if let c = describe(k, depth + 1, maxDepth, path + [i], &counter, maxNodes) { out.append(c) }
			}
			if !out.isEmpty { n["children"] = out }
		}
	}
	return n
}

func systemSettingsPID() -> pid_t? {
	NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first?.processIdentifier
}

func elementAt(_ path: [Int], _ app: AXUIElement) -> AXUIElement? {
	var el = app
	for i in path {
		let kids = children(el)
		guard i >= 0 && i < kids.count else { return nil }
		el = kids[i]
	}
	return el
}

func click(_ x: Double, _ y: Double, _ double: Bool) -> [String: Any] {
	let pt = CGPoint(x: x, y: y)
	let clicks = double ? 2 : 1
	func post(_ type: CGEventType) {
		if let ev = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: pt, mouseButton: .left) {
			ev.setIntegerValueField(.mouseEventClickState, value: Int64(clicks))
			ev.post(tap: .cghidEventTap)
		}
	}
	post(.mouseMoved); usleep(120_000)
	for _ in 0..<clicks { post(.leftMouseDown); usleep(80_000); post(.leftMouseUp); usleep(120_000) }
	return ["ok": true, "x": x, "y": y, "clicks": clicks]
}

func key(_ code: Int, _ down: Bool, _ flags: UInt64?) -> [String: Any] {
	if let ev = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: down) {
		if let f = flags { ev.flags = CGEventFlags(rawValue: f) }
		ev.post(tap: .cghidEventTap)
		return ["ok": true]
	}
	return ["ok": false, "error": "could not create key event"]
}

func typeText(_ text: String) -> [String: Any] {
	for ch in text {
		let utf16 = Array(String(ch).utf16)
		if let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true) {
			utf16.withUnsafeBufferPointer { down.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: $0.baseAddress) }
			down.post(tap: .cghidEventTap)
		}
		if let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) {
			utf16.withUnsafeBufferPointer { up.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: $0.baseAddress) }
			up.post(tap: .cghidEventTap)
		}
		usleep(30_000)
	}
	return ["ok": true, "typed": text]
}

func find(_ app: AXUIElement, text: String?, role: String?, maxDepth: Int, maxNodes: Int) -> [String: Any] {
	var matches: [[String: Any]] = []
	var counter = 0
	func walk(_ el: AXUIElement, _ depth: Int, _ path: [Int]) {
		if depth > maxDepth || counter >= maxNodes { return }
		counter += 1
		let r = str(el, "AXRole")
		let t = str(el, "AXTitle")
		let d = str(el, "AXDescription")
		let v = str(el, "AXValue")
		let hay = [r, t, d, v].compactMap { $0 }.joined(separator: " ").lowercased()
		var ok = true
		if let need = text?.lowercased(), !need.isEmpty { ok = hay.contains(need) }
		if let need = role, !need.isEmpty { ok = ok && (r == need) }
		if ok && (text != nil || role != nil) {
			var m: [String: Any] = ["path": path]
			if let x = r { m["role"] = x }
			if let x = t { m["title"] = x }
			if let x = d { m["desc"] = x }
			if let x = v { m["value"] = x }
			if let x = geom(el, "AXPosition") { m["pos"] = x }
			if let x = geom(el, "AXSize") { m["size"] = x }
			m["actions"] = actions(el)
			matches.append(m)
		}
		for (i, k) in children(el).enumerated() { walk(k, depth + 1, path + [i]) }
	}
	walk(app, 0, [])
	return ["ok": true, "count": matches.count, "matches": matches]
}

func process(_ c: [String: Any]) -> [String: Any] {
	let cmd = c["cmd"] as? String ?? ""
	switch cmd {
	case "trust":
		var trusted = MacosTCC.accessibility(targets: SETTINGS_BUNDLES) == .granted
		if !trusted, (c["prompt"] as? Bool) == true {
			trusted = MacosTCC.requestAccessibility(targets: SETTINGS_BUNDLES) == .granted
		}
		return ["ok": true, "trusted": trusted]
	case "windows", "dump", "find":
		guard let pid = (c["pid"] as? NSNumber)?.int32Value ?? systemSettingsPID() else {
			return ["ok": false, "error": "System Settings not running"]
		}
		let app = AXUIElementCreateApplication(pid)
		if cmd == "windows" {
			let wins = (attr(app, "AXWindows") as? [AXUIElement]) ?? []
			var out: [[String: Any]] = []
			for w in wins {
				var o: [String: Any] = [:]
				if let x = str(w, "AXTitle") { o["title"] = x }
				if let x = geom(w, "AXPosition") { o["pos"] = x }
				if let x = geom(w, "AXSize") { o["size"] = x }
				out.append(o)
			}
			return ["ok": true, "pid": pid, "windows": out]
		}
		if cmd == "find" {
			return find(app, text: c["text"] as? String, role: c["role"] as? String,
						maxDepth: (c["max_depth"] as? NSNumber)?.intValue ?? 30,
						maxNodes: (c["max_nodes"] as? NSNumber)?.intValue ?? 8000)
		}
		let maxDepth = (c["max_depth"] as? NSNumber)?.intValue ?? 12
		let maxNodes = (c["max_nodes"] as? NSNumber)?.intValue ?? 4000
		let wins = (attr(app, "AXWindows") as? [AXUIElement]) ?? []
		var counter = 0
		var winNodes: [[String: Any]] = []
		for (i, w) in wins.enumerated() {
			if let n = describe(w, 0, maxDepth, [i], &counter, maxNodes) { winNodes.append(n) }
		}
		return ["ok": true, "pid": pid, "windows": winNodes]
	case "press":
		guard let pid = systemSettingsPID() else { return ["ok": false, "error": "System Settings not running"] }
		let app = AXUIElementCreateApplication(pid)
		guard let path = c["path"] as? [Int], let el = elementAt(path, app) else { return ["ok": false, "error": "bad path"] }
		let err = AXUIElementPerformAction(el, kAXPressAction as CFString)
		return ["ok": err == .success, "error": err == .success ? "" : "AXPress error \(err.rawValue)"]
	case "setvalue":
		guard let pid = systemSettingsPID() else { return ["ok": false, "error": "System Settings not running"] }
		let app = AXUIElementCreateApplication(pid)
		guard let path = c["path"] as? [Int], let el = elementAt(path, app) else { return ["ok": false, "error": "bad path"] }
		let value = c["value"] as? String ?? ""
		let err = AXUIElementSetAttributeValue(el, kAXValueAttribute as CFString, value as CFString)
		return ["ok": err == .success, "error": err == .success ? "" : "setvalue error \(err.rawValue)"]
	case "focus":
		guard let pid = systemSettingsPID() else { return ["ok": false, "error": "System Settings not running"] }
		let app = AXUIElementCreateApplication(pid)
		guard let path = c["path"] as? [Int], let el = elementAt(path, app) else { return ["ok": false, "error": "bad path"] }
		let err = AXUIElementSetAttributeValue(el, kAXFocusedAttribute as CFString, kCFBooleanTrue)
		return ["ok": err == .success, "error": err == .success ? "" : "focus error \(err.rawValue)"]
	case "click":
		return click((c["x"] as! NSNumber).doubleValue, (c["y"] as! NSNumber).doubleValue, (c["double"] as? Bool) ?? false)
	case "key":
		return key((c["code"] as! NSNumber).intValue, (c["down"] as? Bool) ?? true, (c["flags"] as? NSNumber)?.uint64Value)
	case "type":
		return typeText(c["text"] as? String ?? "")
	case "activate":
		if let pid = systemSettingsPID() {
			NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateAllWindows])
			return ["ok": true]
		}
		return ["ok": false, "error": "System Settings not running"]
	case "action":
		guard let pid = systemSettingsPID() else { return ["ok": false, "error": "System Settings not running"] }
		let app = AXUIElementCreateApplication(pid)
		guard let path = c["path"] as? [Int], let el = elementAt(path, app) else { return ["ok": false, "error": "bad path"] }
		guard let name = c["name"] as? String else { return ["ok": false, "error": "missing action name"] }
		let err = AXUIElementPerformAction(el, name as CFString)
		return ["ok": err == .success, "error": err == .success ? "" : "action error \(err.rawValue)"]
	case "scroll":
		guard let x = c["x"] as? NSNumber, let y = c["y"] as? NSNumber, let delta = c["delta"] as? NSNumber else {
			return ["ok": false, "error": "missing x, y, or delta"]
		}
		let pt = CGPoint(x: x.doubleValue, y: y.doubleValue)
		if let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: pt, mouseButton: .left) {
			move.post(tap: .cghidEventTap)
		}
		usleep(100_000)
		if let ev = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(delta.intValue), wheel2: 0, wheel3: 0) {
			ev.post(tap: .cghidEventTap)
			return ["ok": true, "delta": delta.intValue]
		}
		return ["ok": false, "error": "could not create scroll event"]
	case "quit":
		return ["ok": true, "quit": true]
	default:
		return ["ok": false, "error": "unknown command \(cmd)"]
	}
}

// --- window and application run loop ---

let initial: [String: Any] = ["pid": ProcessInfo.processInfo.processIdentifier, "trusted": MacosTCC.accessibility(targets: SETTINGS_BUNDLES) == .granted,
							  "app": "macOS Notification Settings Automator", "started": Date().timeIntervalSince1970]
writeJSON(STATUS, initial)

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
	private let modes = ["complete", "new", "divergent"]
	private let modeLabels = ["All apps", "New apps", "Apps with different settings"]
	private let modeDetails = [
		"Checks every app in System Settings and applies the intended notification settings. Takes about ten minutes.",
		"Checks only apps added since settings were last applied.",
		"Checks only apps whose saved notification settings differ from the intended setup.",
	]

	private var window: NSWindow?
	private var commandTimer: Timer?
	private var statusTimer: Timer?
	private var statusLabel: NSTextField?
	private var spinner: NSProgressIndicator?
	private var howHeading: NSTextField?
	private var steps: NSTextField?
	private var openButton: NSButton?
	private var checkButton: NSButton?
	private var modeHeading: NSTextField?
	private var modePopup: NSPopUpButton?
	private var modeDetail: NSTextField?
	private var settingsSummary: NSTextField?
	private var progressLabel: NSTextField?
	private var progressBar: NSProgressIndicator?
	private var applyButton: NSButton?
	private var footerLabel: NSTextField?
	private var uiProcess: Process?
	private var uiExitStatus: Int32?
	private var lastRunMode = "complete"
	private var uiStartedAt: Date?
	private var uiLaunchError: String?
	private var wasReady = false
	private var sawInitialStatus = false
	private var autoStarted = false

	func applicationDidFinishLaunching(_ notification: Notification) {
		// Record the per-target request so the helper appears under Recently Requested.
		_ = MacosTCC.requestAccessibility(targets: SETTINGS_BUNDLES)
		showWindow()
		let commandTimer = Timer(timeInterval: 0.15, target: self, selector: #selector(pollCommand), userInfo: nil, repeats: true)
		RunLoop.main.add(commandTimer, forMode: .common)
		self.commandTimer = commandTimer
		let statusTimer = Timer(timeInterval: 1.0, target: self, selector: #selector(refreshStatus), userInfo: nil, repeats: true)
		RunLoop.main.add(statusTimer, forMode: .common)
		self.statusTimer = statusTimer
		refreshStatus()
	}

	func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
		showWindow()
		return true
	}

	func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
		false
	}

	private func showWindow() {
		if window == nil {
			window = makeWindow()
		}
		guard let window else { return }
		window.makeKeyAndOrderFront(nil)
		NSApp.activate(ignoringOtherApps: true)
	}

	private func appSupportDir() -> String {
		let home = FileManager.default.homeDirectoryForCurrentUser.path
		return "\(home)/Library/Application Support/macOS Notification Settings Automator"
	}

	private func automatorConfig() -> [String: Any] {
		let path = appSupportDir() + "/config.json"
		if let data = FileManager.default.contents(atPath: path),
		   let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
			return obj
		}
		let root = URL(fileURLWithPath: #filePath)
			.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
		return [
			"repo_root": root,
			"python": "/opt/homebrew/opt/python@3.15/bin/python3.15",
			"path": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
		]
	}

	private func readUIProgress() -> [String: Any]? {
		let path = appSupportDir() + "/ui-progress.json"
		guard let data = FileManager.default.contents(atPath: path),
			  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
		return obj
	}

	private func intField(_ obj: [String: Any], _ key: String) -> Int {
		(obj[key] as? NSNumber)?.intValue ?? 0
	}

	private func selectedMode() -> String {
		let index = modePopup?.indexOfSelectedItem ?? 0
		return modes.indices.contains(index) ? modes[index] : "complete"
	}

	@discardableResult
	private func beginApplying(mode: String) -> Bool {
		guard overallGranted(), uiProcess == nil else { return false }
		let config = automatorConfig()
		let root = config["repo_root"] as? String ?? ""
		let liveReadable = settingsProgress().live != nil
		let script = root + (liveReadable ? "/scripts/run.py" : "/scripts/app-apply.py")
		let python = config["python"] as? String ?? "/opt/homebrew/opt/python@3.15/bin/python3.15"
		guard FileManager.default.fileExists(atPath: script) else {
			uiLaunchError = "Couldn't start. Reinstall the helper from its project folder."
			refreshStatus()
			return false
		}
		try? FileManager.default.removeItem(atPath: appSupportDir() + "/ui-progress.json")
		let process = Process()
		process.executableURL = URL(fileURLWithPath: python)
		process.arguments = [script, "--mode", mode]
		process.currentDirectoryURL = URL(fileURLWithPath: root)
		var env = ProcessInfo.processInfo.environment
		env["PATH"] = config["path"] as? String ?? "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
		env["PYTHONUNBUFFERED"] = "1"
		process.environment = env
		let logPath = appSupportDir() + "/ui-pass.log"
		FileManager.default.createFile(atPath: logPath, contents: nil)
		if let handle = FileHandle(forWritingAtPath: logPath) {
			try? handle.truncate(atOffset: 0)
			process.standardOutput = handle
			process.standardError = handle
		}
		process.terminationHandler = { [weak self] proc in
			DispatchQueue.main.async {
				guard let self else { return }
				self.uiProcess = nil
				self.uiExitStatus = proc.terminationStatus
				self.refreshStatus()
			}
		}
		lastRunMode = mode
		uiExitStatus = nil
		uiLaunchError = nil
		uiStartedAt = Date()
		do {
			try process.run()
		} catch {
			uiProcess = nil
			uiLaunchError = "Couldn't start. Reinstall the helper from its project folder."
			refreshStatus()
			return false
		}
		uiProcess = process
		refreshStatus()
		return true
	}

	@objc private func applySettingsClicked(_ sender: Any?) {
		_ = beginApplying(mode: selectedMode())
	}

	@objc private func modeChanged(_ sender: Any?) {
		refreshStatus()
	}

	@objc private func pollCommand() {
		guard FileManager.default.fileExists(atPath: CMD),
			  let data = try? Data(contentsOf: URL(fileURLWithPath: CMD)),
			  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
		try? FileManager.default.removeItem(atPath: CMD)
		let cmd = obj["cmd"] as? String ?? ""
		let result: [String: Any]
		if cmd == "apply" || cmd == "ui_start" {
			let requested = obj["mode"] as? String ?? "complete"
			let mode = modes.contains(requested) ? requested : "complete"
			if let popup = modePopup, let index = modes.firstIndex(of: mode) {
				popup.selectItem(at: index)
			}
			let started = beginApplying(mode: mode)
			result = ["ok": started, "started": started, "running": uiProcess != nil, "mode": mode]
		} else {
			result = process(obj)
		}
		let quitting = cmd == "quit"
		writeJSON(RES, result)
		writeJSON(STATUS, ["pid": ProcessInfo.processInfo.processIdentifier, "trusted": overallGranted(),
						   "last_cmd": cmd, "last_ok": result["ok"] as? Bool ?? false,
						   "at": Date().timeIntervalSince1970, "app": "macOS Notification Settings Automator"])
		if quitting {
			uiProcess?.terminate()
			NSApp.terminate(nil)
			return
		}
		refreshStatus()
	}

	private func overallGranted() -> Bool {
		MacosTCC.accessibility(targets: SETTINGS_BUNDLES) == .granted
	}

	private func granted(_ bundle: String) -> Bool {
		MacosTCC.accessibility(targets: [bundle]) == .granted
	}

	private func showIndeterminateBar() {
		progressBar?.isHidden = false
		progressBar?.stopAnimation(nil)
		progressBar?.isIndeterminate = true
		progressBar?.startAnimation(nil)
	}

	private func showDeterminateBar(_ value: Double) {
		progressBar?.stopAnimation(nil)
		progressBar?.isHidden = false
		progressBar?.isIndeterminate = false
		progressBar?.minValue = 0
		progressBar?.maxValue = 1
		progressBar?.doubleValue = max(0, min(1, value))
	}

	private func updateRunSection(ready: Bool) {
		guard ready else {
			progressLabel?.isHidden = true
			progressBar?.isHidden = true
			return
		}
		progressLabel?.isHidden = false
		let running = uiProcess != nil
		applyButton?.isEnabled = !running
		modePopup?.isEnabled = !running
		if running {
			applyButton?.title = "Applying…"
			if let p = readUIProgress() {
				let status = p["status"] as? String ?? ""
				let total = intField(p, "total")
				let completed = intField(p, "completed")
				if status == "running" && total > 0 {
					let rawCurrent = p["current"] as? String ?? ""
					let currentName = rawCurrent.split(separator: ",").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
					var text = "Applying settings…  \(completed) of \(total) apps checked"
					if !currentName.isEmpty { text += "\nCurrent app: \(currentName)" }
					progressLabel?.stringValue = text
					progressLabel?.textColor = .labelColor
					showDeterminateBar(total > 0 ? Double(completed) / Double(total) : 0)
				} else if status == "done" {
					progressLabel?.stringValue = "Finishing up…"
					progressLabel?.textColor = .labelColor
					showDeterminateBar(1)
				} else if status == "failed" {
					progressLabel?.stringValue = "Stopping…"
					progressLabel?.textColor = .systemOrange
					progressBar?.isHidden = true
				} else {
					progressLabel?.stringValue = "Getting things ready…"
					progressLabel?.textColor = .systemOrange
					showIndeterminateBar()
				}
			} else {
				progressLabel?.stringValue = "Getting things ready…"
				progressLabel?.textColor = .systemOrange
				showIndeterminateBar()
			}
			footerLabel?.stringValue = "Applying settings now. Please don't use the Mac until it finishes."
			footerLabel?.textColor = .systemOrange
			return
		}
		if let launchError = uiLaunchError {
			progressLabel?.stringValue = launchError
			progressLabel?.textColor = .systemRed
			progressBar?.isHidden = true
			applyButton?.title = "Try Again"
			footerLabel?.stringValue = "Nothing was changed. You can try again when you're ready."
			footerLabel?.textColor = .secondaryLabelColor
			return
		}
		if let p = readUIProgress() {
			let status = p["status"] as? String ?? ""
			let changes = intField(p, "changes")
			let failures = intField(p, "failures")
			let total = intField(p, "total")
			let completed = intField(p, "completed")
			if status == "done" {
				var message: String
				if total == 0 && changes == 0 && failures == 0 {
					switch lastRunMode {
					case "new":
						message = "Nothing to do. There are no new apps since the last check."
					case "divergent":
						message = "Nothing to do. Every app already matches the intended settings."
					default:
						message = "Finished. No changes were needed."
					}
				} else if changes == 0 && failures == 0 {
					message = "Finished. No app settings needed changing."
				} else if failures == 0 {
					message = "Finished. \(changes) \(changes == 1 ? "app was" : "apps were") updated."
				} else {
					message = "Finished. \(changes) updated; \(failures) couldn't be changed."
				}
				if total > 0 { message += "\n\(completed) of \(total) apps checked." }
				progressLabel?.stringValue = message
				progressLabel?.textColor = failures == 0 ? .systemGreen : .labelColor
				showDeterminateBar(1)
				applyButton?.title = "Apply Again"
				footerLabel?.stringValue = "Finished. You can close this window."
			} else if status == "failed" {
				let raw = p["message"] as? String ?? ""
				if raw.localizedCaseInsensitiveContains("screen is locked") || raw.localizedCaseInsensitiveContains("screen locked") {
					progressLabel?.stringValue = "Couldn't finish. The screen was locked.\nUnlock the Mac, then try again."
				} else {
					progressLabel?.stringValue = "Couldn't finish. Something went wrong.\nTry again in a moment."
				}
				progressLabel?.textColor = .systemRed
				progressBar?.isHidden = true
				applyButton?.title = "Try Again"
				footerLabel?.stringValue = "Nothing was lost. You can try again when you're ready."
			} else {
				progressLabel?.stringValue = "The last attempt stopped before finishing.\nClick Apply Again to try again."
				progressLabel?.textColor = .systemOrange
				progressBar?.isHidden = true
				applyButton?.title = "Apply Again"
				footerLabel?.stringValue = "Closing this window won't stop the helper."
			}
			footerLabel?.textColor = .secondaryLabelColor
		} else if uiExitStatus != nil {
			let code = uiExitStatus ?? 0
			if code == 0 {
				let message: String
				switch lastRunMode {
				case "new":
					message = "Nothing to do. There are no new apps since the last check."
				case "divergent":
					message = "Nothing to do. Every app already matches the intended settings."
				default:
					message = "Finished. No changes were needed."
				}
				progressLabel?.stringValue = message
				progressLabel?.textColor = .systemGreen
				applyButton?.title = "Apply Again"
				footerLabel?.stringValue = "Finished. You can close this window."
			} else {
				progressLabel?.stringValue = "Couldn't finish. Something went wrong.\nTry again in a moment."
				progressLabel?.textColor = .systemRed
				applyButton?.title = "Try Again"
				footerLabel?.stringValue = "Nothing was changed. You can try again when you're ready."
			}
			progressBar?.isHidden = true
			footerLabel?.textColor = .secondaryLabelColor
		} else {
			progressLabel?.stringValue = "Ready to apply.\nChoose what to apply, then click Apply changes."
			progressLabel?.textColor = .secondaryLabelColor
			progressBar?.isHidden = true
			applyButton?.title = "Apply changes"
			if selectedMode() == "complete" {
				footerLabel?.stringValue = "Applying all apps takes about 10 minutes. It plays sound cues before controlling the pointer, so don't use the Mac while it runs."
			} else {
				footerLabel?.stringValue = "Only matching apps are checked. It plays sound cues before controlling the pointer, so don't use the Mac while it runs."
			}
			footerLabel?.textColor = .secondaryLabelColor
		}
	}

	@objc private func refreshStatus() {
		let overall = overallGranted()
		let settings = granted("com.apple.systempreferences")
		if overall {
			statusLabel?.stringValue = "Permission: Ready. This helper can control System Settings."
			statusLabel?.textColor = .systemGreen
			spinner?.stopAnimation(nil)
			spinner?.isHidden = true
		} else if settings {
			statusLabel?.stringValue = "Permission: Almost there. Notifications still needs Override System Protections."
			statusLabel?.textColor = .systemOrange
			spinner?.startAnimation(nil)
			spinner?.isHidden = false
		} else {
			statusLabel?.stringValue = "Permission: Needed. Follow the steps below so this helper can control System Settings."
			statusLabel?.textColor = .systemOrange
			spinner?.startAnimation(nil)
			spinner?.isHidden = false
		}
		howHeading?.isHidden = overall
		steps?.isHidden = overall
		openButton?.isHidden = overall
		checkButton?.isHidden = overall
		modeHeading?.isHidden = !overall
		modePopup?.isHidden = !overall
		modeDetail?.isHidden = !overall
		applyButton?.isHidden = !overall
		updateSettingsSummary()
		updateModeDetail()
		updateRunSection(ready: overall)
		if !overall {
			footerLabel?.stringValue = "Closing this window won't stop the helper. Open the app again to show this window."
			footerLabel?.textColor = .secondaryLabelColor
		}
		if overall && !wasReady && sawInitialStatus && !autoStarted {
			autoStarted = true
			DispatchQueue.main.async { [weak self] in _ = self?.beginApplying(mode: "complete") }
		}
		sawInitialStatus = true
		wasReady = overall
	}

	private func updateModeDetail() {
		let index = modePopup?.indexOfSelectedItem ?? 0
		if modeDetails.indices.contains(index) {
			modeDetail?.stringValue = modeDetails[index]
		}
	}

	private func settingsProgress() -> (live: (checked: Int, atTarget: Int)?, legacy: (checked: Int, atTarget: Int)?, new: Int?) {
		let home = FileManager.default.homeDirectoryForCurrentUser.path
		let livePath = "\(home)/Library/Group Containers/group.com.apple.usernoted/Library/Preferences/group.com.apple.usernoted.plist"
		let legacyPath = "\(home)/Library/Preferences/com.apple.ncprefs.plist"
		let statePath = "\(home)/Library/Application Support/macOS Notification Settings Automator/state.json"
		let targetSet: UInt64 = (1 << 25) | (1 << 12)
		let targetClear: UInt64 = (1 << 0) | (1 << 1) | (1 << 2) | (1 << 3) | (1 << 4) | (1 << 34)
		let featureMask = targetSet | targetClear | (1 << 26) | (1 << 29)
		func scan(_ path: String) -> (checked: Int, atTarget: Int, bundles: Set<String>)? {
			guard let data = FileManager.default.contents(atPath: path),
				  let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
				  let rawApps = plist["apps"] as? [Any] else { return nil }
			var checked = 0
			var atTarget = 0
			var bundles = Set<String>()
			for raw in rawApps {
				guard let app = raw as? [String: Any],
					  let bundle = app["bundle-id"] as? String,
					  !bundle.isEmpty,
					  !bundle.hasPrefix("_SYSTEM_CENTER_") else { continue }
				bundles.insert(bundle)
				let flags = (app["flags"] as? NSNumber)?.uint64Value ?? 0
				let auth = (app["auth"] as? NSNumber)?.uint64Value ?? 0
				let visibility = (app["content_visibility"] as? NSNumber)?.intValue ?? 0
				let grouping = (app["grouping"] as? NSNumber)?.intValue ?? 0
				var target = (flags | targetSet) & ~targetClear
				if auth & (1 << 8) != 0 { target |= (1 << 29) }
				if auth & (1 << 4) != 0 { target |= (1 << 26) }
				checked += 1
				if ((flags ^ target) & featureMask) == 0 && visibility == 0 && grouping == 0 {
					atTarget += 1
				}
			}
			return (checked, atTarget, bundles)
		}
		let live = scan(livePath)
		let legacy = scan(legacyPath)
		var newCount: Int?
		if let data = FileManager.default.contents(atPath: statePath),
		   let state = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
		   let baseline = state["bundles"] as? [String] {
			var bundles = Set<String>()
			if let live { bundles.formUnion(live.bundles) }
			if let legacy { bundles.formUnion(legacy.bundles) }
			newCount = bundles.subtracting(Set(baseline)).count
		}
		return (live.map { ($0.checked, $0.atTarget) }, legacy.map { ($0.checked, $0.atTarget) }, newCount)
	}

	private func updateSettingsSummary() {
		let progress = settingsProgress()
		var lines: [String] = []
		if let legacy = progress.legacy {
			let differences = legacy.checked - legacy.atTarget
			if differences == 0 {
				lines.append("\(legacy.checked) of \(legacy.checked) apps match the intended notification settings.")
			} else {
				lines.append("\(legacy.atTarget) of \(legacy.checked) apps match the intended settings; \(differences) still differ.")
			}
		} else if progress.live == nil {
			lines.append("Notification settings haven't been checked yet.")
		}
		if let new = progress.new {
			lines.append("New apps since setup: \(new).")
		} else {
			lines.append("New apps since setup: not recorded yet.")
		}
		if progress.live == nil {
			lines.append("Live updates need Files & Folders access to Notifications data.")
		}
		settingsSummary?.stringValue = lines.joined(separator: "\n")
		if let legacy = progress.legacy, legacy.checked == legacy.atTarget, (progress.new ?? 0) == 0 {
			settingsSummary?.textColor = .systemGreen
		} else {
			settingsSummary?.textColor = .labelColor
		}
	}

	@objc private func openPrivacySecurity() {
		if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension") {
			NSWorkspace.shared.open(url)
		}
	}

	@objc private func checkAgain() {
		refreshStatus()
	}

	private func makeWindow() -> NSWindow {
		let width: CGFloat = 560
		let height: CGFloat = 610
		let window = NSWindow(
			contentRect: NSRect(x: 0, y: 0, width: width, height: height),
			styleMask: [.titled, .closable, .miniaturizable],
			backing: .buffered,
			defer: false
		)
		window.title = "macOS Notification Settings Automator"
		window.isReleasedWhenClosed = false
		window.center()
		let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))

		let title = NSTextField(labelWithString: "macOS Notification Settings Automator")
		title.font = .systemFont(ofSize: 19, weight: .semibold)
		title.frame = NSRect(x: 24, y: 562, width: width - 48, height: 26)
		content.addSubview(title)

		let subtitle = NSTextField(wrappingLabelWithString: "Keeps notification settings consistent across the apps on this Mac.")
		subtitle.font = .systemFont(ofSize: 13)
		subtitle.textColor = .secondaryLabelColor
		subtitle.frame = NSRect(x: 24, y: 522, width: width - 48, height: 34)
		content.addSubview(subtitle)

		let status = NSTextField(wrappingLabelWithString: "Permission: Checking…")
		status.font = .systemFont(ofSize: 13, weight: .medium)
		status.frame = NSRect(x: 24, y: 476, width: width - 48, height: 38)
		content.addSubview(status)
		self.statusLabel = status

		let spinner = NSProgressIndicator(frame: NSRect(x: width - 44, y: 478, width: 20, height: 20))
		spinner.style = .spinning
		spinner.controlSize = .small
		spinner.isDisplayedWhenStopped = false
		content.addSubview(spinner)
		self.spinner = spinner

		let divider = NSBox(frame: NSRect(x: 24, y: 462, width: width - 48, height: 1))
		divider.boxType = .separator
		content.addSubview(divider)

		let howHeading = NSTextField(labelWithString: "How to allow access")
		howHeading.font = .systemFont(ofSize: 13, weight: .semibold)
		howHeading.frame = NSRect(x: 24, y: 436, width: width - 48, height: 18)
		content.addSubview(howHeading)
		self.howHeading = howHeading

		let steps = NSTextField(wrappingLabelWithString: """
		1. Open System Settings → Privacy & Security → System & App Protection Override.
		2. Click +, then choose Recently Requested → macOS Notification Settings Automator (or Choose App…).
		3. Choose Override System Protections (not Choose Apps), then confirm.
		4. Return here. Applying starts automatically once access is approved.
		""")
		steps.font = .systemFont(ofSize: 11.5)
		steps.frame = NSRect(x: 24, y: 346, width: width - 48, height: 84)
		content.addSubview(steps)
		self.steps = steps

		let modeHeading = NSTextField(labelWithString: "What to apply")
		modeHeading.font = .systemFont(ofSize: 13, weight: .semibold)
		modeHeading.frame = NSRect(x: 24, y: 436, width: width - 48, height: 18)
		modeHeading.isHidden = true
		content.addSubview(modeHeading)
		self.modeHeading = modeHeading

		let modePopup = NSPopUpButton(frame: NSRect(x: 24, y: 398, width: 280, height: 28), pullsDown: false)
		modePopup.addItems(withTitles: modeLabels)
		modePopup.selectItem(at: 0)
		modePopup.target = self
		modePopup.action = #selector(modeChanged(_:))
		modePopup.isHidden = true
		content.addSubview(modePopup)
		self.modePopup = modePopup

		let modeDetail = NSTextField(wrappingLabelWithString: modeDetails[0])
		modeDetail.font = .systemFont(ofSize: 11)
		modeDetail.textColor = .secondaryLabelColor
		modeDetail.frame = NSRect(x: 24, y: 360, width: width - 48, height: 34)
		modeDetail.isHidden = true
		content.addSubview(modeDetail)
		self.modeDetail = modeDetail

		let divider2 = NSBox(frame: NSRect(x: 24, y: 340, width: width - 48, height: 1))
		divider2.boxType = .separator
		content.addSubview(divider2)

		let settingsHeading = NSTextField(labelWithString: "Notification settings progress")
		settingsHeading.font = .systemFont(ofSize: 13, weight: .semibold)
		settingsHeading.frame = NSRect(x: 24, y: 316, width: width - 48, height: 18)
		content.addSubview(settingsHeading)

		let summary = NSTextField(wrappingLabelWithString: "Checking notification settings…")
		summary.font = .systemFont(ofSize: 12)
		summary.frame = NSRect(x: 24, y: 252, width: width - 48, height: 60)
		content.addSubview(summary)
		self.settingsSummary = summary

		let progress = NSTextField(wrappingLabelWithString: "Ready to apply.")
		progress.font = .systemFont(ofSize: 12)
		progress.frame = NSRect(x: 24, y: 190, width: width - 48, height: 56)
		progress.isHidden = true
		content.addSubview(progress)
		self.progressLabel = progress

		let bar = NSProgressIndicator(frame: NSRect(x: 24, y: 168, width: width - 48, height: 12))
		bar.style = .bar
		bar.isIndeterminate = false
		bar.minValue = 0
		bar.maxValue = 1
		bar.isHidden = true
		content.addSubview(bar)
		self.progressBar = bar

		let footer = NSTextField(wrappingLabelWithString: "Closing this window won't stop the helper. Open the app again to show this window.")
		footer.font = .systemFont(ofSize: 11)
		footer.textColor = .secondaryLabelColor
		footer.frame = NSRect(x: 24, y: 92, width: width - 48, height: 34)
		content.addSubview(footer)
		self.footerLabel = footer

		let apply = NSButton(title: "Apply changes", target: self, action: #selector(applySettingsClicked(_:)))
		apply.frame = NSRect(x: 24, y: 34, width: 220, height: 36)
		apply.bezelStyle = .rounded
		apply.font = .systemFont(ofSize: 13, weight: .medium)
		apply.keyEquivalent = "\r"
		apply.isHidden = true
		content.addSubview(apply)
		self.applyButton = apply

		let open = NSButton(title: "Open Privacy & Security", target: self, action: #selector(openPrivacySecurity))
		open.frame = NSRect(x: 24, y: 34, width: 190, height: 32)
		open.bezelStyle = .rounded
		content.addSubview(open)
		self.openButton = open

		let check = NSButton(title: "Check Again", target: self, action: #selector(checkAgain))
		check.frame = NSRect(x: 222, y: 34, width: 120, height: 32)
		check.bezelStyle = .rounded
		content.addSubview(check)
		self.checkButton = check

		window.contentView = content
		return window
	}
}

let app = NSApplication.shared
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.setActivationPolicy(.accessory)
withExtendedLifetime(appDelegate) {
	app.run()
}
