import SwiftUI
import UIKit

/// Connects the engine, navigation policy, remote and native screens.
final class BrowserViewController: UIViewController {
    let remote = RemoteInput()
    let model = ShellModel()
    private(set) var engine: WebEngine?

    private let policy: NavigationPolicy
    private let home: URL?
    private let session: SessionStore
    private let cursor = CursorView()
    var highlightedFrame: CGRect? { cursor.target }
    private let touch = TouchInjector()
    private lazy var shell = UIHostingController(rootView: ShellView(model: model))

    // Calibrated for the clickpad; adjust here if the cursor feels too fast, slow or jumpy.
    private let cursorSpeed = 1.0
    private let dragThreshold = 60.0

    private static let qualities: [(name: String, scale: Double)] = [("Sharp", 2), ("Balanced", 1.5), ("Fast", 1)]
    private var quality: Int {
        get { UserDefaults.standard.object(forKey: "pictureQuality") as? Int ?? 1 }
        set { UserDefaults.standard.set(newValue, forKey: "pictureQuality") }
    }

    /// Hides Roobet's page around an open game. Off at launch, because it also hides the site's own buttons.
    var showsGameOnly = false { didSet { applyGameOnly() } }

    private var pressTravel = CGPoint.zero
    private var isDragging = false
    private var isHighlightPending = false
    private var noticeTimer: Timer?
    private var saveTimer: Timer?

    init(policy: NavigationPolicy = .init(), session: SessionStore = .init(), home: URL? = NavigationPolicy.home) {
        self.home = home
        self.policy = policy
        self.session = session
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        if case .failed = model.phase { return [shell] }
        return [cursor]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        engine = WebEngine(frame: view.bounds)
        if let engine {
            engine.delegate = self
            applyQuality()
            add(engine.view)
        }
        cursor.position = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        add(cursor)
        addChild(shell)
        shell.view.backgroundColor = .clear
        add(shell.view)
        shell.didMove(toParent: self)

        model.reload = { [weak self] in self?.reload() }
        model.checkConnection = { [weak self] in self?.checkConnection() }
        connectRemote()
        show(.splash)
        start()
    }

    private func add(_ subview: UIView) {
        subview.frame = view.bounds
        subview.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(subview)
    }

    // MARK: Loading

    private func start() {
        guard let engine else {
            show(.failed("This tvOS version does not provide the web engine the app needs."))
            return
        }
        engine.setCookies(session.load()) { [home] in
            if let home { engine.load(home) }
        }
        // Also saved when leaving the app; the timer covers the app being killed.
        saveTimer = .scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.saveSession() }
    }

    private func applyQuality() {
        // Never above the TV's own scale: on an HD TV that would only add work.
        engine?.setRenderScale(min(Self.qualities[quality].scale, UIScreen.main.scale))
    }

    private func applyGameOnly() {
        engine?.evaluate("window.__gameOnly=\(showsGameOnly);0") { _ in }
    }

    func saveSession() {
        guard model.phase == .ready else { return } // never overwrite a saved login with a failed start
        engine?.getCookies { [session] in session.save($0) }
    }

    private func reload() {
        show(.splash)
        guard let engine else { return start() }
        if engine.url == nil { engine.load(NavigationPolicy.home) } else { engine.reload() }
    }

    private func checkConnection() {
        model.checkingConnection = true
        var request = URLRequest(url: NavigationPolicy.home, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpMethod = "HEAD"
        Task {
            defer { model.checkingConnection = false }
            do {
                _ = try await URLSession.shared.data(for: request)
                reload()
            } catch {
                show(.failed("Still no connection: \(error.localizedDescription)"))
            }
        }
    }

    private func show(_ phase: ShellModel.Phase) {
        model.phase = phase
        if case .failed = phase { shell.view.isUserInteractionEnabled = true } else { shell.view.isUserInteractionEnabled = false }
        cursor.isHidden = phase != .ready
        if phase != .ready { touch.cancel() }
        setNeedsFocusUpdate()
    }

    private func notify(_ text: String) {
        model.notice = text
        noticeTimer?.invalidate()
        noticeTimer = .scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in self?.model.notice = nil }
    }

    // MARK: Remote

    private func connectRemote() {
        remote.isActive = { [weak self] in
            guard let self else { return false }
            return self.model.phase == .ready && self.presentedViewController == nil
        }
        remote.onSwipe = { [weak self] in self?.swipe($0) }
        remote.onSelect = { [weak self] in self?.select(down: $0) }
        remote.onScroll = { [weak self] in self?.scroll($0) }
        remote.onMenu = { [weak self] in self?.showMenu() }
        remote.onBack = { [weak self] in
            guard let engine = self?.engine, engine.canGoBack else { return false }
            engine.goBack()
            return true
        }
    }

    private func swipe(_ delta: CGPoint) {
        if touch.isDown && !isDragging {
            // Pressing the clickpad always moves the finger a little; that must stay a click.
            pressTravel.x += delta.x
            pressTravel.y += delta.y
            guard hypot(pressTravel.x, pressTravel.y) > dragThreshold else { return }
            isDragging = true
        }
        let wanted = CGPoint(x: cursor.position.x + delta.x * cursorSpeed, y: cursor.position.y + delta.y * cursorSpeed)
        let bounds = view.bounds.insetBy(dx: 4, dy: 4)
        cursor.position = CGPoint(x: min(max(wanted.x, bounds.minX), bounds.maxX), y: min(max(wanted.y, bounds.minY), bounds.maxY))

        if touch.isDown {
            touch.move(to: view.convert(cursor.position, to: nil))
        } else {
            // Pushing against a screen edge scrolls.
            scrollBy(CGPoint(x: wanted.x - cursor.position.x, y: wanted.y - cursor.position.y), animated: false)
            updateHighlight()
        }
    }

    private func select(down: Bool) {
        guard let engine else { return }
        cursor.isPressed = down
        if down {
            pressTravel = .zero
            isDragging = false
            touch.begin(at: view.convert(cursor.position, to: nil), in: engine.view)
        } else {
            touch.end()
        }
    }

    private func scroll(_ direction: RemoteInput.Direction) {
        let step = CGSize(width: view.bounds.width * 0.5, height: view.bounds.height * 0.6)
        switch direction {
        case .up: scrollBy(CGPoint(x: 0, y: -step.height), animated: true)
        case .down: scrollBy(CGPoint(x: 0, y: step.height), animated: true)
        case .left: scrollBy(CGPoint(x: -step.width, y: 0), animated: true)
        case .right: scrollBy(CGPoint(x: step.width, y: 0), animated: true)
        }
    }

    /// Scrolls the innermost area under the cursor that can still move in that direction.
    private func scrollBy(_ delta: CGPoint, animated: Bool) {
        guard delta != .zero, let web = engine?.view else { return }
        var candidate = web.hitTest(web.convert(cursor.position, from: view), with: nil)
        while let current = candidate {
            if let area = current as? UIScrollView, area.isScrollEnabled {
                let limit = CGPoint(x: max(0, area.contentSize.width - area.bounds.width), y: max(0, area.contentSize.height - area.bounds.height))
                let offset = CGPoint(x: min(max(area.contentOffset.x + delta.x, 0), limit.x), y: min(max(area.contentOffset.y + delta.y, 0), limit.y))
                if offset != area.contentOffset {
                    area.setContentOffset(offset, animated: animated)
                    cursor.target = nil
                    return
                }
            }
            candidate = current.superview
        }
    }

    /// Outlines the clickable element under the cursor. The page cannot look inside game iframes, so none is shown there.
    private func updateHighlight() {
        guard !isHighlightPending else { return }
        isHighlightPending = true
        // At most ten times a second: the page answers on the same thread that runs the game.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.findTarget() }
    }

    private func findTarget() {
        guard let engine else { return }
        let size = view.bounds.size
        let x = cursor.position.x / size.width, y = cursor.position.y / size.height
        let script = """
        (()=>{const e=document.elementFromPoint(\(x)*innerWidth,\(y)*innerHeight)
        ?.closest('a,button,input,textarea,select,label,[role=button],[role=link],[role=tab]');
        if(!e)return null;const r=e.getBoundingClientRect();
        return [r.x/innerWidth,r.y/innerHeight,r.width/innerWidth,r.height/innerHeight]})()
        """
        engine.evaluate(script) { [weak self] result in
            guard let self else { return }
            self.isHighlightPending = false
            let r = (result as? [NSNumber])?.map(\.doubleValue) ?? []
            self.cursor.target = r.count == 4
                ? CGRect(x: r[0] * size.width, y: r[1] * size.height, width: r[2] * size.width, height: r[3] * size.height)
                : nil
        }
    }

    private func showMenu() {
        let menu = UIAlertController(title: "Roobet", message: nil, preferredStyle: .alert)
        menu.addAction(UIAlertAction(title: "Reload Page", style: .default) { [weak self] _ in self?.engine?.reload() })
        menu.addAction(UIAlertAction(title: "Roobet Home", style: .default) { [weak self] _ in self?.engine?.load(NavigationPolicy.home) })
        menu.addAction(UIAlertAction(title: "Picture Quality: \(Self.qualities[quality].name)", style: .default) { [weak self] _ in self?.showQualityMenu() })
        menu.addAction(UIAlertAction(title: "Show Only the Game: \(showsGameOnly ? "On" : "Off")", style: .default) { [weak self] _ in self?.showsGameOnly.toggle() })
        menu.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(menu, animated: true)
        measureFrameRate { [weak menu] in menu?.message = "\($0) frames per second" }
    }

    private func showQualityMenu() {
        let menu = UIAlertController(title: "Picture Quality", message: "Lower quality makes games smoother. The page reloads, so finish your round first.", preferredStyle: .alert)
        for (index, option) in Self.qualities.enumerated() {
            menu.addAction(UIAlertAction(title: option.name + (index == quality ? " ✓" : ""), style: .default) { [weak self] _ in
                guard let self, index != self.quality else { return }
                self.quality = index
                self.applyQuality()
                self.engine?.reload()
            })
        }
        menu.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(menu, animated: true)
    }

    /// Counts the page's drawn frames for one second.
    private func measureFrameRate(_ completion: @escaping (Int) -> Void) {
        engine?.evaluate("window.__frames=0;(()=>{const end=performance.now()+1000,f=()=>{if(performance.now()<end){__frames++;requestAnimationFrame(f)}};requestAnimationFrame(f)})();0") { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                self?.engine?.evaluate("window.__frames") { if let frames = $0 as? Int { completion(frames) } }
            }
        }
    }
}

// MARK: - Engine events

extension BrowserViewController: WebEngineDelegate {
    func engine(_ engine: WebEngine, shouldLoad url: URL, inMainFrame mainFrame: Bool) -> Bool {
        mainFrame ? policy.allowsMainFrame(url) : policy.allowsSubframe(url)
    }

    func engine(_ engine: WebEngine, didBlock url: URL?) {
        notify("Blocked: \(url?.host() ?? "this link") is outside Roobet")
    }

    func engineDidStartLoading(_ engine: WebEngine) { model.isLoading = true }

    func engineDidFinishLoading(_ engine: WebEngine) {
        model.isLoading = false
        cursor.target = nil
        applyGameOnly() // a new page starts without the flag
        show(.ready)
        saveSession()
    }

    func engine(_ engine: WebEngine, didFailWithMessage message: String) {
        model.isLoading = false
        show(.failed(message))
    }

    func engine(_ engine: WebEngine, wantsTextWithTitle title: String, currentValue value: String, secure: Bool, keyboard: UIKeyboardType) {
        let prompt = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        prompt.addTextField {
            $0.text = value
            $0.isSecureTextEntry = secure
            $0.keyboardType = keyboard
            $0.autocapitalizationType = .none
            $0.autocorrectionType = .no
        }
        prompt.addAction(UIAlertAction(title: "Done", style: .default) { [weak prompt] _ in engine.insertText(prompt?.textFields?.first?.text ?? "") })
        prompt.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in engine.cancelTextEntry() })
        present(prompt, orElse: engine.cancelTextEntry)
    }

    func engine(_ engine: WebEngine, showDialog message: String, hasCancel: Bool, completion: @escaping (Bool) -> Void) {
        let dialog = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        dialog.addAction(UIAlertAction(title: "OK", style: .default) { _ in completion(true) })
        if hasCancel { dialog.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completion(false) }) }
        present(dialog, orElse: { completion(false) })
    }

    /// UIKit silently drops a second dialog, and WebKit aborts the app if its completion is never called.
    private func present(_ alert: UIAlertController, orElse decline: () -> Void) {
        guard presentedViewController == nil, viewIfLoaded?.window != nil else { return decline() }
        present(alert, animated: true)
    }
}
