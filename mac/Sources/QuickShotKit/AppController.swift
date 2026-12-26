import AppKit
import AVFoundation
import ServiceManagement

@MainActor
public final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private enum Mode { case ready, capturing, selecting, recording, finishing }

    private var mode = Mode.ready { didSet { updateIcon() } }
    private let hotKeys = HotKeys()
    private let toast = Toast()
    private var statusItem: NSStatusItem?
    private var session: SelectionSession?
    private var recorder: Recorder?
    private var bar: RecordingBar?
    private var barTimer: Timer?
    private var screens: [CGRect] = []
    private var captures = 0
    private var lastFile: URL?
    private var strip: (image: CGImage, id: CGDirectDisplayID, area: Box, scale: CGFloat)?
    private var pins: [PinnedImage] = []
    private var delayTask: Task<Void, Never>?

    private var binding: Int?
    private var sound = Sound.silent
    private var withCursor = true
    private var quitWhenDone = false

    /// The last copied image, kept only while it is still on the clipboard.
    private var pending: (png: Data, change: Int)?

    private var keyName: String { binding.map { Shortcut.choices[$0].name } ?? UI.keyNone }

    // MARK: Application

    public func applicationDidFinishLaunching(_ notification: Notification) {
        UI.current = Preferences.language
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        statusItem = item

        hotKeys.pressed = { [weak self] id in id == HotKeys.pause ? self?.togglePause() : self?.trigger() }
        let preferred = Preferences.hotKey
        _ = [preferred, 1, 2, 3].first(where: bind)
        updateIcon()
        screens = NSScreen.screens.map(\.frame)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        Timer.scheduledTimer(timeInterval: 4, target: self, selector: #selector(housekeeping), userInfo: nil, repeats: true)

        if binding != nil && binding != preferred { toast.show(UI.fallback, UI.fallbackHint + keyName) }
        else if binding == nil { toast.show(UI.ready, UI.keyNone) }
        else if !openedAtLogin {
            let defaults = UserDefaults.standard
            let firstLaunch = !defaults.bool(forKey: "didShowDawnWelcome")
            toast.show(UI.ready, keyName + UI.readyHint, welcome: firstLaunch)
            if firstLaunch { defaults.set(true, forKey: "didShowDawnWelcome") }
        }
    }
    private var openedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == AEEventID(kAEOpenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }
    /// Opening the app again starts a capture, as on Windows.
    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        begin()
        return false
    }
    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard mode == .recording || mode == .finishing else { return .terminateNow }
        quitWhenDone = true
        stop()
        return .terminateLater
    }
    private func updateIcon() {
        let recording = mode == .recording || mode == .finishing
        var image = NSImage(systemSymbolName: recording ? "record.circle.fill" : "camera.viewfinder", accessibilityDescription: "QuickShot")
        // The menu bar ignores contentTintColor for template images.
        if recording { image = image?.withSymbolConfiguration(.init(paletteColors: [.white, .systemRed])) }
        image?.isTemplate = !recording
        statusItem?.button?.image = image
        statusItem?.button?.toolTip = "QuickShot   \(keyName)"
    }
    @objc private func screensChanged() {
        // This also fires when only the Dock or menu bar changes.
        let now = NSScreen.screens.map(\.frame)
        guard now != screens else { return }
        screens = now; strip = nil
        if mode == .selecting { dismiss() } else if mode == .recording { recorder?.interrupt(UI.displaysChanged); stop() }
    }
    @objc private func housekeeping() {
        if let pending, NSPasteboard.general.changeCount != pending.change { self.pending = nil }
        guard mode == .ready, binding != Preferences.hotKey, bind(Preferences.hotKey) else { return }
        toast.show(UI.restored, keyName)
    }
    private func bind(_ index: Int) -> Bool {
        if index == binding { return true }
        guard hotKeys.register(Shortcut.choices[index], id: HotKeys.capture) else { return false }
        binding = index
        updateIcon()
        return true
    }

    private func warn(_ message: String, _ note: String = "", settings: String? = nil) {
        toast.close()
        // A modal alert drops to a level below the overlay, whatever level it is given.
        if mode == .selecting { session?.hide() }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = note
        alert.window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        alert.window.preventsApplicationTerminationWhenModal = false
        if settings != nil { alert.addButton(withTitle: UI.openSettings) }
        alert.addButton(withTitle: UI.close)
        NSApp.activate(ignoringOtherApps: true)
        let answer = alert.runModal()
        if let settings, answer == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(settings)") {
            NSWorkspace.shared.open(url)
        } else if mode == .selecting, NSApp.modalWindow == nil {
            session?.show()
        }
    }

    // MARK: Selecting

    private func trigger() {
        guard NSApp.modalWindow == nil else { return }
        switch mode {
        case .ready: begin()
        case .selecting: dismiss()
        case .recording: stop()
        case .capturing, .finishing: break
        }
    }
    private func begin() {
        guard mode == .ready else { return }
        // The overlay would cover an open dialog and get no input itself.
        if let dialog = NSApp.modalWindow {
            NSApp.activate(ignoringOtherApps: true)
            dialog.makeKeyAndOrderFront(nil)
            return
        }
        guard CGPreflightScreenCaptureAccess() else {
            // The first request shows the system's own dialog.
            let asked = Preferences.askedForScreen
            Preferences.askedForScreen = true
            if !CGRequestScreenCaptureAccess() && asked {
                warn(UI.needScreen, UI.needScreenNote, settings: "Privacy_ScreenCapture")
            }
            return
        }
        mode = .capturing
        captures += 1
        let capture = captures
        toast.close()
        // The capture service can hang. Do not leave the shortcut dead.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard let self, self.mode == .capturing, self.captures == capture else { return }
            self.captures += 1
            self.mode = .ready
            self.warn(UI.noDesktop)
        }
        Task {
            let images = try? await Screenshot.captureDisplays()
            guard captures == capture else { return }
            // Help can open while the screen is being captured.
            if NSApp.modalWindow != nil { mode = .ready; return }
            guard let images, let session = SelectionSession(images: images, sound: sound) else {
                mode = .ready
                warn(UI.noDesktop)
                return
            }
            if let previous = strip {
                mode = .ready
                guard let image = images[previous.id]?.cropping(to: previous.area.cgRect),
                      let joined = ImageTools.stitch(previous.image, image) else {
                    warn(UI.pick("No unique overlap. Page skipped.", "無法對齊，已略過這一頁。", "无法对齐，已跳过这一页。"))
                    scrollPrompt(); return
                }
                strip = (joined,previous.id,previous.area,previous.scale)
                scrollPrompt(); return
            }
            session.perform = { [weak self] command in
                switch command {
                case .ocr: self?.recognize()
                case .pin: self?.pin()
                case .folder: self?.chooseFolderItem()
                case .scroll: self?.scrollStart()
                case .copy: self?.picture(toClipboard: true)
                case .save: self?.picture(toClipboard: false)
                case .record: self?.record()
                case .cancel: self?.dismiss()
                }
            }
            self.session = session
            mode = .selecting
            session.show()
        }
    }
    private func dismiss() {
        delayTask?.cancel(); delayTask = nil
        if let session { sound = session.sound }
        session?.close()
        session = nil
        if mode == .selecting { mode = .ready }
    }

    private func selectedImage(_ s: SelectionSession) -> CGImage? {
        let d = s.current
        guard d.selection.valid else { return nil }
        return Screenshot.compose(d.image, area: d.selection.r, marks: s.marks, scale: d.scale)
    }
    private func pin() {
        guard let session, let image = selectedImage(session) else { return }
        let d = session.current, scale = d.scale, r = d.selection.r, screen = d.screen.frame
        let rect = CGRect(x: screen.minX + CGFloat(r.left)/scale, y: screen.maxY - CGFloat(r.bottom)/scale,
                          width: CGFloat(r.width)/scale, height: CGFloat(r.height)/scale)
        let pin = PinnedImage(image: image, frame: rect)
        pins.append(pin)
        NotificationCenter.default.addObserver(self, selector: #selector(pinClosed(_:)), name: NSWindow.willCloseNotification, object: pin)
        session.remember(); dismiss()
        pin.makeKeyAndOrderFront(nil)
    }
    @objc private func pinClosed(_ event: Notification) {
        if let pin = event.object as? PinnedImage {
            NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: pin)
            pins.removeAll { $0 === pin }
        }
    }
    private func recognize() {
        guard let session, let image = selectedImage(session) else { return }
        let lang = UI.current.tag
        session.busy = true
        Task {
            let value = await Task.detached { try? ImageTools.read(image, language: lang) }.value
            guard self.session === session else { return }
            session.busy = false
            guard let value, !value.isEmpty else { warn(UI.pick("No text found","未辨識到文字","未识别到文字")); return }
            session.hide()
            let result = Entry.ask(UI.pick("OCR · Review text","OCR · 確認辨識文字","OCR · 确认识别文字"), value: value, multiline: true)
            guard self.session === session else { return }
            guard let result else { session.show(); return }
            let board = NSPasteboard.general
            board.clearContents()
            guard board.setString(result, forType: .string) else { warn(UI.clipboardBusy); return }
            pending = nil; session.remember(); dismiss()
            toast.show(UI.copied, UI.pasteHint)
        }
    }
    private func scrollStart() {
        guard let session, session.current.selection.valid else { return }
        guard session.marks.isEmpty else { warn(UI.pick("Remove marks first","請先清除標記","请先清除标记")); return }
        let d = session.current, r = d.selection.r
        guard r.height >= 32, r.width * r.height <= 32_000_000, let first = selectedImage(session) else { warn(UI.areaLimit); return }
        strip = (first,d.id,r,d.scale)
        session.remember(); dismiss(); scrollPrompt()
    }
    private func scrollPrompt() {
        guard let current = strip else { return }
        let alert = NSAlert()
        alert.messageText = "\(current.image.width) × \(current.image.height)"
        alert.informativeText = UI.pick("Scroll half a page down, then press the capture shortcut.","往下捲動半頁後再按擷取快捷鍵。","向下滚动半页后再按截图快捷键。") + " " + keyName
        alert.addButton(withTitle: UI.pick("Continue","繼續","继续"))
        alert.addButton(withTitle: UI.snap)
        alert.addButton(withTitle: UI.pick("Discard","捨棄","丢弃"))
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn: break
        case .alertSecondButtonReturn:
            if let png = Screenshot.png(current.image, scale: current.scale), copyPNG(png) { strip = nil }
        default: strip = nil
        }
    }
    private func picture(toClipboard: Bool) {
        guard mode == .selecting, let session, session.current.selection.valid else { return }
        let display = session.current
        guard let image = Screenshot.compose(display.image, area: display.selection.r, marks: session.marks, scale: display.scale),
              let png = Screenshot.png(image, scale: display.scale) else { warn(UI.noArea); return }
        session.remember()
        if !toClipboard {
            if savePNG(png) { dismiss() }
            return
        }
        _ = copyPNG(png)
    }
    @discardableResult private func copyPNG(_ png: Data) -> Bool {
        // Never fall back to writing a file. Keep the selection on failure.
        let board = NSPasteboard.general
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        if let tiff = NSBitmapImageRep(data: png)?.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        board.clearContents()
        guard board.writeObjects([item]) else { warn(UI.clipboardBusy); return false }
        pending = (png, board.changeCount)
        dismiss()
        toast.show(UI.copied, UI.pasteHint)
        return true
    }
    @discardableResult private func savePNG(_ png: Data) -> Bool {
        do {
            let file = try CaptureFiles.newFile(movie: false)
            try png.write(to: file, options: .withoutOverwriting)
            lastFile = file
            toast.show(UI.saved, file.path)
            return true
        } catch {
            warn(UI.saveFailed, error.localizedDescription)
            return false
        }
    }

    // MARK: Recording

    private func record(afterDelay: Bool = false) {
        guard mode == .selecting, let session, session.current.selection.valid else { return }
        let display = session.current, area = display.selection.r
        sound = session.sound
        if !session.marks.isEmpty {
            session.hide()
            let alert = NSAlert()
            alert.messageText = UI.pick("Clear marks and record without masks?", "清除全部標記並錄影？影片不含遮罩。","清除全部标记并录像？视频不含遮罩。")
            alert.addButton(withTitle: UI.pick("Cancel","取消","取消"))
            alert.addButton(withTitle: UI.record)
            NSApp.activate(ignoringOtherApps: true)
            let answer = alert.runModal()
            guard self.session === session else { return }
            session.show()
            guard answer == .alertSecondButtonReturn else { return }
            session.clearMarks()
        }
        guard RecordingArea.allowed(area) else { warn(UI.areaLimit); return }
        if sound.usesMicrophone, AVCaptureDevice.authorizationStatus(for: .audio) != .authorized {
            dismiss()
            askForMicrophone()
            return
        }
        let file: URL
        do {
            file = try CaptureFiles.newFile(movie: true)
            try CaptureFiles.checkWritable(file.deletingLastPathComponent())
        } catch {
            warn(UI.unwritable, error.localizedDescription)
            if self.session === session { chooseFolderItem() }
            return
        }
        if CaptureFiles.isAlmostFull(file) { warn(UI.diskLow); return }
        if SelectionSession.delay && !afterDelay {
            delayTask?.cancel()
            session.countdown = 3
            delayTask = Task { [weak self, weak session] in
                for n in [2,1,0] {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    guard let session, self?.session === session, session.countdown > 0 else { return }
                    session.countdown = n
                }
                self?.delayTask = nil
                self?.record(afterDelay:true)
            }
            return
        }
        session.remember()
        dismiss()

        let scale = display.scale, frame = display.screen.frame
        let px = { (n: Int) in Int(CGFloat(n) * scale) }
        let corner = RecordingArea.controlOrigin(area, screen: display.box, width: px(Painter.barSize.width),
                                                 height: px(Painter.barSize.height), gap: px(10))
        let origin = CGPoint(x: frame.minX + CGFloat(corner.x) / scale,
                             y: frame.maxY - CGFloat(corner.y) / scale - CGFloat(Painter.barSize.height))
        bar = RecordingBar(origin: origin, pause: { [weak self] in self?.togglePause() }, stop: { [weak self] in self?.stop() })
        var request = Recorder.Request(
            display: display.id, area: RecordingArea.even(area, screenWidth: display.image.width, screenHeight: display.image.height),
            scale: scale, cursor: withCursor, sound: sound, file: file)
        request.clicks = SelectionSession.clicks
        let recorder = Recorder(request)
        self.recorder = recorder
        mode = .recording
        if !hotKeys.register(.pause, id: HotKeys.pause) { toast.show(UI.pauseBusy, UI.pauseHint) }
        let timer = Timer(timeInterval: 0.2, target: self, selector: #selector(updateBar), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        barTimer = timer
        Task { finished(await recorder.run(), file: file) }
    }
    @objc private func updateBar() {
        guard let recorder, let bar else { return }
        let ms = recorder.milliseconds
        let (peak, minutes) = recorder.meter(); bar.meter(peak, minutes)
        if mode == .finishing { bar.state = .saving(ms: ms) }
        else if !recorder.ready { bar.state = .starting }
        else { bar.state = recorder.paused ? .paused(ms: ms) : .running(ms: ms) }
    }
    private func togglePause() {
        guard mode == .recording, let recorder, recorder.ready else { return }
        recorder.paused.toggle()
        updateBar()
    }
    private func stop() {
        guard mode == .recording else { return }
        mode = .finishing
        recorder?.stop()
        updateBar()
    }
    private func finished(_ outcome: Recorder.Outcome, file: URL) {
        barTimer?.invalidate()
        barTimer = nil
        bar?.close()
        bar = nil
        recorder = nil
        hotKeys.unregister(HotKeys.pause)
        mode = .ready
        if quitWhenDone {
            // Never hold up logging out with a dialog.
            NSApp.reply(toApplicationShouldTerminate: true)
            return
        }
        if case .saved = outcome { lastFile = file }
        switch outcome {
        case .canceled: toast.show(UI.canceled, UI.noFrames)
        case .saved(_, let reason?): toast.show(UI.interrupted, "\(reason)\n\(file.path)")
        case .saved(let skipped, _) where skipped > 0: toast.show(UI.lostFrames, "\(UI.skipped)\(skipped)\n\(file.path)")
        case .saved: toast.show(UI.videoSaved, file.path)
        case .failed(let reason, let partial):
            warn(UI.failed, reason + (partial.map { "\n\n\(UI.partial)\n\($0.path)" } ?? ""))
        }
    }
    private func askForMicrophone() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
        } else {
            warn(UI.needMic, UI.needMicNote, settings: "Privacy_Microphone")
        }
    }

    // MARK: Menu

    public func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let ready = mode == .ready
        if mode == .recording {
            add(menu, "\(UI.stopSave)   \(keyName)", #selector(triggerItem))
            add(menu, recorder?.paused == true ? UI.resumeRec : UI.pauseRec, #selector(pauseItem))
        } else {
            add(menu, "\(mode == .selecting ? UI.cancelArea : UI.captureArea)   \(keyName)", #selector(triggerItem),
                enabled: ready || mode == .selecting)
        }
        menu.addItem(.separator())
        if ready, let pending, NSPasteboard.general.changeCount == pending.change {
            add(menu, UI.saveLast, #selector(saveLastItem))
        }
        if strip != nil { add(menu,UI.pick("Discard scroll capture","捨棄長截圖","丢弃长截图"),#selector(discardStrip)) }
        if lastFile != nil {
            add(menu,UI.pick("Open last file","開啟上次檔案","打开上次文件"),#selector(openLast(_:)))
            add(menu,UI.pick("Show in Finder","在 Finder 顯示","在 Finder 显示"),#selector(openLast(_:)),tag:1)
        }
        add(menu, UI.chooseFolder, #selector(chooseFolderItem), enabled: ready)
        add(menu, UI.openPictures, #selector(openFolderItem), tag: 0)
        add(menu, UI.openVideos, #selector(openFolderItem), tag: 1)
        add(menu, UI.showCursor, #selector(cursorItem), enabled: ready, checked: withCursor)
        menu.addItem(.separator())
        submenu(menu, UI.audioMenu + sound.name, UI.audio, sound.rawValue, #selector(soundItem), enabled: ready)
        submenu(menu, UI.keyMenu + keyName, Shortcut.choices.map(\.name), Preferences.hotKey, #selector(keyItem), enabled: ready)
        submenu(menu, "\(UI.language)  ·  \(UI.current.name)", Language.allCases.map(\.name), UI.current.rawValue,
                #selector(languageItem), enabled: ready)
        add(menu, UI.login, #selector(loginItem), checked: SMAppService.mainApp.status == .enabled)
        menu.addItem(.separator())
        add(menu, UI.help, #selector(helpItem))
        add(menu, UI.exit, #selector(quitItem))
    }
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, tag: Int = 0, enabled: Bool = true, checked: Bool = false) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.tag = tag
        item.isEnabled = enabled
        item.state = checked ? .on : .off
        menu.addItem(item)
    }
    private func submenu(_ menu: NSMenu, _ title: String, _ names: [String], _ selected: Int, _ action: Selector, enabled: Bool) {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let list = NSMenu()
        list.autoenablesItems = false
        for (i, name) in names.enumerated() { add(list, name, action, tag: i, checked: i == selected) }
        parent.submenu = list
        parent.isEnabled = enabled
        menu.addItem(parent)
    }

    // Let the menu close before the screen is captured.
    @objc private func triggerItem() { DispatchQueue.main.async { self.trigger() } }
    @objc private func pauseItem() { togglePause() }
    @objc private func saveLastItem() {
        guard mode == .ready, let shot = pending else { return }
        if NSPasteboard.general.changeCount != shot.change || savePNG(shot.png) { pending = nil }
    }
    @objc private func discardStrip() { strip = nil }
    @objc private func openLast(_ item: NSMenuItem) {
        guard let file = lastFile else { return }
        if item.tag == 1 { NSWorkspace.shared.activateFileViewerSelecting([file]) }
        else { NSWorkspace.shared.open(file) }
    }
    @objc private func chooseFolderItem() {
        guard mode == .ready || mode == .selecting else { return }
        session?.hide()
        defer { session?.show() }
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.canCreateDirectories = true
        picker.message = UI.chooseFolder
        picker.prompt = UI.choose
        picker.preventsApplicationTerminationWhenModal = false
        NSApp.activate(ignoringOtherApps: true)
        guard picker.runModal() == .OK, let folder = picker.url else { return }
        do {
            try CaptureFiles.checkWritable(folder)
            Preferences.folder = folder
            toast.show(UI.chooseFolder, folder.path)
        } catch { warn(UI.unwritable, "\(folder.path)\n\(error.localizedDescription)") }
    }
    @objc private func openFolderItem(_ item: NSMenuItem) {
        guard let folder = try? CaptureFiles.folder(movie: item.tag == 1), NSWorkspace.shared.open(folder) else {
            warn(UI.folderError)
            return
        }
    }
    @objc private func cursorItem() { withCursor.toggle() }
    @objc private func soundItem(_ item: NSMenuItem) {
        guard mode == .ready, let choice = Sound(rawValue: item.tag) else { return }
        sound = choice
        toast.show(UI.audioChanged, sound.name)
        if sound.usesMicrophone, AVCaptureDevice.authorizationStatus(for: .audio) != .authorized { askForMicrophone() }
    }
    @objc private func keyItem(_ item: NSMenuItem) {
        guard mode == .ready else { return }
        guard bind(item.tag) else { warn(UI.keyBusy + keyName); return }
        Preferences.hotKey = item.tag
        toast.show(UI.keyChanged, keyName)
    }
    @objc private func languageItem(_ item: NSMenuItem) {
        guard mode == .ready, let language = Language(rawValue: item.tag) else { return }
        UI.current = language
        Preferences.language = language
        toast.show(UI.language, language.name)
    }
    @objc private func loginItem() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch { warn(UI.loginFailed, error.localizedDescription) }
    }
    @objc private func helpItem() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let alert = NSAlert()
        alert.messageText = "QuickShot \(version)"
        alert.informativeText = "\(UI.helpTitle)\n\n\(keyName)\(UI.helpText)"
        alert.addButton(withTitle: UI.close)
        alert.window.preventsApplicationTerminationWhenModal = false
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
    @objc private func quitItem() { NSApp.terminate(nil) }
}

