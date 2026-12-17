import AppKit

/// A see-through panel covering one screen. It lets clicks through except when the
/// pointer is over a buddy, and never takes focus from the app you're using.
final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// One buddy's drawing. Each has a small layer of his own that moves about with him, so a frame costs a
/// few thousand pixels. (Redrawing one see-through layer the size of the screen cost a third of a CPU core.)
@MainActor
final class SpriteView: NSView {
    unowned let sprite: Sprite
    var originCG = P.zero               // this view's top left corner, in global coordinates
    var key: [Int] = []                 // what was last drawn

    init(sprite: Sprite) {
        self.sprite = sprite
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }      // the overlay takes the clicks

    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.translateBy(x: -originCG.x, y: -originCG.y)
        sprite.draw(c)
    }
}

@MainActor
final class OverlayView: NSView {
    unowned let director: Director
    var frameCG: CGRect
    private var sprites: [ObjectIdentifier: SpriteView] = [:]

    init(director: Director, frameCG: CGRect) {
        self.director = director
        self.frameCG = frameCG
        super.init(frame: NSRect(origin: .zero, size: frameCG.size))
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) { director.mouseDown() }
    override func mouseDragged(with event: NSEvent) { director.mouseDragged() }
    override func mouseUp(with event: NSEvent) { director.mouseUp() }

    /// A rect in global coordinates, in this view's coordinates.
    func local(_ r: CGRect) -> NSRect { r.offsetBy(dx: -frameCG.minX, dy: -frameCG.minY) }

    /// For debugging: each buddy's own layer as it is on screen, over grey; whether all of him is inside it;
    /// and how see-through the layer's corner is (it should be completely).
    func debugSprites() -> [(name: String, image: CGImage, fits: Bool, cornerAlpha: Int)] {
        sprites.values.compactMap { v in
            guard !v.isHidden, let layer = v.layer else { return nil }
            let w = Int(v.bounds.width), h = Int(v.bounds.height)
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            guard let clear = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let grey = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            layer.render(in: clear)
            let alpha = clear.data.map { Int($0.load(fromByteOffset: 3 + 4 * 2 + clear.bytesPerRow * 2, as: UInt8.self)) } ?? -1
            grey.setFillColor(CGColor(gray: 0.45, alpha: 1)); grey.fill(CGRect(x: 0, y: 0, width: w, height: h))
            grey.translateBy(x: 0, y: CGFloat(h)); grey.scaleBy(x: 1, y: -1)
            layer.render(in: grey)
            guard let img = grey.makeImage() else { return nil }
            let cur = CGRect(x: v.originCG.x, y: v.originCG.y, width: v.frame.width, height: v.frame.height)
            return (v.sprite.spriteName, img, cur.contains(v.sprite.bounds()) && v.frame == local(cur), alpha)
        }
    }

    /// Move each buddy's layer to where he is now and redraw it.
    func place(_ buddies: [Sprite]) {
        for (id, v) in sprites where !buddies.contains(where: { ObjectIdentifier($0) == id }) {
            v.removeFromSuperview()
            sprites[id] = nil
        }
        for b in buddies {
            let id = ObjectIdentifier(b)
            let need = b.bounds().insetBy(dx: -8, dy: -8)
            guard need.intersects(frameCG) else { sprites[id]?.isHidden = true; continue }
            let v: SpriteView
            if let old = sprites[id] { v = old } else { v = SpriteView(sprite: b); addSubview(v); sprites[id] = v }
            // Leave the layer where it is while he's still inside it, and keep its size unless it's too small
            // or far too big: then nothing is moved or reallocated, and a buddy who hasn't changed isn't redrawn.
            var w = v.frame.width, h = v.frame.height
            let cur = CGRect(x: v.originCG.x, y: v.originCG.y, width: w, height: h)
            var moved = false
            if v.isHidden || !cur.contains(need) || w > need.width + 200 || h > need.height + 200 {
                w = max(128, ((need.width + 48) / 64).rounded(.up) * 64)
                h = max(128, ((need.height + 48) / 64).rounded(.up) * 64)
                let r = CGRect(x: (need.midX - w / 2).rounded(), y: (need.midY - h / 2).rounded(), width: w, height: h)
                v.originCG = r.origin
                v.frame = local(r)
                v.isHidden = false
                moved = true
            }
            let key = b.drawKey()
            if moved || key != v.key {
                v.key = key
                v.needsDisplay = true
            }
        }
    }
}

@MainActor
final class Director: NSObject {
    let world = World()
    var buddies: [Buddy] = []
    var overlays: [(panel: OverlayPanel, view: OverlayView)] = []
    var timer: Timer?
    var last = CACurrentMediaTime()
    var rate: Double = 0
    var lastRefresh: CFTimeInterval = 0, lastChange: CFTimeInterval = 0, lastScan: CFTimeInterval = 0, lastShot: CFTimeInterval = 0
    var lastMouse = P.zero, mouseMoved: CFTimeInterval = 0
    var lastIdleCheck: CFTimeInterval = 0
    var drag: (b: Buddy, start: P, moved: Bool)?
    var ballDrag = false
    var hist: [(t: CFTimeInterval, p: P)] = []
    var statusItem: NSStatusItem?
    var paused = false
    let scanner = UIScanner()
    /// Climb on toolbars and dividers inside windows (needs the Accessibility permission).
    var inside = UserDefaults.standard.object(forKey: "insideWindows") as? Bool ?? true {
        didSet { UserDefaults.standard.set(inside, forKey: "insideWindows") }
    }

    func start() {
        Buddy.font = loadFont()
        buildOverlays()
        add(STICK, delay: 0)
        add(TWIG, delay: 0.9)
        buildMenu()
        if debugDir != nil && ProcessInfo.processInfo.environment["DESKBUDDY_BALL"] != nil { toggleBall(nil) }      // for checking the ball without the menu
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        setRate(60)
        if debugDir == nil { Welcome.showOnFirstLaunch() }
    }

    /// How often the loop runs. Full speed only while something is happening; a slow tick when they're
    /// standing about or asleep, so the app costs next to nothing in the background.
    private func setRate(_ hz: Double) {
        guard hz != rate else { return }
        rate = hz
        timer?.invalidate()
        let t = Timer(timeInterval: 1 / hz, target: self, selector: #selector(step), userInfo: nil, repeats: true)
        t.tolerance = hz >= 60 ? 0.001 : 0.2 / hz
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func loadFont() -> NSFont {
        if let url = Bundle.main.url(forResource: "caveat-brush", withExtension: "woff2"),
           let descs = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
           let d = descs.first {
            return CTFontCreateWithFontDescriptor(d, 15, nil) as NSFont
        }
        return NSFont(name: "Chalkboard SE", size: 12) ?? .systemFont(ofSize: 12)
    }

    private func add(_ persona: Persona, delay: TimeInterval) {
        let b = Buddy(persona, world: world)
        b.respawn()
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.buddies.append(b)
            self.introduce()
            b.say(.spawn, 0.8, force: true)
            self.setRate(60)
        }
    }

    // MARK: overlays

    private func buildOverlays() {
        for o in overlays { o.panel.orderOut(nil) }
        overlays = []
        world.refreshScreens()
        for screen in NSScreen.screens {
            let panel = OverlayPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.level = .statusBar
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            panel.ignoresMouseEvents = true
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.setFrame(screen.frame, display: false)
            let view = OverlayView(director: self, frameCG: world.cg(screen.frame))
            panel.contentView = view
            panel.orderFrontRegardless()
            overlays.append((panel, view))
        }
    }

    @objc private func screensChanged() {
        buildOverlays()
        world.refresh()
        for b in buddies where world.screens.allSatisfy({ !$0.contains(b.pos) }) { b.respawn() }
    }

    /// Everything drawn on the overlay: the ball behind them.
    private var sprites: [Sprite] { (world.ball.map { [$0 as Sprite] } ?? []) + buddies }
    private func redrawAll() { for o in overlays { o.view.place(sprites) } }

    // MARK: the loop

    @objc private func step() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(now - last, 0.1))
        last = now
        if paused { setRate(2); return }

        // Where the windows are: 30 times a second while one is moving or being carried, otherwise 5.
        let lively = now - lastChange < 1.5 || drag != nil
        if now - lastRefresh >= (lively ? 1.0 / 30 : 0.2) - 0.004 {
            world.span = CGFloat(min(max(now - lastRefresh, 1.0 / 60), 0.5))
            lastRefresh = now
            world.refresh()
            if !world.changes.isEmpty {
                lastChange = now
                for b in buddies { b.notice(world.changes) }
            }
        }
        if inside && now - lastScan > 0.1 && UIScanner.trusted {
            lastScan = now
            if scanner.log == nil, let dir = debugDir { scanner.log = URL(fileURLWithPath: dir).appendingPathComponent("scan.log") }
            scanner.tick(world: world, near: buddies.map(\.pos))
        }
        // how long since the mouse or keyboard was touched: a number of seconds, nothing about what was typed
        if now - lastIdleCheck > 2 {
            lastIdleCheck = now
            world.userIdle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        }

        let m = world.cg(NSEvent.mouseLocation)
        if (m - lastMouse).len > 1 { lastMouse = m; mouseMoved = now }
        if let d = drag, d.moved {
            d.b.grab = m
            hist.append((now, m))
            hist.removeAll { now - $0.t > 0.1 }
        }
        if let ball = world.ball {
            if ballDrag {
                ball.pos = m
                hist.append((now, m))
                hist.removeAll { now - $0.t > 0.1 }
            }
            ball.update(dt)
        }
        for b in buddies { b.update(dt, mouse: m) }
        if let ball = world.ball, ball.moving { for b in buddies { b.meet(ball) } }
        socialise()
        if debugDir != nil && now - lastShot >= 2 { lastShot = now; snapshot() }

        // only catch the mouse when it's over one of them
        let over = drag != nil || ballDrag || buddies.contains { $0.hit(m) } || (world.ball?.hit(m) ?? false)
        for o in overlays {
            let want = over && (drag != nil || ballDrag || o.view.frameCG.contains(m))
            if o.panel.ignoresMouseEvents == want { o.panel.ignoresMouseEvents = !want }
        }

        for o in overlays { o.view.place(sprites) }

        let pointerNear = now - mouseMoved < 2 && buddies.contains { ($0.pos - m).len < 200 }
        if buddies.isEmpty && !(world.ball?.moving ?? false) && !ballDrag { setRate(2) }
        else if drag != nil || ballDrag || (world.ball?.moving ?? false) || buddies.contains(where: { $0.flying }) { setRate(60) }   // physics
        else if pointerNear || buddies.contains(where: { $0.busy }) { setRate(30) }              // walking, climbing
        else { setRate(buddies.allSatisfy { $0.mode == .sleep || $0.mode == .tumble } ? 6 : 12) } // standing, sitting, asleep
    }

    // MARK: debugging

    /// With DESKBUDDY_DEBUG=<folder> set, save a picture of the world and the buddies every two seconds.
    let debugDir = ProcessInfo.processInfo.environment["DESKBUDDY_DEBUG"]
    var shots = 0

    private func snapshot() {
        guard let dir = debugDir, let s = world.screens.first else { return }
        let k: CGFloat = 0.6
        guard let c = CGContext(data: nil, width: Int(s.width * k), height: Int(s.height * k), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        c.translateBy(x: 0, y: s.height * k); c.scaleBy(x: k, y: -k)   // y down, like the world
        c.setFillColor(hex("dde3e8")); c.fill(s)
        for r in world.rects.values { c.setStrokeColor(hex("9aa5ad")); c.setLineWidth(1); c.stroke(r) }
        // green: ledges, orange: bars to hang from, blue: walls; paler where it came from Accessibility
        for l in world.ledges { c.setStrokeColor(hex(l.inner ? "7fd39a" : "2e9e4f")); c.setLineWidth(3); c.strokeLineSegments(between: [P(x: l.x0, y: l.y), P(x: l.x1, y: l.y)]) }
        for l in world.bars { c.setStrokeColor(hex("e2872a")); c.setLineWidth(3); c.strokeLineSegments(between: [P(x: l.x0, y: l.y), P(x: l.x1, y: l.y)]) }
        for w in world.walls { c.setStrokeColor(hex(w.inner ? "8fb0f0" : "3f6fd0")); c.setLineWidth(2); c.strokeLineSegments(between: [P(x: w.x, y: w.y0), P(x: w.x, y: w.y1)]) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        world.ball?.draw(c)
        for b in buddies { b.draw(c) }
        NSGraphicsContext.restoreGraphicsState()
        guard let img = c.makeImage() else { return }
        let url = URL(fileURLWithPath: dir).appendingPathComponent(String(format: "shot%03d.png", shots))
        shots += 1
        if let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, img, nil); CGImageDestinationFinalize(dest)
        }
        for o in overlays {
            for sp in o.view.debugSprites() {
                let url = URL(fileURLWithPath: dir).appendingPathComponent(String(format: "sprite%03d-%@.png", shots, sp.name))
                if let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) {
                    CGImageDestinationAddImage(dest, sp.image, nil); CGImageDestinationFinalize(dest)
                }
                print("sprite \(sp.name): \(sp.image.width)x\(sp.image.height) \(sp.fits ? "fits" : "CLIPPED") corner alpha \(sp.cornerAlpha)")
            }
        }
        print("climb inside windows \(inside ? "on" : "off"), Accessibility \(UIScanner.trusted ? "allowed" : "NOT allowed"): \(scanner.status(world: world))")
        for b in buddies {
            print(String(format: "%@ %@ at (%.0f, %.0f) on %@ energy %.2f plan %@", b.p.name, "\(b.mode)", b.pos.x, b.pos.y,
                         b.support.map { "\($0)" } ?? "-", b.energy, "\(b.plan.first.map { "\($0)" } ?? "-")"))
        }
        fflush(stdout)
    }

    /// Each knows who the other is, so they can talk about him.
    private func introduce() {
        for b in buddies { b.friend = buddies.first { $0 !== b } }
    }

    private func socialise() {
        world.talking = buddies.contains { $0.bubble != nil }
        guard buddies.count == 2 else { buddies.first?.remarked = false; return }
        let a = buddies[0], b = buddies[1]
        // one of them has just passed a remark: if the other is close by with nothing to do, he may answer it
        for (x, y) in [(a, b), (b, a)] where x.remarked {
            x.remarked = false
            if y.bubble == nil, [.stand, .sitEdge, .sitFlat].contains(y.mode), (x.pos - y.pos).len < 420, chance(0.4) {
                if y.mode == .stand { y.f = x.pos.x > y.pos.x ? 1 : -1 }
                y.say(.reply, 1, force: true)
                world.talking = true
            }
        }
        guard a.isIdle, b.isIdle, a.support == b.support, abs(a.pos.x - b.pos.x) < 120, chance(0.004) else { return }
        let (talker, other) = chance(0.5) ? (a, b) : (b, a)
        talker.f = other.pos.x > talker.pos.x ? 1 : -1
        other.f = -talker.f
        talker.say(.greet)
    }

    // MARK: the mouse

    func mouseDown() {
        let m = world.cg(NSEvent.mouseLocation)
        if let b = buddies.last(where: { $0.hit(m) }) { drag = (b, m, false) }
        else if let ball = world.ball, ball.hit(m) {
            ballDrag = true
            ball.held = true
            ball.vel = .zero
            hist = [(CACurrentMediaTime(), m)]
            setRate(60)
        }
    }

    func mouseDragged() {
        guard var d = drag else { return }
        let m = world.cg(NSEvent.mouseLocation)
        if !d.moved && (m - d.start).len > 3 {
            d.b.grabbed(at: m)
            d.moved = true
            hist = [(CACurrentMediaTime(), m)]
        }
        drag = d
    }

    func mouseUp() {
        if ballDrag, let ball = world.ball {
            ballDrag = false
            ball.held = false
            var v = P.zero
            if let a = hist.first, let b = hist.last, b.t - a.t > 0.01 { v = (b.p - a.p) * CGFloat(1 / (b.t - a.t)) }
            if v.len > 2200 { v = v * (2200 / v.len) }
            ball.kick(v)
            return
        }
        ballDrag = false
        guard let d = drag else { return }
        drag = nil
        guard d.moved else { d.b.poke(); return }
        var v = P.zero
        if let a = hist.first, let b = hist.last, b.t - a.t > 0.01 { v = (b.p - a.p) * CGFloat(1 / (b.t - a.t)) }
        d.b.released(v)
    }

    // MARK: the menu

    private func buildMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let img = NSImage(systemSymbolName: "figure.climbing", accessibilityDescription: "Desk Buddy") {
            img.isTemplate = true
            item.button?.image = img
        } else {
            item.button?.title = "Stick"
        }
        let menu = NSMenu()
        menu.delegate = self
        for (i, persona) in [STICK, TWIG].enumerated() {
            let mi = NSMenuItem(title: persona.name, action: #selector(toggleBuddy(_:)), keyEquivalent: "")
            mi.tag = i
            mi.target = self
            menu.addItem(mi)
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Drop Them by the Pointer", action: #selector(callOver), keyEquivalent: "d").target = self
        menu.addItem(withTitle: "Drop a Ball", action: #selector(toggleBall(_:)), keyEquivalent: "b").target = self
        menu.addItem(withTitle: "Climb Inside Windows", action: #selector(toggleInside(_:)), keyEquivalent: "").target = self
        let note = NSMenuItem(title: "", action: nil, keyEquivalent: "")     // what it has found, filled in when the menu opens
        note.tag = 77
        note.isEnabled = false
        note.indentationLevel = 1
        menu.addItem(note)
        menu.addItem(withTitle: "Speech Bubbles", action: #selector(toggleSpeech(_:)), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Pause", action: #selector(togglePause(_:)), keyEquivalent: "p").target = self
        menu.addItem(.separator())
        // what it is, what it needs and what it can see; the title says which build this is
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        menu.addItem(withTitle: "About Desk Buddy" + (v.map { " \($0)" } ?? "") + "…", action: #selector(showWelcome), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Quit Desk Buddy", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    @objc private func toggleBuddy(_ sender: NSMenuItem) {
        let persona = [STICK, TWIG][sender.tag]
        if let i = buddies.firstIndex(where: { $0.p.name == persona.name }) {
            buddies.remove(at: i)
            redrawAll()
            setRate(60)
        } else {
            add(persona, delay: 0)
        }
    }

    @objc func showWelcome() { Welcome.show() }

    /// A ball for them to play with, dropped in at the pointer; or take it away again.
    @objc func toggleBall(_ sender: Any?) {
        if world.ball != nil {
            world.ball = nil
            ballDrag = false
        } else {
            let m = world.cg(NSEvent.mouseLocation)
            let sc = world.area(at: m)
            let ball = Ball(world: world, at: P(x: clamp(m.x, sc.minX + 40, sc.maxX - 40), y: max(sc.minY + 60, m.y + 40)))
            ball.kick(P(x: rnd(-90, 90), y: -60))
            world.ball = ball
        }
        redrawAll()
        setRate(60)
    }

    @objc private func callOver() {
        let m = world.cg(NSEvent.mouseLocation)
        for (i, b) in buddies.enumerated() { b.drop(at: m + P(x: CGFloat(i) * 30 - 15, y: 0)) }
    }

    @objc private func toggleInside(_ sender: NSMenuItem) {
        // The app never asks for the permission by itself: only from here, and after saying what it is for.
        if inside && UIScanner.trusted {
            inside = false
        } else {
            inside = true
            if !UIScanner.trusted {
                let alert = NSAlert()
                alert.messageText = "Let them climb inside windows?"
                alert.informativeText = "To find toolbars and dividers inside your windows, Desk Buddy needs macOS's Accessibility permission. It reads only where those edges are, never what's in a window, and it never controls anything. macOS will ask you next; without it they keep to window outlines."
                alert.addButton(withTitle: "Ask macOS")
                alert.addButton(withTitle: "Turn This Off")
                NSApp.activate(ignoringOtherApps: true)
                if alert.runModal() == .alertFirstButtonReturn { UIScanner.ask() } else { inside = false }
            }
        }
        if !inside { scanner.forgetAll(world: world) }
    }

    @objc private func toggleSpeech(_ sender: NSMenuItem) {
        Buddy.speech.toggle()
        if !Buddy.speech { for b in buddies { b.bubble = nil }; redrawAll() }
    }

    @objc private func togglePause(_ sender: NSMenuItem) {
        paused.toggle()
        last = CACurrentMediaTime()
        setRate(paused ? 2 : 60)
    }
}

extension Director: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        for mi in menu.items {
            switch mi.action {
            case #selector(toggleBuddy(_:)):
                let name = [STICK, TWIG][mi.tag].name
                mi.state = buddies.contains { $0.p.name == name } ? .on : .off
            case #selector(toggleSpeech(_:)): mi.state = Buddy.speech ? .on : .off
            case #selector(toggleInside(_:)):
                mi.state = inside && UIScanner.trusted ? .on : (inside ? .mixed : .off)
                mi.title = inside && !UIScanner.trusted ? "Climb Inside Windows (needs Accessibility…)" : "Climb Inside Windows"
            case #selector(togglePause(_:)): mi.state = paused ? .on : .off
            case #selector(toggleBall(_:)): mi.title = world.ball == nil ? "Drop a Ball" : "Take the Ball Away"
            default:
                if mi.tag == 77 {
                    mi.isHidden = !(inside && UIScanner.trusted)
                    mi.title = scanner.status(world: world)
                }
            }
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let director = Director()
    director.start()
    app.run()
}
