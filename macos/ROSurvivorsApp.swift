import AppKit
import ApplicationServices
import Vision
import WebKit

private let gameURL = URL(string: "https://ro-survivors.com/")!

final class GameWindow: NSWindowController, WKNavigationDelegate, WKUIDelegate {
    private let webView: WKWebView
    private let status = NSTextField(labelWithString: "正在载入游戏…")
    private let visionButton = NSButton(title: "视觉观察：关", target: nil, action: nil)
    private let sampleLabel = NSPopUpButton(frame: .zero, pullsDown: false)
    private let saveButton = NSButton(title: "存样本", target: nil, action: nil)
    private let stepButton = NSButton(title: "测试取消", target: nil, action: nil)
    private let runButton = NSButton(title: "刷原野 1 局", target: nil, action: nil)
    private let accessButton = NSButton(title: "权限", target: nil, action: nil)
    private var timer: Timer?
    private var observing = false
    private var pending = false
    private var runActive = false
    private var lastAction = ""
    private var actionAt = Date.distantPast
    private var enteredBattle = false
    private var resultSaved = false
    private var pickerSince: Date?
    private var heldKey: CGKeyCode?
    private var releaseWork: DispatchWorkItem?
    private var movementStep = 0
    private var lastPosition: String?
    private var stationaryFrames = 0

    private func releaseMovement() {
        releaseWork?.cancel()
        releaseWork = nil
        if let key = heldKey {
            sendKey(key, down: false)
        }
        heldKey = nil
    }

    private func moveFromFrame(_ observations: [TextObservation]) {
        guard let window, window.isVisible, !window.isMiniaturized else {
            stopRun("移动需要游戏窗口保持显示")
            return
        }
        // Coordinates are read from rendered text, never game objects.
        let position = VisualPosition.read(observations)
        guard let position else { releaseMovement(); return }
        if position == lastPosition { stationaryFrames += 1 } else { stationaryFrames = 0 }
        lastPosition = position
        if stationaryFrames >= 6 { stopRun("连续画面未确认移动，请检查输入") ; return }
        guard heldKey == nil else { return }
        // Initial patrol baseline; enemy avoidance requires a separate visual detector.
        let keys: [CGKeyCode] = [2, 1, 0, 13] // D S A W
        let key = keys[(movementStep / 8) % keys.count]
        movementStep += 1
        window.makeFirstResponder(webView)
        heldKey = key
        sendKey(key, down: true)
        let work = DispatchWorkItem { [weak self] in self?.releaseMovement() }
        releaseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65, execute: work)
    }

    init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        webView = WKWebView(frame: .zero, configuration: configuration)

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 650),
                              styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = "RO Survivors 视觉助手"
        window.center()
        window.minSize = NSSize(width: 920, height: 650)
        window.maxSize = window.minSize
        super.init(window: window)


        webView.navigationDelegate = self
        webView.uiDelegate = self
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        webView.translatesAutoresizingMaskIntoConstraints = false
        let reload = NSButton(title: "刷新", target: self, action: #selector(reloadPage))
        reload.translatesAutoresizingMaskIntoConstraints = false
        visionButton.target = self
        visionButton.action = #selector(toggleObservation)
        visionButton.translatesAutoresizingMaskIntoConstraints = false
        sampleLabel.addItems(withTitles: ["标题", "大厅", "战斗", "选卡", "结算", "菜单"])
        sampleLabel.translatesAutoresizingMaskIntoConstraints = false
        saveButton.target = self
        saveButton.action = #selector(saveSample)
        saveButton.translatesAutoresizingMaskIntoConstraints = false
        stepButton.target = self
        stepButton.action = #selector(testVisualClick)
        stepButton.translatesAutoresizingMaskIntoConstraints = false
        runButton.target = self
        runButton.action = #selector(toggleRun)
        runButton.translatesAutoresizingMaskIntoConstraints = false
        accessButton.target = self
        accessButton.action = #selector(openAccessibilitySettings)
        accessButton.translatesAutoresizingMaskIntoConstraints = false
        status.translatesAutoresizingMaskIntoConstraints = false
        status.lineBreakMode = .byTruncatingMiddle
        container.addSubview(webView)
        container.addSubview(status)
        container.addSubview(visionButton)
        container.addSubview(sampleLabel)
        container.addSubview(saveButton)
        container.addSubview(stepButton)
        container.addSubview(runButton)
        container.addSubview(accessButton)
        container.addSubview(reload)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: container.topAnchor),
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: status.topAnchor, constant: -8),
            status.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            status.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -9),
            status.trailingAnchor.constraint(equalTo: visionButton.leadingAnchor, constant: -10),
            visionButton.trailingAnchor.constraint(equalTo: sampleLabel.leadingAnchor, constant: -6),
            visionButton.centerYAnchor.constraint(equalTo: status.centerYAnchor),
            sampleLabel.widthAnchor.constraint(equalToConstant: 76),
            sampleLabel.trailingAnchor.constraint(equalTo: saveButton.leadingAnchor, constant: -5),
            sampleLabel.centerYAnchor.constraint(equalTo: status.centerYAnchor),
            saveButton.trailingAnchor.constraint(equalTo: stepButton.leadingAnchor, constant: -5),
            saveButton.centerYAnchor.constraint(equalTo: status.centerYAnchor),
            stepButton.trailingAnchor.constraint(equalTo: runButton.leadingAnchor, constant: -5),
            stepButton.centerYAnchor.constraint(equalTo: status.centerYAnchor),
            runButton.trailingAnchor.constraint(equalTo: accessButton.leadingAnchor, constant: -5),
            runButton.centerYAnchor.constraint(equalTo: status.centerYAnchor),
            accessButton.trailingAnchor.constraint(equalTo: reload.leadingAnchor, constant: -5),
            accessButton.centerYAnchor.constraint(equalTo: status.centerYAnchor),
            reload.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            reload.centerYAnchor.constraint(equalTo: status.centerYAnchor),
        ])
        window.contentView = container
        webView.load(URLRequest(url: gameURL))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    @objc private func reloadPage() { webView.reload() }

    @objc private func openAccessibilitySettings() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        status.stringValue = "请在辅助使用中开启 RO Survivors 视觉助手，然后回到本窗口"
    }

    @objc private func toggleRun() {
        if runActive { stopRun("用户暂停") ; return }
        runActive = true
        movementStep = 0
        lastPosition = nil
        stationaryFrames = 0
        enteredBattle = false
        resultSaved = false
        lastAction = ""
        actionAt = Date()
        pickerSince = nil
        runButton.title = "停止刷关"
        if !observing { toggleObservation() }
        status.stringValue = "准备刷普隆德拉原野 · 最多 1 局"
    }

    private func stopRun(_ reason: String) {
        runActive = false
        releaseMovement()
        runButton.title = "刷原野 1 局"
        status.stringValue = "已停止：\(reason)"
    }

    private func act(_ name: String, observations: [TextObservation], match: (String) -> Bool) {
        guard runActive else { return }
        if lastAction == name {
            if Date().timeIntervalSince(actionAt) > 12 { stopRun("\(name) 后画面未变化") }
            return
        }
        guard let target = observations.first(where: { $0.confidence >= 0.25 && match($0.text) }) else {
            stopRun("无法定位 \(name)，等待手动处理")
            return
        }
        if clickVisual(target) { lastAction = name; actionAt = Date(); status.stringValue = "已点击 \(name)，等待画面确认" }
        else { stopRun("无法发送 \(name)") }
    }

    private func advanceRun(scene: VisualScene, observations: [TextObservation]) {
        guard runActive else { return }
        let all = observations.map(\.text).joined(separator: " ")
        if scene != .battle { releaseMovement() }
        switch scene {
        case .lobby:
            if enteredBattle { stopRun("本局已返回大厅") ; return }
            if all.contains("選擇大廳") && all.contains("單人大廳") {
                act("單人大廳", observations: observations) { $0.contains("單人大廳") }
            } else { act("與隊長交談", observations: observations) { $0.contains("與隊長交談") } }
        case .menu:
            if all.contains("前往野外") {
                act("前往野外", observations: observations) { $0.contains("前往野外") }
            } else if all.contains("普隆德拉原野") && all.contains("可挑戰") && all.contains("出發") {
                act("出發", observations: observations) { $0 == "出發" }
            } else { stopRun("副本未确认可挑战或画面不明确") }
        case .battle:
            moveFromFrame(observations)
            enteredBattle = true
            lastAction = ""
            pickerSince = nil
        case .picker:
            enteredBattle = true
            if pickerSince == nil { pickerSince = Date() }
            if let choice = MageCardPolicy.choose(observations) {
                act("选卡 \(choice)", observations: observations) { $0.contains(choice) }
            } else if let pickerSince, Date().timeIntervalSince(pickerSince) > 8 {
                stopRun("选卡不在已验证名单内")
            }
        case .result:
            guard enteredBattle else { stopRun("未记录本局开始") ; return }
            if all.contains("正在分配") || all.contains("分配戰利品") { return }
            if !resultSaved {
                guard saveResult(observations) else { return }
                resultSaved = true
            }
            if runActive { stopRun("单局结算已保存") }
        case .paused:
            stopRun("游戏已暂停")
        case .title, .unknown:
            if Date().timeIntervalSince(actionAt) > 12 { stopRun("请手动进入角色大厅") }
        }
    }

    private func saveResult(_ observations: [TextObservation]) -> Bool {
        let directory = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("visual-samples", isDirectory: true)
        let name = "run-\(Int(Date().timeIntervalSince1970 * 1000)).json"
        let record = RunRecord(stage: "普隆德拉原野", date: ISO8601DateFormatter().string(from: Date()),
                               resultText: observations.map(\.text))
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(record).write(to: directory.appendingPathComponent(name), options: .atomic)
            return true
        } catch {
            stopRun("结算记录保存失败：\(error.localizedDescription)")
            return false
        }
    }

    private func sendKey(_ key: CGKeyCode, down: Bool) {
        guard let window else { return }
        let chars: [CGKeyCode: String] = [2: "d", 1: "s", 0: "a", 13: "w"]
        guard let event = NSEvent.keyEvent(with: down ? .keyDown : .keyUp,
            location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: chars[key] ?? "",
            charactersIgnoringModifiers: chars[key] ?? "", isARepeat: false, keyCode: key) else { return }
        if down { webView.keyDown(with: event) } else { webView.keyUp(with: event) }
    }

    private func clickVisual(_ observation: TextObservation) -> Bool {
        guard let window, window.isVisible, !window.isMiniaturized else { return false }
        let y = observation.y + observation.height / 2
        let point = CGPoint(x: (observation.x + observation.width / 2) * webView.bounds.width,
                            y: (webView.isFlipped ? 1 - y : y) * webView.bounds.height)
        let location = webView.convert(point, to: nil)
        window.makeFirstResponder(webView)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: location,
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) else { return false }
            if type == .leftMouseDown { webView.mouseDown(with: event) }
            else { webView.mouseUp(with: event) }
        }
        return true
    }

    @objc private func testVisualClick() {
        webView.takeSnapshot(with: nil) { [weak self] image, _ in
            guard let self, let image,
                  let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            let observations = VisualOCR.inspect(cgImage)
            guard VisualScene.classify(observations) == .menu,
                  observations.contains(where: { $0.text.contains("前往野外") }),
                  let cancel = observations.first(where: { $0.text == "取消" }) else {
                self.status.stringValue = "测试仅在难度确认页可用"
                return
            }
            if self.clickVisual(cancel) { self.status.stringValue = "已发送取消点击，等待页面变化" }
        }
    }

    @objc private func saveSample() {
        let groundTruth = ["title", "lobby", "battle", "picker", "result", "menu"][sampleLabel.indexOfSelectedItem]
        webView.takeSnapshot(with: nil) { [weak self] image, error in
            guard let self, let image,
                  let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let png = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:]) else {
                self?.status.stringValue = "样本保存失败：\(error?.localizedDescription ?? "没有截图")"
                return
            }
            let observations = VisualOCR.inspect(cgImage)
            let prediction = VisualScene.classify(observations)
            let directory = URL(fileURLWithPath: Bundle.main.bundleURL.deletingLastPathComponent().path)
                .appendingPathComponent("visual-samples", isDirectory: true)
            let filename = "\(groundTruth)-\(Int(Date().timeIntervalSince1970 * 1000))"
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try png.write(to: directory.appendingPathComponent(filename + ".png"))
                let metadata = SampleRecord(label: groundTruth, predicted: prediction.rawValue,
                                            timestamp: ISO8601DateFormatter().string(from: Date()),
                                            pixels: [cgImage.width, cgImage.height], observations: observations)
                try JSONEncoder().encode(metadata).write(to: directory.appendingPathComponent(filename + ".json"))
                self.status.stringValue = "已存 \(groundTruth) 样本 · 识别 \(prediction.rawValue) · \(observations.count) 处文字"
            } catch { self.status.stringValue = "样本保存失败：\(error.localizedDescription)" }
        }
    }

    @objc private func toggleObservation() {
        observing.toggle()
        visionButton.title = observing ? "视觉观察：开" : "视觉观察：关"
        timer?.invalidate()
        timer = nil
        if observing {
            timer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { [weak self] _ in self?.inspectFrame() }
            inspectFrame()
        } else {
            if runActive { stopRun("视觉观察已暂停") }
            else { status.stringValue = "视觉观察已暂停" }
        }
    }

    private func inspectFrame() {
        guard observing, !pending, webView.url?.host == gameURL.host else { return }
        pending = true
        webView.takeSnapshot(with: nil) { [weak self] image, error in
            guard let self else { return }
            guard self.observing, let image,
                  let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                self.pending = false
                self.status.stringValue = "截图失败：\(error?.localizedDescription ?? "无画面")"
                return
            }
            DispatchQueue.global(qos: .utility).async {
                let observations = VisualOCR.inspect(cgImage)
                let scene = VisualScene.classify(observations)
                DispatchQueue.main.async {
                    self.pending = false
                    guard self.observing else { return }
                    if self.runActive || !self.status.stringValue.hasPrefix("已停止") {
                        self.status.stringValue = "视觉：\(scene.rawValue) · 文字 \(observations.count) 处 · 自动操作\(self.runActive ? "中" : "关闭")"
                    }
                    self.advanceRun(scene: scene, observations: observations)
                }
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        status.stringValue = "网页已载入 · 点击视觉观察开始截图识别"
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        status.stringValue = "载入失败：\(error.localizedDescription)"
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.cancel); return }
        // Keep authentication and game navigation in the same persistent WebKit session.
        if url.scheme == "https" || url.scheme == "http" {
            decisionHandler(.allow)
        } else {
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url { webView.load(URLRequest(url: url)) }
        return nil
    }
}

private struct SampleRecord: Encodable {
    let label: String
    let predicted: String
    let timestamp: String
    let pixels: [Int]
    let observations: [TextObservation]
}

private struct RunRecord: Encodable {
    let stage: String
    let date: String
    let resultText: [String]
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var gameWindow: GameWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        gameWindow = GameWindow()
        gameWindow?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct ROSurvivorsMain {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
