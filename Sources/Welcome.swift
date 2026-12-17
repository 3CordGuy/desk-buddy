import AppKit

/// The welcome window: what the app is, what it needs and what it can see. Shown the first time the app
/// is opened, and again whenever it is asked for from the menu.
///
/// Everything under "What it can see" was checked against the code that does the looking: `World.refresh`
/// (the window list), `UIScanner.scan` (Accessibility), `Buddy.scene` and `Scene` in Quips.swift (what a
/// remark can draw on). If one of those starts reading something new, say so here too.
@MainActor
enum Welcome {
    private static var window: NSWindow?

    /// Show the window (bring it to the front if already open).
    static func show() {
        if window?.isVisible != true {
            // made afresh each time it is opened: cheap, and it then suits the screen it is opening on
            let w = makeWindow()
            if let s = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
                w.setFrameOrigin(NSPoint(x: (s.midX - w.frame.width / 2).rounded(), y: (s.midY - w.frame.height / 2).rounded()))
            } else {
                w.center()
            }
            window = w
        }
        // no Dock icon, so nothing brings the app forward unless it does so itself
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        // on a screen too small for all of it, show that there is more below
        for case let scroll as NSScrollView in window?.contentView?.subviews ?? [] { scroll.flashScrollers() }
    }

    /// Show it only if this is the first launch; remembers in UserDefaults (key "welcomed").
    static func showOnFirstLaunch() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "welcomed") else { return }
        defaults.set(true, forKey: "welcomed")
        show()
    }

    // MARK: - what it says

    static let sourceURL = "https://github.com/3CordGuy/desk-buddy"

    /// *Stars* mark the words set in bold.
    static let whatItIs = "Stick and Twig live on your desktop. They walk along the tops of your windows, climb the sides, "
        + "hang from the bottom edges, and comment on what’s open. Drag one to pick him up and throw him; click one to poke him. "
        + "Everything else (turning each of them on or off, a ball, speech bubbles, pause, quit) is under the climbing-figure icon "
        + "in the menu bar. There is no Dock icon."

    static let whatItNeeds = "Nothing to get going: no account, no setup and no permissions. One optional extra: "
        + "*Climb Inside Windows* in the menu lets them use toolbars and dividers inside windows as ledges. That needs macOS’s "
        + "Accessibility permission, which the app asks for only if you choose that menu item; everything else works without it. "
        + "Needs macOS 13 or later."

    static let whatItCanSee = [
        "*Where your windows are, and whose:* each one’s position, size and the name of its app, so they have something to "
            + "stand on and something to say. Never window titles, and never what a window is showing: that would take the "
            + "Screen Recording permission, which the app never asks for.",
        "*A little about your Mac:* the time and day, the battery level and whether it is charging, how many displays there are, "
            + "whether Dark Mode is on, where the pointer is, and how long since the mouse or keyboard was last used "
            + "(a number of seconds, never what was typed or clicked).",
        "*Only with the optional Accessibility permission:* how the windows near them are laid out. For each part of a window "
            + "it reads what kind of thing it is (a toolbar, a divider, a button) and its position and size. Never text or "
            + "titles, and it never controls anything.",
        "*Nothing leaves your Mac.* The app makes no network connections, has no analytics, and saves only its own few settings.",
    ]

    static let reopen = "You can open this window again from the menu."

    // MARK: - building it

    private static let width: CGFloat = 540
    private static let margin: CGFloat = 32
    private static var textWidth: CGFloat { width - 2 * margin }

    /// The window, laid out and sized but not on screen. If everything doesn't fit in `maxContentHeight`
    /// (by default, what the screen has room for) the text scrolls and the button stays put.
    static func makeWindow(maxContentHeight: CGFloat? = nil) -> NSWindow {
        let window = WelcomeWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 400),
                                   styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.title = "Welcome to Desk Buddy"
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace]      // asked for again from another Space, it comes to you

        let text = body()
        let foot = footer(closing: window)
        let textHeight = ceil(text.fittingSize.height), footHeight = ceil(foot.fittingSize.height)
        let room = maxContentHeight ?? ((NSScreen.main ?? NSScreen.screens.first).map { $0.visibleFrame.height - 60 } ?? 760)
        let height = min(textHeight + footHeight, max(room, footHeight + 200))

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        var upper: NSView = text
        if textHeight + footHeight > height {
            let page = Page(frame: NSRect(x: 0, y: 0, width: width, height: textHeight))
            page.addSubview(text)
            NSLayoutConstraint.activate([text.topAnchor.constraint(equalTo: page.topAnchor), text.leadingAnchor.constraint(equalTo: page.leadingAnchor)])
            let scroll = NSScrollView()
            scroll.translatesAutoresizingMaskIntoConstraints = false
            scroll.drawsBackground = false
            scroll.hasVerticalScroller = true
            scroll.documentView = page
            upper = scroll
        }
        content.addSubview(upper)
        content.addSubview(foot)
        NSLayoutConstraint.activate([
            upper.topAnchor.constraint(equalTo: content.topAnchor),
            upper.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            upper.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            upper.bottomAnchor.constraint(equalTo: foot.topAnchor),
            foot.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            foot.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        window.contentView = content
        window.setContentSize(NSSize(width: width, height: height))
        content.layoutSubtreeIfNeeded()
        return window
    }

    /// The picture, the name, and the three sections.
    private static func body() -> NSView {
        // the name on the left, like a letterhead, and the two of them on the right
        var names: [NSView] = [label("Desk Buddy", size: 26, weight: .bold)]
        if let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String, !v.isEmpty {
            names.append(label("Version \(v)", size: 11, colour: .secondaryLabelColor))
        }
        let gap = NSView()
        gap.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let header = NSStackView(views: [column(names, spacing: 2), gap, Figures()])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.distribution = .fill
        header.spacing = 0
        header.widthAnchor.constraint(equalToConstant: textWidth).isActive = true

        let all = column([
            header,
            section("What it is", [paragraph(whatItIs, width: textWidth)]),
            section("What it needs", [paragraph(whatItNeeds, width: textWidth)]),
            section("What it can see", whatItCanSee.map(bullet)),
        ], spacing: 15)
        all.setCustomSpacing(8, after: header)
        all.edgeInsets = NSEdgeInsets(top: 10, left: margin, bottom: 18, right: margin)
        all.widthAnchor.constraint(equalToConstant: width).isActive = true
        return all
    }

    /// Where the source is, how to get the window back, and the button that closes it.
    private static func footer(closing window: NSWindow) -> NSView {
        let link = Link(title: sourceURL.replacingOccurrences(of: "https://", with: ""), url: sourceURL)
        let source = NSStackView(views: [label("The source is at", size: 11, colour: .secondaryLabelColor), link])
        source.orientation = .horizontal
        source.alignment = .firstBaseline
        source.spacing = 3
        let notes = column([source, label(reopen, size: 11, colour: .secondaryLabelColor)], spacing: 3)

        let go = NSButton(title: "Let Them Loose", target: window, action: #selector(NSWindow.performClose(_:)))
        go.bezelStyle = .rounded
        go.controlSize = .large
        go.keyEquivalent = "\r"
        go.setContentHuggingPriority(.required, for: .horizontal)
        go.setContentCompressionResistancePriority(.required, for: .horizontal)

        let gap = NSView()
        gap.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let bar = NSStackView(views: [notes, gap, go])
        bar.orientation = .horizontal
        bar.alignment = .centerY
        bar.distribution = .fill
        bar.spacing = 12
        bar.edgeInsets = NSEdgeInsets(top: 13, left: margin, bottom: 16, right: 20)

        let line = NSBox()
        line.boxType = .separator
        let foot = column([line, bar], spacing: 0)
        foot.widthAnchor.constraint(equalToConstant: width).isActive = true
        line.widthAnchor.constraint(equalTo: foot.widthAnchor).isActive = true
        bar.widthAnchor.constraint(equalTo: foot.widthAnchor).isActive = true
        return foot
    }

    // MARK: - the pieces

    private static func column(_ views: [NSView], spacing: CGFloat, alignment: NSLayoutConstraint.Attribute = .leading) -> NSStackView {
        let s = NSStackView(views: views)
        s.orientation = .vertical
        s.alignment = alignment
        s.distribution = .fill
        s.spacing = spacing
        s.translatesAutoresizingMaskIntoConstraints = false
        return s
    }

    private static func section(_ heading: String, _ parts: [NSView]) -> NSView {
        let h = label(heading, size: 14, weight: .bold)
        let s = column([h] + parts, spacing: 7)
        s.setCustomSpacing(5, after: h)
        return s
    }

    private static func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular, colour: NSColor = .labelColor) -> NSTextField {
        let t = NSTextField(labelWithString: text)
        t.font = .systemFont(ofSize: size, weight: weight)
        t.textColor = colour
        return t
    }

    /// Wrapping text of a known width, with *stars* round anything to be set in bold.
    private static func paragraph(_ marked: String, width: CGFloat) -> NSTextField {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 1.5
        style.lineBreakMode = .byWordWrapping
        let text = NSMutableAttributedString()
        for (i, part) in marked.components(separatedBy: "*").enumerated() {
            text.append(NSAttributedString(string: part, attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: i % 2 == 1 ? .semibold : .regular),
                .foregroundColor: NSColor.labelColor, .paragraphStyle: style]))
        }
        let t = NSTextField(wrappingLabelWithString: "")
        t.attributedStringValue = text
        t.isSelectable = false
        t.preferredMaxLayoutWidth = width
        t.widthAnchor.constraint(equalToConstant: width).isActive = true
        t.setContentCompressionResistancePriority(.required, for: .vertical)
        return t
    }

    private static func bullet(_ marked: String) -> NSView {
        let dot = label("•", size: 13, colour: .secondaryLabelColor)
        dot.alignment = .center
        dot.widthAnchor.constraint(equalToConstant: 12).isActive = true
        let row = NSStackView(views: [dot, paragraph(marked, width: textWidth - 12 - 5)])
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.distribution = .fill
        row.spacing = 5
        return row
    }
}

/// Closes on Escape and on Command-W: an app with no menu bar of its own gets neither for free.
private final class WelcomeWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) { performClose(sender) }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// What the text sits on when it has to scroll: flipped, so that it starts at the top.
private final class Page: NSView {
    override var isFlipped: Bool { true }
}

/// A line of text that opens a web page in the browser when clicked.
private final class Link: NSButton {
    private let url: String

    init(title: String, url: String) {
        self.url = url
        super.init(frame: .zero)
        isBordered = false
        setButtonType(.momentaryChange)
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.linkColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue])
        target = self
        action = #selector(open)
        toolTip = url
        setAccessibilityRole(.link)
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func open() {
        if let u = URL(string: url) { NSWorkspace.shared.open(u) }
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

/// Stick and Twig on top of a window, drawn by the same code that draws them on the desktop
/// (`rig` and `drawSkel` in Skeleton.swift). A still picture: nothing here ticks.
private final class Figures: NSView {
    private static let scale: CGFloat = 1.2
    private static let size = CGSize(width: 168, height: 71)     // in the figures' own units, before scaling

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.size.width * Self.scale, height: Self.size.height * Self.scale))
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Stick and Twig on top of a window")
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }       // y down, as on the desktop
    override var intrinsicContentSize: NSSize { NSSize(width: Self.size.width * Self.scale, height: Self.size.height * Self.scale) }

    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.saveGState()
        c.scaleBy(x: Self.scale, y: Self.scale)

        // a window for them to be on: just its top, fading out below
        let top: CGFloat = 53, left: CGFloat = 18, right: CGFloat = 142
        let frame = CGRect(x: left, y: top, width: right - left, height: 40)
        let outline = CGPath(roundedRect: frame, cornerWidth: 5, cornerHeight: 5, transform: nil)
        c.saveGState()
        c.clip(to: CGRect(x: 0, y: 0, width: Self.size.width, height: Self.size.height))
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        c.addPath(outline); c.setFillColor(NSColor.controlBackgroundColor.cgColor); c.fillPath()
        c.addPath(outline); c.setStrokeColor(NSColor.tertiaryLabelColor.cgColor); c.setLineWidth(1); c.strokePath()
        c.setFillColor(NSColor.tertiaryLabelColor.cgColor)
        for i in 0..<3 { c.fillEllipse(in: CGRect(x: left + 6 + CGFloat(i) * 5.5, y: top + 4.5, width: 3.2, height: 3.2)) }
        c.setBlendMode(.destinationIn)
        if let fade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                 colors: [CGColor(red: 0, green: 0, blue: 0, alpha: 1), CGColor(red: 0, green: 0, blue: 0, alpha: 0)] as CFArray,
                                 locations: [0, 1]) {
            c.drawLinearGradient(fade, start: P(x: 0, y: top + 5), end: P(x: 0, y: Self.size.height - 1),
                                 options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        c.endTransparencyLayer()
        c.restoreGState()

        // Stick, standing well back from the edge, with a wave
        let sx: CGFloat = 62
        let stickHip = P(x: sx + 0.5, y: top - Dim.hipH + 0.6)
        let stickNeck = P(x: stickHip.x - 1.2, y: stickHip.y - Dim.torso)
        let stickShoulder = lerp(stickNeck, stickHip, 0.1)
        var stick = rig(hip: stickHip, neck: stickNeck,
                        hands: [stickShoulder + P(x: -10, y: -8.5), stickShoulder + P(x: 2, y: 13.5)],
                        feet: [P(x: sx - 3.2, y: top), P(x: sx + 2.5, y: top)], f: -1)
        stick.look = P(x: -0.4, y: 0.1)

        // Twig, on the corner with his legs over the side
        let tx = right - 2
        let twigHip = P(x: tx - 1, y: top - 2.5)
        let twigNeck = P(x: twigHip.x - 1.5, y: twigHip.y - Dim.torso)
        var twig = rig(hip: twigHip, neck: twigNeck,
                       hands: [P(x: twigHip.x - 5, y: top - 0.5), P(x: twigHip.x - 7.5, y: top - 0.5)],
                       feet: [P(x: tx + 9.5, y: top + 9.5), P(x: tx + 6, y: top + 10.5)], f: 1)
        twig.look = P(x: 0.5, y: 0.3)

        drawSkel(stick, Look(ink: STICK.ink, far: STICK.far, tuft: STICK.tuft), c)
        drawSkel(twig, Look(ink: TWIG.ink, far: TWIG.far, tuft: TWIG.tuft), c)
        c.restoreGState()
    }
}
