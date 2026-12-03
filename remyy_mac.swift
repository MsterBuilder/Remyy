// Remyy for Mac: a native window around the same remyy.html page.
// Starts the local helper (remyy_server.py), shows the page in a WKWebView, and stops the helper on quit.
// Built by install_remyy_native.sh:  swiftc -O remyy_mac.swift -framework Cocoa -framework WebKit -framework Speech -framework AVFoundation -framework Security
import Cocoa
import WebKit
import Speech
import AVFoundation
import Security

let port = 8765
let pageURL = URL(string: "http://localhost:\(port)/remyy.html")!


// MARK: iCloud memory
// Shares Remyy's memory with the iPhone app through iCloud key-value storage. It only turns on when this build is signed
// with the iCloud entitlement (install_remyy_native.sh does that when it finds your provisioning profile). Otherwise the
// page keeps its memory on this Mac only.
let kvKey = "remyy_memory_v1"
let iCloudOn: Bool = {
    guard let task = SecTaskCreateFromSelf(nil),
          let v = SecTaskCopyValueForEntitlement(task, "com.apple.developer.ubiquity-kvstore-identifier" as CFString, nil) else { return false }
    return (v as? String)?.isEmpty == false
}()

// MARK: wake word
// Safari's web view has no speech recognition, so this script gives the page a webkitSpeechRecognition
// that is backed by Apple's Speech framework (on-device when the Mac supports it).
let speechShim = """
(function(){
  if (window.SpeechRecognition || window.webkitSpeechRecognition) return;
  let active = null;
  const post = m => { try { window.webkit.messageHandlers.remyySR.postMessage(m); } catch (e) {} };
  class Rec {
    constructor(){ this.continuous=false; this.interimResults=false; this.lang="en-US";
      this.onresult=null; this.onerror=null; this.onend=null; this.onstart=null; this._on=false; }
    start(){ if (active && active !== this) { active._on = false; } active = this; this._on = true;
      post({cmd:"start", lang:this.lang}); if (this.onstart) this.onstart(); }
    abort(){ if (!this._on) return; this._on = false; if (active === this) active = null; post({cmd:"stop"}); }
    stop(){ this.abort(); }
  }
  window.SpeechRecognition = window.webkitSpeechRecognition = Rec;
  window.__remyySR = { native(ev){
    const r = active; if (!r || !r._on) return;
    if (ev.type === "result") {
      const alt = [{transcript: ev.transcript, confidence: 1}]; alt.isFinal = !!ev.final;
      if (r.onresult) r.onresult({resultIndex: 0, results: [alt]});
    } else if (ev.type === "error") { if (r.onerror) r.onerror({error: ev.error}); }
    else if (ev.type === "end") { r._on = false; active = null; if (r.onend) r.onend(); }
  }};
})();
"""

final class WakeListener {
    var engine = AVAudioEngine()
    var request: SFSpeechAudioBufferRecognitionRequest?
    var task: SFSpeechRecognitionTask?
    var running = false
    var gen = 0
    var emit: (([String: Any]) -> Void)?

    func start() {
        stop()
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if status == .authorized { self.begin() }
                else { self.emit?(["type": "error", "error": "not-allowed"]); self.emit?(["type": "end"]) }
            }
        }
    }

    private func begin() {
        guard let rec = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), rec.isAvailable else {
            emit?(["type": "error", "error": "service-not-allowed"]); emit?(["type": "end"]); return
        }
        gen += 1
        let my = gen
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if rec.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        request = req
        engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in req.append(buffer) }
        engine.prepare()
        do { try engine.start() } catch {
            teardown(); emit?(["type": "error", "error": "audio-capture"]); emit?(["type": "end"]); return
        }
        running = true
        task = rec.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self = self, self.running, my == self.gen else { return }
                if let r = result {
                    self.emit?(["type": "result", "transcript": r.bestTranscription.formattedString, "final": r.isFinal])
                }
                if error != nil || (result?.isFinal ?? false) {
                    self.teardown()
                    self.emit?(["type": "end"])          // the page starts listening again by itself
                }
            }
        }
    }

    func stop() { gen += 1; teardown() }

    private func teardown() {
        running = false
        task?.cancel(); task = nil
        request?.endAudio(); request = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKScriptMessageHandler {
    var window: NSWindow!
    var web: WKWebView!
    var helper: Process?
    var quitting = false
    var enteredFullScreen = false
    var lastDownload: URL?
    let wake = WakeListener()
    let dataDir = NSHomeDirectory() + "/.remyy"

    // MARK: launch
    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        try? FileManager.default.createDirectory(atPath: dataDir, withIntermediateDirectories: true)
        buildWindow()
        stopStaleHelper()
        if !shell("/usr/sbin/lsof", ["-nP", "-iTCP:\(port)", "-sTCP:LISTEN", "-t"]).isEmpty {
            fail("Port \(port) is being used by another program. Quit it and open Remyy again.")
            return
        }
        guard let script = Bundle.main.resourcePath.map({ $0 + "/remyy_server.py" }),
              FileManager.default.fileExists(atPath: script) else {
            fail("remyy_server.py is missing from the app. Run install_remyy_native.sh again.")
            return
        }
        guard let python = ["/opt/homebrew/bin/python3", "/usr/local/bin/python3", "/usr/bin/python3"]
            .first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            fail("Remyy needs python3. Open Terminal and run: xcode-select --install")
            return
        }
        startHelper(python: python, script: script)
    }

    func startHelper(python: String, script: String) {
        let logPath = dataDir + "/launcher.log"
        if !FileManager.default.fileExists(atPath: logPath) { FileManager.default.createFile(atPath: logPath, contents: nil) }
        let log = FileHandle(forWritingAtPath: logPath)
        _ = try? log?.seekToEnd()

        let p = Process()
        p.executableURL = URL(fileURLWithPath: python)
        p.arguments = [script, "--port", "\(port)", "--no-browser"]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["PYTHONUNBUFFERED"] = "1"
        p.environment = env
        if let log = log { p.standardOutput = log; p.standardError = log }
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self, !self.quitting else { return }
                self.fail("The Remyy helper stopped. Details are in \(self.dataDir)/launcher.log")
            }
        }
        do { try p.run() } catch {
            fail("Could not start the Remyy helper: \(error.localizedDescription)")
            return
        }
        helper = p
        try? "\(p.processIdentifier)".write(toFile: dataDir + "/helper.pid", atomically: true, encoding: .utf8)

        // wait (off the main thread) until the helper answers, then load the page
        DispatchQueue.global().async { [weak self] in
            var up = false
            for _ in 0..<75 {
                if let d = try? Data(contentsOf: pageURL), !d.isEmpty { up = true; break }
                if let h = self?.helper, !h.isRunning { break }
                Thread.sleep(forTimeInterval: 0.2)
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                if up { self.web.load(URLRequest(url: pageURL)) }
                else if !self.quitting { self.fail("The Remyy helper did not start. Details are in \(self.dataDir)/launcher.log") }
            }
        }
    }

    func stopStaleHelper() {
        let pidFile = dataDir + "/helper.pid"
        if let s = try? String(contentsOfFile: pidFile, encoding: .utf8),
           let pid = Int32(s.trimmingCharacters(in: .whitespacesAndNewlines)),
           shell("/bin/ps", ["-p", "\(pid)", "-o", "command="]).contains("remyy_server.py") {
            kill(pid, SIGTERM)
            Thread.sleep(forTimeInterval: 0.6)
        }
        try? FileManager.default.removeItem(atPath: pidFile)
    }

    func applicationWillTerminate(_ notification: Notification) {
        quitting = true
        wake.stop()
        helper?.terminate()
        try? FileManager.default.removeItem(atPath: dataDir + "/helper.pid")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // MARK: window
    func buildWindow() {
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.addUserScript(WKUserScript(source: speechShim, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController.add(self, name: "remyySR")
        if iCloudOn {
            config.userContentController.addUserScript(WKUserScript(source: "window.REMYY_KV = true;", injectionTime: .atDocumentStart, forMainFrameOnly: true))
            config.userContentController.add(self, name: "remyyKV")
            let kvs = NSUbiquitousKeyValueStore.default
            NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: kvs, queue: .main) { [weak self] _ in
                if let s = self?.kvString() { self?.web.evaluateJavaScript("window.__remyyKV && window.__remyyKV.changed(\(s))", completionHandler: nil) }
            }
            kvs.synchronize()
        }
        wake.emit = { [weak self] ev in
            guard let self = self, let data = try? JSONSerialization.data(withJSONObject: ev),
                  let json = String(data: data, encoding: .utf8) else { return }
            self.web.evaluateJavaScript("window.__remyySR && window.__remyySR.native(\(json))", completionHandler: nil)
        }
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.uiDelegate = self
        if #available(macOS 13.3, *) { web.isInspectable = true }   // Safari > Develop > Remyy for debugging
        let blue = NSColor(red: 0.16, green: 0.24, blue: 0.46, alpha: 1)
        if #available(macOS 12.0, *) { web.underPageBackgroundColor = blue }

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = blue
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentView = web
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("RemyyMain")      // remembers the window size and position
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: menu
    func buildMenu() {
        let main = NSMenu()
        func add(_ menu: NSMenu, _ title: String, _ action: Selector?, _ key: String,
                 _ mods: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            i.target = target
            menu.addItem(i)
        }
        func submenu(_ title: String) -> NSMenu {
            let holder = NSMenuItem(); main.addItem(holder)
            let m = NSMenu(title: title); holder.submenu = m
            return m
        }
        let app = submenu("Remyy")
        add(app, "About Remyy", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "")
        app.addItem(.separator())
        add(app, "Hide Remyy", #selector(NSApplication.hide(_:)), "h")
        app.addItem(.separator())
        add(app, "Quit Remyy", #selector(NSApplication.terminate(_:)), "q")

        let edit = submenu("Edit")
        add(edit, "Undo", Selector(("undo:")), "z")
        add(edit, "Redo", Selector(("redo:")), "z", [.command, .shift])
        edit.addItem(.separator())
        add(edit, "Cut", #selector(NSText.cut(_:)), "x")
        add(edit, "Copy", #selector(NSText.copy(_:)), "c")
        add(edit, "Paste", #selector(NSText.paste(_:)), "v")
        add(edit, "Select All", #selector(NSText.selectAll(_:)), "a")

        let view = submenu("View")
        add(view, "Reload", #selector(reloadPage), "r", target: self)
        add(view, "Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])

        let win = submenu("Window")
        add(win, "Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")
        add(win, "Zoom", #selector(NSWindow.performZoom(_:)), "")
        NSApp.windowsMenu = win
        NSApp.mainMenu = main
    }

    @objc func reloadPage() {
        if web.url == nil { web.load(URLRequest(url: pageURL)) } else { web.reload() }
    }

    // MARK: web view
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard isLocal(message.frameInfo.request.url),
              let body = message.body as? [String: Any], let cmd = body["cmd"] as? String else { return }
        if message.name == "remyyKV", iCloudOn {
            let kvs = NSUbiquitousKeyValueStore.default
            if cmd == "get" {
                let arg = kvString() ?? "null"
                web.evaluateJavaScript("window.__remyyKV && window.__remyyKV.got(\(arg))", completionHandler: nil)
            } else if cmd == "set", let str = body["data"] as? String, str.utf8.count < 200_000 {
                kvs.set(Data(str.utf8), forKey: kvKey)
                kvs.synchronize()
            }
            return
        }
        guard message.name == "remyySR" else { return }
        if cmd == "start" { wake.start() } else if cmd == "stop" { wake.stop() }
    }

    /// The iCloud memory blob as a JavaScript string literal (nil when there is none).
    func kvString() -> String? {
        guard let d = NSUbiquitousKeyValueStore.default.data(forKey: kvKey), let str = String(data: d, encoding: .utf8),
              let j = try? JSONSerialization.data(withJSONObject: str, options: [.fragmentsAllowed]) else { return nil }
        return String(data: j, encoding: .utf8)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if !enteredFullScreen {                       // start full screen, like the Chrome version
            enteredFullScreen = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let w = self?.window, !w.styleMask.contains(.fullScreen) else { return }
                w.toggleFullScreen(nil)
            }
        }
    }

    func isLocal(_ url: URL?) -> Bool {
        guard let h = url?.host else { return true }
        return h == "localhost" || h == "127.0.0.1"
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.shouldPerformDownload { decisionHandler(.download); return }
        if let u = navigationAction.request.url, let s = u.scheme, s.hasPrefix("http"), !isLocal(u) {
            NSWorkspace.shared.open(u)                // links to other sites open in your normal browser
            decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .download)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = navigationAction.request.url, u.scheme?.hasPrefix("http") == true { NSWorkspace.shared.open(u) }
        return nil
    }

    // microphone and camera: allowed for Remyy's own page only
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(origin.host == "localhost" || origin.host == "127.0.0.1" ? .grant : .deny)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = NSAlert(); a.messageText = "Remyy"; a.informativeText = message; a.runModal(); completionHandler()
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = NSAlert(); a.messageText = "Remyy"; a.informativeText = message
        a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
        completionHandler(a.runModal() == .alertFirstButtonReturn)
    }

    // MARK: downloads (the conversation log export) go to ~/Downloads
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let base = (suggestedFilename as NSString).deletingPathExtension
        let ext = (suggestedFilename as NSString).pathExtension
        var url = dir.appendingPathComponent(suggestedFilename)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        lastDownload = url
        completionHandler(url)
    }

    func downloadDidFinish(_ download: WKDownload) {
        if let u = lastDownload { NSWorkspace.shared.activateFileViewerSelecting([u]) }
    }

    // MARK: helpers
    func shell(_ path: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func fail(_ message: String) {
        quitting = true
        helper?.terminate()
        let a = NSAlert()
        a.messageText = "Remyy"
        a.informativeText = message
        a.runModal()
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
