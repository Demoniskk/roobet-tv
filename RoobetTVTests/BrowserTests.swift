import XCTest
@testable import RoobetTV

/// Runs the real engine in the simulator with the app's own window and view controller.
@MainActor
final class BrowserTests: XCTestCase {
    private var window: RemoteWindow!
    private var browser: BrowserViewController!
    private var engine: WebEngine { browser.engine! }

    private func launch(_ policy: NavigationPolicy = .init(), home: URL? = nil) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        browser = BrowserViewController(policy: policy, session: SessionStore(service: "RoobetTV.tests"), home: home)
        window = RemoteWindow(windowScene: scene)
        window.remote = browser.remote
        window.rootViewController = browser
        window.makeKeyAndVisible()
        _ = try XCTUnwrap(browser.engine, "WebKit did not load")
    }

    override func tearDown() async throws { window?.isHidden = true }

    private func js(_ script: String) async -> Any? {
        await withCheckedContinuation { done in engine.evaluate(script) { done.resume(returning: $0) } }
    }

    private func wait(_ what: String, seconds: Double = 15, until condition: () async -> Bool) async throws {
        let end = Date(timeIntervalSinceNow: seconds)
        while Date() < end {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(200))
        }
        snapshot("timeout-\(what)")
        XCTFail("Timed out: \(what)")
    }

    private func snapshot(_ name: String) {
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func page(_ body: String) async throws {
        engine.loadHTML("<!doctype html><meta name=viewport content='width=device-width'><body style='margin:0;background:#fff'><script>window.log=[]</script>\(body)",
                        baseURL: NavigationPolicy.home)
        try await wait("test page") { await js("document.readyState=='complete' && !!window.log") as? Bool == true && browser.model.phase == .ready }
        try await Task.sleep(for: .seconds(1)) // first frame on screen
    }

    /// Moves the cursor from the centre by swiping and presses Select, through the app's remote handlers.
    private func click(x: Double, y: Double) async throws {
        browser.remote.onSwipe(CGPoint(x: -5000, y: -5000))
        browser.remote.onSwipe(CGPoint(x: x - 4, y: y - 4))
        browser.remote.onSelect(true)
        try await Task.sleep(for: .milliseconds(80))
        browser.remote.onSelect(false)
        try await Task.sleep(for: .milliseconds(600))
    }

    /// One press must be exactly one click: a doubled click could place a bet twice.
    private let oneClick = "pointerdowntrue touchstarttrue pointeruptrue touchendtrue mousedowntrue clicktrue"
    private let canvas = "<canvas id=c style='width:100vw;height:100vh;display:block;background:#080'></canvas>"
    private let report = "for(const t of ['pointerdown','pointerup','touchstart','touchend','mousedown','click'])c.addEventListener(t,e=>send(t+e.isTrusted))"

    func testClickReachesPage() async throws {
        try launch()
        try await page("\(canvas)<script>const send=m=>log.push(m);\(report)</script>")
        try await click(x: 900, y: 500)
        let log = await js("log.join(' ')") as? String
        XCTAssertEqual(log, oneClick)
    }

    /// Third-party games run in cross-origin frames and draw on a canvas.
    func testClickReachesCrossOriginGameFrame() async throws {
        try launch()
        try await page("""
        <script>onmessage=e=>log.push(e.data)</script>
        <iframe sandbox="allow-scripts" style="position:fixed;left:0;top:0;width:100vw;height:100vh;border:0" srcdoc="<!doctype html><body style='margin:0'>\(canvas)<script>const send=m=>parent.postMessage(m,'*');\(report)</script>"></iframe>
        """)
        try await click(x: 900, y: 500)
        let log = await js("log.join(' ')") as? String
        XCTAssertEqual(log, oneClick)
    }

    /// Slot sound: Web Audio in a third-party frame, started by a press. Cannot prove it is audible, only that it runs.
    func testSlotSoundRunsInPlaybackCategory() async throws {
        try launch()
        try await page("""
        <script>onmessage=e=>log.push(e.data)</script>
        <iframe sandbox="allow-scripts" style="position:fixed;left:0;top:0;width:100vw;height:100vh;border:0" srcdoc="<!doctype html><body style='margin:0'>\(canvas)<script>
        const a=new AudioContext(),o=a.createOscillator(),n=a.createAnalyser();o.connect(n);n.connect(a.destination);o.start();
        c.addEventListener('click',()=>{a.resume();setTimeout(()=>{const d=new Float32Array(n.fftSize);n.getFloatTimeDomainData(d);
        parent.postMessage(a.state+' moving:'+(a.currentTime>0.3)+' signal:'+d.some(v=>Math.abs(v)>0.1),'*')},1500)})</script>"></iframe>
        """)
        let type = await js("navigator.audioSession.type") as? String
        XCTAssertEqual(type, "playback")
        try await click(x: 900, y: 500)
        try await wait("sound report") { await js("log.length") as? Int ?? 0 > 0 }
        let log = await js("log.join()") as? String
        XCTAssertEqual(log, "running moving:true signal:true")
    }

    func testTextEntryReplacesFieldValue() async throws {
        try launch()
        try await page("<input id=a placeholder='Email' value='old' style='position:fixed;left:0;top:0;width:100vw;height:50vh'><script>a.oninput=()=>log.push('input')</script>")
        try await click(x: 900, y: 200)
        try await wait("text prompt") { browser.presentedViewController is UIAlertController }
        guard let prompt = browser.presentedViewController as? UIAlertController else { return }
        XCTAssertEqual(prompt.title, "Email")
        XCTAssertEqual(prompt.textFields?.first?.text, "old")
        prompt.dismiss(animated: false)
        try await Task.sleep(for: .seconds(1))
        engine.insertText("me@example.com")
        try await wait("typed text") { await js("a.value") as? String == "me@example.com" }
        let log = await js("log.length") as? Int ?? 0
        XCTAssertGreaterThan(log, 0, "the page must receive input events")
    }

    func testExternalNavigationAndPopupsAreBlocked() async throws {
        try launch()
        for script in ["location.href='https://example.com/'", "window.open('https://example.com/')",
                       "{const a=document.createElement('a');a.href='https://example.com/';a.target='_blank';document.body.append(a);a.click()}",
                       "location.href='itms-apps://apple.com'"] {
            try await page("<p>start</p>")
            browser.model.notice = nil
            _ = await js(script + ";0")
            try await wait("notice for \(script)") { browser.model.notice != nil }
            XCTAssertEqual(engine.url?.host(), "roobet.com", script)
        }
    }

    /// wikipedia.org redirects to www.wikipedia.org, which this policy does not list.
    func testServerRedirectToUnlistedHostIsBlocked() async throws {
        try launch(NavigationPolicy(allowedHosts: ["wikipedia.org"]))
        engine.load(URL(string: "https://wikipedia.org/")!)
        try await wait("redirect block", seconds: 30) { browser.model.notice?.contains("www.wikipedia.org") == true }
        XCTAssertNotEqual(engine.url?.host(), "www.wikipedia.org")
    }

    func testPictureQualityKeepsLayoutAndClickPosition() async throws {
        try launch()
        for scale in [2.0, 1.5, 1.0] {
            engine.setRenderScale(scale)
            try await page("\(canvas)<script>c.onclick=e=>log.push(Math.round(e.clientX)+','+Math.round(e.clientY))</script>")
            let seen = await js("devicePixelRatio+' '+innerWidth") as? String
            XCTAssertEqual(seen, "\(scale == 1.5 ? "1.5" : String(Int(scale))) 1280")
            try await click(x: 900, y: 600)
            let position = await js("log.join()") as? String
            XCTAssertEqual(position, "600,400", "scale \(scale)")
        }
    }

    func testMenuShowsFrameRate() async throws {
        try launch()
        try await page("<p>menu</p>")
        browser.remote.onMenu()
        try await wait("frame rate") { (browser.presentedViewController as? UIAlertController)?.message?.hasSuffix("frames per second") == true }
        print("FPS LOG:", (browser.presentedViewController as? UIAlertController)?.message ?? "nil")
        snapshot("menu")
    }

    func testDecorationsPauseOnlyWhileAGameIsOpen() async throws {
        try launch()
        try await page("""
        <style>@keyframes k{to{opacity:.5}}</style><p id=loop style="animation:k 1s infinite">x</p><p id=once style="animation:k 60s">x</p>
        <iframe id=f srcdoc="game" style="width:90vw;height:80vh"></iframe>
        """)
        let states = "[loop,once].map(e=>e.getAnimations()[0].playState).join()"
        try await wait("pause") { await js(states) as? String == "paused,running" }
        _ = await js("f.remove()")
        try await wait("resume") { await js(states) as? String == "running,running" }
    }

    func testShowOnlyTheGame() async throws {
        try launch()
        browser.showsGameOnly = true
        try await page("""
        <meta http-equiv="Content-Security-Policy" content="style-src-elem 'none'">
        <p id=site>x</p><div id=dialog role=dialog><b id=inner>x</b></div><iframe id=f srcdoc="game" style="width:90vw;height:80vh"></iframe>
        """)
        let states = "[site,f,inner].map(e=>getComputedStyle(e).visibility).join()"
        try await wait("page hidden") { await js(states) as? String == "hidden,visible,visible" }
        browser.showsGameOnly = false
        try await wait("page back") { await js(states) as? String == "visible,visible,visible" }
        browser.showsGameOnly = true
        try await wait("hidden again") { await js(states) as? String == "hidden,visible,visible" }
        _ = await js("f.remove()")
        try await wait("page back after leaving the game") { await js("getComputedStyle(site).visibility") as? String == "visible" }
    }

    func testHighlightFollowsCursor() async throws {
        try launch()
        try await page("<button style='position:fixed;left:200px;top:100px;width:200px;height:100px'>x</button>")
        browser.remote.onSwipe(CGPoint(x: -5000, y: -5000))
        browser.remote.onSwipe(CGPoint(x: 446, y: 221))
        try await wait("outline") { browser.highlightedFrame == CGRect(x: 300, y: 150, width: 300, height: 150) }
        browser.remote.onSwipe(CGPoint(x: 900, y: 500))
        try await wait("no outline") { browser.highlightedFrame == nil }
    }

    func testScrolling() async throws {
        try launch()
        try await page("<div style='height:5000px'>x</div>")
        browser.remote.onScroll(.down)
        try await wait("scroll") { (await js("scrollY") as? Double ?? 0) > 100 }
    }

    func testCookiesReachEngineAndSurviveReload() async throws {
        try launch()
        let cookie = HTTPCookie(properties: [.name: "probe", .value: "1", .domain: "roobet.com", .path: "/", .secure: "TRUE", .expires: Date(timeIntervalSinceNow: 3600)])!
        await withCheckedContinuation { done in engine.setCookies([cookie]) { done.resume() } }
        try await page("<p>cookies</p>")
        engine.reload()
        try await Task.sleep(for: .seconds(2))
        let names = await withCheckedContinuation { done in engine.getCookies { done.resume(returning: $0.map(\.name)) } }
        XCTAssertTrue(names.contains("probe"))
    }

    /// Information for the report: the live site, and what this WebKit supports.
    func testLiveSite() async throws {
        try launch(home: NavigationPolicy.home)
        try await wait("roobet.com", seconds: 60) { browser.model.phase != .splash }
        try await Task.sleep(for: .seconds(12))
        snapshot("roobet-live")
        let facts = await js("""
        JSON.stringify({url:location.href,title:document.title,ua:navigator.userAgent,width:innerWidth,layout:document.documentElement.clientWidth,content:document.documentElement.scrollWidth,text:document.body?.innerText.slice(0,300),
        mse:'MediaSource' in window,mmse:'ManagedMediaSource' in window,rtc:'RTCPeerConnection' in window,touch:'ontouchstart' in window,
        webgl:!!document.createElement('canvas').getContext('webgl2'),wasm:typeof WebAssembly,storage:(()=>{try{localStorage.x=1;return localStorage.x}catch(e){return String(e)}})()})
        """)
        print("LIVE FACTS:", facts ?? "nil")
        XCTAssertEqual(browser.model.phase, .ready)
        XCTAssertEqual(engine.url?.host(), "roobet.com")
    }
}
