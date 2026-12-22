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
        else if !openedAtLogin { toast.show(UI.ready, keyName + UI.readyHint) }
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
        screens = now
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
            session.perform = { [weak self] command in
                switch command {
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
        session?.close()
        session = nil
        if mode == .selecting { mode = .ready }
    }

    private func picture(toClipboard: Bool) {
        guard mode == .selecting, let session, session.current.selection.valid else { return }
        let display = session.current
        guard let image = Screenshot.compose(display.image, area: display.selection.r, marks: session.marks, scale: display.scale),
              let png = Screenshot.png(image, scale: display.scale) else { warn(UI.noArea); return }
        if !toClipboard {
            if savePNG(png) { dismiss() }
            return
        }
        // Never fall back to writing a file. Keep the selection on failure.
        let board = NSPasteboard.general
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        if let tiff = NSBitmapImageRep(data: png)?.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        board.clearContents()
        guard board.writeObjects([item]) else { warn(UI.clipboardBusy); return }
        pending = (png, board.changeCount)
        dismiss()
        toast.show(UI.copied, UI.pasteHint)
    }
    @discardableResult private func savePNG(_ png: Data) -> Bool {
        do {
            let file = try CaptureFiles.newFile(movie: false)
            try png.write(to: file, options: .withoutOverwriting)
            toast.show(UI.saved, file.path)
            return true
        } catch {
            warn(UI.saveFailed, error.localizedDescription)
            return false
        }
    }

    // MARK: Recording

    private func record() {
        guard mode == .selecting, let session, session.current.selection.valid else { return }
        let display = session.current, area = display.selection.r
        if !session.marks.isEmpty { warn(UI.marksWarning); return }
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
        } catch { warn(UI.initFailed, error.localizedDescription); return }
        if CaptureFiles.isAlmostFull(file) { warn(UI.diskLow); return }
        dismiss()

        let scale = display.scale, frame = display.screen.frame
        let px = { (n: Int) in Int(CGFloat(n) * scale) }
        let corner = RecordingArea.controlOrigin(area, screen: display.box, width: px(Painter.barSize.width),
                                                 height: px(Painter.barSize.height), gap: px(10))
        let origin = CGPoint(x: frame.minX + CGFloat(corner.x) / scale,
                             y: frame.maxY - CGFloat(corner.y) / scale - CGFloat(Painter.barSize.height))
        bar = RecordingBar(origin: origin, pause: { [weak self] in self?.togglePause() }, stop: { [weak self] in self?.stop() })
        let recorder = Recorder(.init(
            display: display.id, area: RecordingArea.even(area, screenWidth: display.image.width, screenHeight: display.image.height),
            scale: scale, cursor: withCursor, sound: sound, file: file))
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
    @objc private func chooseFolderItem() {
        guard mode == .ready else { return }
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
