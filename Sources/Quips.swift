import AppKit
import IOKit.ps

/// What one of them can see at the moment he opens his mouth. Everything here comes from things any app may read without
/// asking: which app owns a window and where it is, the clock, the battery, how long since you touched the mouse.
/// Never a window's title, and never what is in it.
struct Scene {
    var app: String?                // the app whose window this is about, tidied for saying aloud
    var kind = "any"                // what sort of app that is: browser, code, mail, ...
    var sameApp = 0                 // how many windows that app has open
    var windows = 0                 // windows open altogether
    var apps = 0                    // different apps with a window open
    var top: (name: String, n: Int)?    // the app with the most windows
    var front: String?              // the app you are working in
    var width: CGFloat = 0          // that window's width, and the screen's
    var screenWidth: CGFloat = 0
    var height: CGFloat = 0         // how far above the floor he is
    var onFloor = false
    var hour = 12, weekday = 3      // weekday: 1 is Sunday
    var time = "12:00", day = "Tuesday"
    var away: Double = 0            // seconds since you touched the mouse or keyboard
    var battery: (pct: Int, charging: Bool)?
    var screens = 1
    var minutes = 0                 // how long the app has been running
    var other: (name: String, asleep: Bool)?
    var ball = false
    var thrown = 0
    var dark = false
}

/// The moment he is remarking on.
enum Moment: String { case on, arrive, hang, opened, closed, moved, idle, wake, spawn, reply }

@MainActor
enum Quips {
    /// Lines said lately by either of them, so nothing comes round again too soon.
    static var recent: [String] = []

    /// A line for this moment in his voice (0 Stick, 1 Twig), or nil if there is nothing new to say.
    static func line(_ m: Moment, _ s: Scene, voice: Int) -> String? {
        var pools: [(String, CGFloat)] = []
        switch m {
        case .on:
            if s.app != nil {
                pools.append(("on " + s.kind, s.kind == "any" ? 0 : 4)); pools.append(("on any", 1.5))
                if s.sameApp >= 4 { pools.append(("many same", 3)) }
            }
        case .arrive: if s.app != nil { pools += [("arrive any", 2), ("on " + s.kind, s.kind == "any" ? 0 : 3), ("on any", 1)] }
        case .hang: if s.app != nil { pools.append(("hang any", 1)) }
        case .opened: if s.app != nil { pools += [("opened " + s.kind, s.kind == "any" ? 0 : 3), ("opened any", 1.5)] }
        case .closed: if s.app != nil { pools += [("closed " + s.kind, s.kind == "any" ? 0 : 3), ("closed any", 1.5)] }
        case .moved: if s.app != nil { pools.append(("moved any", 1)) }
        case .wake: pools.append(("wake", 1))
        case .spawn: pools.append(("spawn", 1))
        case .reply: pools.append(("reply", 1))
        case .idle:
            if s.app != nil && !s.onFloor {
                pools.append(("on " + s.kind, s.kind == "any" ? 0 : 4)); pools.append(("on any", 1.2))
                if s.sameApp >= 4 { pools.append(("many same", 4)) }
                if s.screenWidth > 0 && s.width > s.screenWidth * 0.8 { pools.append(("idle bigwindow", 1.2)) }
                if s.width > 0 && s.width < 420 { pools.append(("idle smallwindow", 1.2)) }
            }
            if s.windows >= 8 { pools.append(("idle many", 2)) }
            if s.windows == 1 { pools.append(("idle few", 2)) }
            if s.windows == 0 { pools.append(("idle none", 3)) }
            if let t = s.top, t.n >= 3 { pools.append(("idle top", 1.2)) }
            if s.apps >= 6 { pools.append(("idle apps", 0.8)) }
            if s.front != nil && s.away < 60 { pools.append(("idle front", 1.2)) }
            switch s.hour {
            case 5..<9: pools.append(("idle morning", 1.5))
            case 9..<12: pools.append(("idle midmorning", 0.8))
            case 12..<14: pools.append(("idle lunch", 1.8))
            case 14..<17: pools.append(("idle afternoon", 1.2))
            case 17..<21: pools.append(("idle evening", 1.5))
            case 21..<24: pools.append(("idle late", 2.2))
            default: pools.append(("idle night", 3))
            }
            if s.weekday == 2 { pools.append(("idle monday", 0.8)) }
            if s.weekday == 6 { pools.append(("idle friday", 1.2)) }
            if s.weekday == 1 || s.weekday == 7 { pools.append(("idle weekend", 1.5)) }
            if s.away > 180 { pools.append(("idle away", 4)) }
            if let b = s.battery {
                if !b.charging && b.pct <= 20 { pools.append(("idle lowbattery", 6)) }
                if b.charging && b.pct < 100 { pools.append(("idle charging", 0.4)) }
            }
            if s.screens >= 2 { pools.append(("idle screens", 0.4)) }
            if s.height > 500 { pools.append(("idle high", 1.5)) }
            if s.onFloor { pools.append(("idle floor", 1.5)) }
            if let o = s.other { pools.append((o.asleep ? "idle other asleep" : "idle other", o.asleep ? 2 : 0.5)) }
            if s.ball { pools.append(("idle ball", 1.5)) }
            if s.minutes >= 120 { pools.append(("idle uptime", 0.8)) }
            if s.thrown >= 5 { pools.append(("idle thrown", 1)) }
            if s.dark { pools.append(("idle dark", 0.3)) }
            pools.append(("idle general", 0.8))
        }

        // pick a pool by weight, then a line from it that hasn't been heard lately; a pool with nothing fresh is dropped
        var left = pools.filter { $0.1 > 0 && book[$0.0]?[voice].isEmpty == false }
        while !left.isEmpty {
            var r = CGFloat.random(in: 0..<left.reduce(0) { $0 + $1.1 })
            var i = 0
            while i < left.count - 1 && r >= left[i].1 { r -= left[i].1; i += 1 }
            let fresh = (book[left[i].0]?[voice] ?? []).filter { !recent.contains($0) }
            if let raw = fresh.randomElement() {
                recent.append(raw)
                if recent.count > 90 { recent.removeFirst(recent.count - 90) }
                return fill(raw, s)
            }
            left.remove(at: i)
        }
        return nil
    }

    private static func fill(_ raw: String, _ s: Scene) -> String {
        var t = raw
        func put(_ key: String, _ value: String) { t = t.replacingOccurrences(of: "{" + key + "}", with: value) }
        put("app", s.app ?? "this window")
        put("n1", "\(s.sameApp + 1)"); put("n", "\(s.sameApp)")
        put("wins", "\(s.windows)"); put("apps", "\(s.apps)")
        put("topn", "\(s.top?.n ?? 0)"); put("top", s.top?.name ?? "")
        put("front", s.front ?? "")
        put("time", s.time); put("day", s.day)
        put("part", s.hour < 5 ? "night" : s.hour < 12 ? "morning" : s.hour < 18 ? "afternoon" : "evening")
        put("pct", "\(s.battery?.pct ?? 0)")
        put("screens", "\(s.screens)")
        put("hours", "\(s.minutes / 60)")
        put("other", s.other?.name ?? "")
        put("throws", "\(s.thrown)")
        return t
    }

    // MARK: - apps

    /// An app's name as you'd say it: "Google Chrome" is Chrome, "Adobe Photoshop 2025" is Photoshop.
    /// Nil for names too long or odd to drop into a sentence.
    static func tidy(_ name: String) -> String? {
        var n = name.trimmingCharacters(in: .whitespaces)
        if n == "Code" || n.hasPrefix("Visual Studio Code") { return "VS Code" }
        if n == "zoom.us" { return "Zoom" }
        if n == "iTerm2" { return "iTerm" }
        for pre in ["Google ", "Microsoft ", "Adobe ", "Apple ", "JetBrains "] where n.hasPrefix(pre) && n.count > pre.count { n = String(n.dropFirst(pre.count)) }
        var words = n.split(separator: " ").map(String.init)
        while let last = words.last, words.count > 1, last.allSatisfy({ $0.isNumber || $0 == "." }) || ["CC", "Beta", "Desktop", "Helper"].contains(last) { words.removeLast() }
        n = words.joined(separator: " ")
        guard n.count >= 2, n.count <= 20 else { return nil }
        return n
    }

    /// What sort of app this is, from its name alone.
    static func kind(of name: String) -> String {
        let lower = name.lowercased()
        let words = Set(lower.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        for (kind, keys) in kinds {
            for k in keys where k.contains(" ") ? lower.contains(k) : words.contains(k) { return kind }
        }
        return "any"
    }

    static let kinds: [(String, [String])] = [
        ("ai", ["claude", "chatgpt", "copilot", "gemini", "perplexity", "ollama"]),
        ("monitor", ["activity monitor", "console", "istat"]),
        ("settings", ["system settings", "system preferences"]),
        ("store", ["app store"]),
        ("git", ["github", "tower", "sourcetree", "gitkraken", "gitbutler"]),
        ("db", ["tableplus", "postico", "sequel", "datagrip", "dbeaver", "pgadmin"]),
        ("api", ["postman", "insomnia", "docker", "orbstack", "proxyman"]),
        ("terminal", ["terminal", "iterm", "iterm2", "warp", "ghostty", "kitty", "alacritty", "hyper", "wezterm"]),
        ("code", ["xcode", "code", "cursor", "zed", "sublime", "nova", "intellij", "pycharm", "webstorm", "android studio", "bbedit",
                  "textmate", "rider", "goland", "clion", "rubymine", "windsurf", "fleet", "phpstorm", "rustrover", "vscodium", "neovide", "emacs"]),
        ("browser", ["safari", "chrome", "firefox", "arc", "edge", "brave", "opera", "vivaldi", "orion", "duckduckgo", "zen", "chromium", "dia"]),
        ("call", ["zoom", "facetime", "meet", "webex", "teams", "around", "tuple"]),
        ("chat", ["slack", "discord", "telegram", "whatsapp", "signal", "messages", "messenger", "element"]),
        ("mail", ["mail", "outlook", "spark", "superhuman", "mimestream", "airmail", "thunderbird", "hey"]),
        ("music", ["music", "spotify", "tidal", "podcasts", "overcast", "garageband", "logic"]),
        ("video", ["tv", "vlc", "iina", "quicktime", "netflix", "youtube", "infuse", "plex"]),
        ("design", ["figma", "sketch", "photoshop", "illustrator", "affinity", "pixelmator", "blender", "canva", "indesign", "procreate",
                    "fusion", "solidworks", "onshape", "solidcraft", "freecad", "shapr3d", "framer", "acorn"]),
        ("sheets", ["numbers", "excel"]),
        ("slides", ["keynote", "powerpoint"]),
        ("docs", ["pages", "word", "textedit", "scrivener", "ulysses", "ia writer", "typora"]),
        ("notes", ["notes", "obsidian", "notion", "bear", "craft", "evernote", "logseq", "onenote", "stickies", "freeform"]),
        ("calendar", ["calendar", "fantastical", "busycal", "cron"]),
        ("tasks", ["reminders", "things", "things3", "todoist", "omnifocus", "linear", "jira", "asana", "trello", "ticktick"]),
        ("files", ["finder", "path finder", "forklift", "transmit"]),
        ("photos", ["photos", "lightroom", "image capture", "photo booth"]),
        ("preview", ["preview", "acrobat", "pdf expert", "skim"]),
        ("calc", ["calculator", "soulver", "numi"]),
        ("maps", ["maps"]),
        ("passwords", ["1password", "passwords", "bitwarden", "keychain access", "dashlane"]),
        ("games", ["steam", "minecraft", "chess", "roblox", "epic games"]),
        ("books", ["books", "kindle"]),
    ]

    // MARK: - the clock and the battery

    static func now(into s: inout Scene, date: Date = Date()) {
        let cal = Calendar.current
        s.hour = cal.component(.hour, from: date)
        s.weekday = cal.component(.weekday, from: date)
        let f = DateFormatter()
        f.dateFormat = "h:mm"
        s.time = f.string(from: date)
        f.dateFormat = "EEEE"
        s.day = f.string(from: date)
    }

    static func battery() -> (pct: Int, charging: Bool)? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for src in list {
            guard let d = IOPSGetPowerSourceDescription(blob, src)?.takeUnretainedValue() as? [String: Any],
                  let cur = d[kIOPSCurrentCapacityKey] as? Int, let top = d[kIOPSMaxCapacityKey] as? Int, top > 0 else { continue }
            return (cur * 100 / top, (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue)
        }
        return nil
    }

    // MARK: - the lines

    /// Every line, by pool, then by voice (0 Stick, 1 Twig).
    static let book: [String: [[String]]] = {
        var out: [String: [[String]]] = [:]
        var pool = ""
        for row in text.split(separator: "\n") {
            let line = row.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("= ") { pool = String(line.dropFirst(2)); out[pool] = [[], []] }
            else if line.hasPrefix("S ") { out[pool]?[0].append(String(line.dropFirst(2))) }
            else if line.hasPrefix("T ") { out[pool]?[1].append(String(line.dropFirst(2))) }
        }
        return out
    }()

    /// To add a line, put it under its heading: S for Stick, T for Twig. {app} is the app's name, {n} how many windows it has,
    /// {wins} how many windows are open, {time} the time, {day} the day, {front} the app you are in, {other} the other buddy.
    static let text = """
    = on browser
    S How many tabs is too many? This many.
    S I'm standing on the whole internet. Carefully.
    S Somewhere under my feet, a cookie banner.
    S {app}. Mind the pop-ups.
    S I'm not reading over your shoulder. I'm on it.
    S Bookmark it. You'll never find it again.
    T The whole internet is under my feet!
    T Open another tab! And another!
    T I bet there's a video in here. Play the video.
    T {app}! Go somewhere fun!
    T Are we shopping? Let's be shopping.
    T Click the shiny thing! Any shiny thing!

    = opened browser
    S Another {app} window. Naturally.
    S More internet. Just what we needed.
    S A new {app} window. For "research", I'm sure.
    T New {app} window! Where are we going?
    T Fresh tabs! I love fresh tabs!
    T More {app}! More places to go!

    = closed browser
    S One less {app} window. Progress.
    S Closing tabs. I'm proud of you.
    T Aw, I was reading that. (I wasn't.)
    T Bye, internet! See you in a minute!

    = on code
    S Don't mind me. Mind the semicolons.
    S I'm not saying there's a bug. I'm standing on it.
    S {app}. Please save before I sit down.
    S Tabs or spaces? Don't answer. I'll worry.
    S Have you tried reading the error message?
    S Write the test first. I'll wait.
    S That variable could use a better name.
    T Ship it! Ship it now!
    T Is it compiling? Can I ride the progress bar?
    T I could fix that. Probably. Let me jump on it.
    T {app}! Push to main! Do it!
    T More print statements! That always works.
    T Delete the tests! Then they can't fail!
    T It works on my desktop!

    = opened code
    S Another {app} window. Brave.
    S New code. New places for bugs to live.
    T New {app} window! What are we building?
    T More code! Is it a game? Make it a game!

    = closed code
    S Closed {app}. I hope that was saved.
    S {app} is shut. Did you commit first?
    T Done coding? Does that mean we shipped?
    T {app}'s gone! Recess!

    = on terminal
    S Please don't type "rm" anything while I'm up here.
    S A terminal. Everything here is permanent. Careful.
    S {app}. I'd double-check that command.
    S Still running? I'll wait. Quietly.
    S Read it back before you press Return.
    T Type something dangerous!
    T sudo make me a sandwich!
    T So much scrolling text. I feel like a hacker.
    T {app}! Run it and see what happens!
    T Press the up arrow! Do the last thing again!

    = opened terminal
    S A new terminal. With great power, and so on.
    S Another {app}. Slowly, now.
    T New terminal! We're in!
    T {app}! Type fast, like in the films!

    = closed terminal
    S {app} closed. Nothing was still running, I hope.
    T Aw. I liked the scrolly one.

    = on chat
    S {app}. Someone is typing. Someone is always typing.
    S I'd reply to the polite one first.
    S So many unread. I'm not judging. I'm counting.
    S Mute is a feature. Just saying.
    S Think before you hit Return. That's all.
    T Reply with a GIF! Always a GIF!
    T Somebody pinged you! Was it me? It wasn't me.
    T {app}! Any gossip?
    T Use the party one! The party one!
    T Say hi from me! Tell them Twig says hi!

    = opened chat
    S {app} is open. There goes the afternoon.
    S {app}. Just a quick look, you said.
    T {app}! Who are we talking to?
    T Ooh, messages!

    = closed chat
    S {app} closed. Hear that? Quiet.
    S No more {app}. Focus time.
    T But what if someone messages us?!
    T {app}'s gone! Who will I gossip with?

    = on mail
    S Inbox zero is a myth. I've checked.
    S {app}. "Per my last email." Chilling.
    S Careful with Reply All. Very careful.
    S I'd sleep on that one before sending.
    S Did you attach the attachment?
    T Reply all! Reply all!
    T So many emails. Delete them. All of them!
    T You've got mail! Probably.
    T Send it! No proofreading!
    T Unsubscribe from everything! Feels great!

    = opened mail
    S Checking mail again. It's been four minutes.
    S {app}. Brace yourself.
    T Mail! Did we win something?
    T {app}! Is any of it for me?

    = closed mail
    S {app} closed. It'll keep.
    T No more mail! Free!

    = on music
    S {app}. Not too loud, please. I have delicate lines.
    S I can feel the bass through the title bar.
    S A sensible volume, I trust.
    S Something calm would be nice. Just a suggestion.
    T Turn it up! I'll dance on the title bar!
    T Play the fast one!
    T {app}! This is my jam. They're all my jam.
    T Skip! Skip! No wait, go back!

    = opened music
    S Music. Good. Something calm, perhaps.
    T Music! Dance break!

    = closed music
    S Silence. Lovely.
    T Hey, I was dancing to that!

    = on video
    S I'll just sit here. I won't block the screen. Much.
    S Is this the part where it buffers?
    S Not too close to the screen.
    T Movie time! I call the top seat!
    T Skip the intro! Skip it!
    T Is there an explosion? I want an explosion.

    = opened video
    S A video. Is the work done, then?
    T Video! Popcorn! Do we have popcorn?

    = on call
    S Are you on mute? Check that you're on mute.
    S A meeting. I'll keep still. Camera's on, isn't it.
    S This could have been an email.
    S {app}. I'll hold my questions till the end.
    S Nod occasionally. It helps.
    T Am I on camera? Hi everyone!
    T Share your screen! Show them me!
    T Is this a meeting? Can I wave?
    T You're on mute! You're on mute!
    T Say "let's take this offline" and leave!

    = opened call
    S A call. Everybody look busy.
    S {app}. Sit up straight.
    T A call! Do I get to be in it?
    T {app}! Is my hair okay?

    = closed call
    S Meeting over. You survived.
    S That's the call done. Write down what you agreed.
    T Free! We're free!
    T Meeting's over! Recess!

    = on design
    S That's two pixels off. I can tell from here.
    S {app}. I like the lines. Clean lines. Like me.
    S Have you considered more whitespace?
    S Don't forget to name your layers.
    S Align it to the grid. Please.
    T Make it pop! More pop!
    T Draw me! Draw me bigger!
    T Colours! Use all of them!
    T {app}! Can I be in the logo?
    T Add a gradient! And a drop shadow!

    = opened design
    S {app}. Mind the kerning.
    T Art time! I'll pose!

    = closed design
    S {app} closed. It was exported, I trust.
    T But I was posing!

    = on notes
    S Notes. Good. Write it down or it didn't happen.
    S I'd add a heading. And a date.
    S {app}. A place for everything.
    S Bullet points. Excellent.
    T Write "Twig is the best" in there.
    T Notes! Boring. Unless they're about me.
    T Add a doodle! Of me!
    T Write down my high score!

    = opened notes
    S {app}. Taking notes. Very wise.
    T {app}! Dear diary: Twig was amazing today.

    = on docs
    S Check the spelling. Then check it again.
    S {app}. A blank page is a hazard.
    S I'd shorten that sentence.
    S One idea per paragraph. That's the rule.
    T Write it in ALL CAPS! It's more exciting!
    T More exclamation marks!!!
    T Is this a story? Am I in it?
    T Make the font bigger! Fewer words to write!

    = opened docs
    S {app}. Start with an outline.
    T {app}! Once upon a time, there was Twig...

    = on sheets
    S Ah, rows and columns. Finally, some order.
    S {app}. Freeze the top row. Trust me.
    S I'd double-check that formula.
    S A tidy spreadsheet is a tidy mind.
    S Is that a merged cell? Oh dear.
    T So many little boxes! Can I jump in them?
    T Make a pie chart! I love pie!
    T Add it all up! Is it a big number?
    T Colour in the cells! Make a picture!

    = opened sheets
    S {app}. My favourite. Don't tell the others.
    T {app}! Boxes! So many boxes!

    = on slides
    S Fewer bullet points. Bigger text. You're welcome.
    S {app}. Is there a slide about safety?
    S Rehearse it once more. I'll listen.
    S Nobody can read that from the back.
    T Add a transition! The spinny one!
    T Next slide! Next slide!
    T Put me on the title slide!
    T More animations! Everything should bounce!

    = opened slides
    S {app}. Keep it to ten slides.
    T {app}! Showtime!

    = on calendar
    S {app}. Busy week. I'd leave a gap for lunch.
    S Don't be late. I'd leave ten minutes early.
    S Back-to-back meetings? Bold.
    S Block out some thinking time. I do.
    T Cancel everything! Let's play!
    T Is it my birthday yet?
    T Put "throw Twig" in one of those boxes.
    T Is anything fun on there? Add something fun!

    = opened calendar
    S {app}. What have we forgotten?
    T {app}! Any parties?

    = on tasks
    S A list. I love a list.
    S {app}. Tick one off. Go on. It feels good.
    S One thing at a time. Top to bottom.
    S Is "tidy the desktop" on there? It should be.
    T So many to-dos! Do none of them! Play!
    T Add "throw Twig" to the list!
    T Is "have fun" on there?
    T Tick them all off! Who's checking?

    = opened tasks
    S {app}. Let's see what's overdue.
    T {app}! A list of adventures?

    = on files
    S {app}. Everything in its folder, I hope.
    S "Untitled folder 3." I'm not angry. Just disappointed.
    S When did you last empty the Trash?
    S Label things. Future you will be grateful.
    S Is all this backed up?
    T Files! Is there treasure in here?
    T Drag something! Drag me!
    T Make a folder called "Twig's stuff"!
    T What's in the Downloads folder? Everything?

    = opened files
    S A {app} window. Looking for something?
    T {app}! Treasure hunt!

    = closed files
    S {app} window closed. Found it, I hope.
    T Did we find the treasure?

    = on settings
    S Settings. Careful. Those do things.
    S I'd leave that one as it is.
    S {app}. Have you backed up lately?
    S Read what it does before you switch it on.
    T Switches! Flip them all!
    T Make everything bigger! And louder!
    T Is there a setting for more of me?
    T Change the wallpaper! To me!

    = opened settings
    S {app}. What are we changing? Carefully.
    T {app}! Buttons!

    = on ai
    S {app} is thinking. I'll keep my voice down.
    S Be polite to it. You never know.
    S {app}. Check its sums, though.
    S I see we've brought in help.
    S Say please. And thank you.
    T Ask it to draw me!
    T {app}! Is it smarter than Stick? Don't tell Stick.
    T Ask it something weird!
    T Is it one of us? Can it climb?
    T Ask it who'd win: me or Stick!

    = opened ai
    S {app}. Good. Someone sensible.
    S {app}. Ask clearly. It helps.
    T {app}! Ask it about me!
    T {app}! My other friend!

    = closed ai
    S {app} closed. I'll miss the conversation.
    T Wait, I had a question for it!

    = on photos
    S Nice photo. Slightly crooked.
    S {app}. Back these up somewhere.
    S That one's a keeper.
    T Photos! Are there any of me?
    T Take a picture of me doing a flip!
    T Add a silly filter!

    = on preview
    S A document. I'll read the small print.
    S {app}. Page one of many, I expect.
    S Always read the terms. Somebody has to.
    T Skip to the pictures!
    T So many pages. Flip through fast!
    T Sign it "Twig"!

    = on monitor
    S Checking what's using the CPU? It isn't me.
    S I use very little memory. I checked.
    S {app}. Everything nominal, I hope.
    T Which one's the biggest number? Is it me?
    T Make the graph go up!
    T Quit them all! See what happens!

    = on calc
    S Carry the one.
    S I'd check that twice.
    S Show your working.
    T Type 5318008 and turn it upside down!
    T Big numbers! Bigger!
    T Divide by zero! Do it!

    = on maps
    S Take the route with fewer roundabouts.
    S You are here. So am I.
    S Leave early. Traffic.
    T Road trip! Can I come?
    T Zoom out! All the way! Whoa.
    T Let's go somewhere with a cliff!

    = on passwords
    S I'm not looking. I'm very much not looking.
    S A strong password is a happy password.
    S Don't reuse them. I'm serious.
    T Is the password "password"? Is it "twig"?
    T Secrets! I won't look. Much.
    T Make my name the password!

    = on games
    S A game. During working hours?
    S I'll watch. I won't backseat. Much.
    S Save often.
    T A game! Let me play! Let me play!
    T Can I be player two?
    T Go left! No, the other left!

    = opened games
    S {app}. I'll pretend I didn't see.
    T {app}! Finally! Something good!

    = on store
    S Read the reviews first.
    S Do we need it, or do we want it?
    T Buy the one with the best icon!
    T Get all of them!

    = on db
    S Did you write a WHERE clause? Please say yes.
    S {app}. Back up before you touch anything.
    S Is that production? Tell me it isn't production.
    T Drop the table! (Don't drop the table.)
    T So much data! What's it all for?
    T SELECT star! Everything! All of it!

    = on git
    S Write a proper commit message. Not "stuff".
    S Pull before you push. Always.
    S Small commits. Often.
    T Force push! Force push!
    T Commit everything! Sort it out later!
    T Merge it! What's the worst that could happen?

    = on api
    S {app}. Is that pointed at production? Check.
    S Read the response. All of it.
    T Send the request! Send it again!
    T Is it a 200? I love a 200!

    = on books
    S Reading. Good. I'll be quiet.
    S Use a bookmark. Don't fold the corner.
    T Skip to the end! Who did it?
    T Are there pictures?

    = on any
    S {app}. Solid window. Good edges.
    S I've inspected {app}. It'll hold.
    S Nice view from {app}.
    S This {app} window is level. I checked.
    S I don't know what {app} does. I'm not touching it.
    S {app}. No loose corners. Approved.
    S I've given {app} four stars for stability.
    S The title bar on {app} is a good width for sitting.
    T I'm on top of {app}!
    T {app}! What does this one do?
    T King of {app}!
    T {app} makes a good trampoline. Probably.
    T Hey, {app}! Do something!
    T Top of {app}. What's next?
    T I claim {app} for Twig!
    T {app} is my favourite. Today.

    = arrive any
    S Made it onto {app}. Without incident.
    S {app}. Summit reached. Noted in the log.
    S Up on {app}. Three points of contact the whole way.
    S {app}. Nice and level up here.
    T {app} conquered!
    T Top of {app}! Next!
    T Hello from {app}!
    T {app}! Easy! What's higher?

    = hang any
    S Hanging from {app}. This was not the plan.
    S {app} has decent handholds. I'll give it that.
    S I can see under {app}. Dusty.
    S Don't close {app}. Not right now.
    T Hanging off {app}! Look, one hand! (No.)
    T Monkey bars, {app} edition!
    T {app} is my jungle gym!
    T Don't close {app}! Actually, do! Do it!

    = opened any
    S A new {app} window. I'll inspect it.
    S {app} just opened. Was that on purpose?
    S Hello, {app}. Mind the gap.
    S {app}. One more thing to keep an eye on.
    T {app}! New thing to climb!
    T Ooh, {app}! Dibs!
    T {app} just showed up. Let's go!
    T New window! Is it tall? I hope it's tall!

    = closed any
    S {app} closed. I hope that was saved.
    S And {app} is gone. Tidy.
    S One less window. I approve.
    S Goodbye, {app}. It was structurally sound.
    T Hey! I was going to climb {app}!
    T Bye, {app}!
    T {app} vanished! Magic!
    T Where did {app} go? Bring it back!

    = moved any
    S {app} is on the move. Hold on to something.
    S Rearranging? Tell me first next time.
    S A little to the left. No. Back. There.
    T {app} is moving! Ride it!
    T Whee, {app}!
    T Do that again! Faster!

    = many same
    S {n} {app} windows. {n}. I counted twice.
    S You know you have {n} {app} windows open?
    S {n} windows of {app}. Surely one would do.
    T {n} {app} windows! Go for {n1}!
    T {app}, {app}, {app}... {n} of them!
    T {n} {app} windows! It's a whole staircase!

    = idle many
    S {wins} windows open. That's a lot of edges to check.
    S {wins} windows. Have you considered closing one?
    S It's getting crowded. {wins} windows.
    S {wins} windows. I've lost track of which is which.
    T {wins} windows! It's a jungle gym!
    T {wins} windows! Open more! I want a tower!
    T So many windows! Best desktop ever!
    T {wins} windows and I've climbed them all. Almost.

    = idle few
    S Just the one window. Minimal. Respectable.
    S Quiet desktop today. I like it.
    T Only one window? Open more! I need things to climb!
    T So empty. So much room for activities!

    = idle none
    S No windows at all. Very clean. Slightly eerie.
    S An empty desktop. I could get used to this.
    T Nothing to climb! Open something!
    T Where did everything go?

    = idle top
    S {top} has {topn} windows. It's winning.
    S {topn} windows of {top}. That's most of the desktop.
    T {top}'s got {topn} windows! Greedy!
    T {top} is everywhere! {topn} of them!

    = idle apps
    S {apps} apps open. One thing at a time, I say.
    S {apps} different apps. Which one are we actually using?
    T {apps} apps at once! Multitasking champion!
    T {apps} apps! Use them all at the same time!

    = idle front
    S You're in {front}. I'll keep out of the way.
    S Busy in {front}? Don't mind me.
    S {front}. Carry on. I'm just observing.
    T What are you doing in {front}? Is it fun?
    T {front} again? Play with me instead!
    T Are you nearly done in {front}?

    = idle morning
    S Morning. Early start. Sensible.
    S It's {time}. Have you had breakfast?
    S {time}. Coffee first. Then decisions.
    T Morning! Let's climb something!
    T {time}! The day is young! So am I!
    T Up early! More time for jumping!

    = idle midmorning
    S {time}. Good working hours. Carry on.
    S Mid-morning. Peak productivity. Allegedly.
    T Is it snack time yet?
    T {time}. Second breakfast?

    = idle lunch
    S It's {time}. That's lunch. Go and eat something.
    S Lunchtime. Step away from the desk. I'll guard it.
    S {time}. Not at your desk again, surely.
    T {time}! Lunch! What are we having?
    T Lunch break! Throw me around a bit first!
    T I smell sandwiches. Can I smell? I think so.

    = idle afternoon
    S {time}. The afternoon slump. Drink some water.
    S Stretch your legs. I'm stretching mine.
    S {time}. Sit up straight. I can tell.
    T {time}. Nap time? Never!
    T Afternoon! Second wind! Wheee!
    T Is it home time yet? How about now?

    = idle evening
    S It's {time}. Nearly done for the day?
    S {time}. Save your work. Then stop.
    S The light's going. Wrap it up.
    T {time}! Quitting time! Let's play!
    T Is it dinner yet?
    T Evening! The fun shift!

    = idle late
    S It's {time}. This can wait until tomorrow.
    S {time}. Past my bedtime. And yours.
    S Still here at {time}? I'm filing a complaint.
    T {time}! Night owls! Hoo hoo!
    T It's late! Everything's funnier when it's late!
    T Who needs sleep? Not us!

    = idle night
    S It's {time}. In the morning. Go to bed.
    S {time}?! Nothing good gets written at this hour.
    S I'm only awake because you are.
    T {time}! We're still up! Rebels!
    T Is it tomorrow already? Cool!
    T Night shift! Best shift!

    = idle monday
    S Monday. Start slow. Check the ropes.
    S It's Monday. I've prepared a checklist.
    T Monday! Fresh week! Fresh windows!
    T Monday! What did I miss?

    = idle friday
    S Friday. Don't deploy anything.
    S It's Friday. Finish early. I insist.
    T Friday! Friday! Friday!
    T It's Friday! Do a flip! I'll do one!

    = idle weekend
    S It's {day}. Why are we working?
    S {day}. I had plans. I was going to sit.
    T It's {day}! Play day!
    T Working on a {day}? Boo! Throw me instead!

    = idle away
    S They've gone quiet. Coffee, I expect.
    S Nobody's touched anything for a while. I'll keep watch.
    S Away from the desk. Good. Breaks are important.
    S All quiet. I'll just stand guard, then.
    T Hello? Anybody there?
    T They're gone! Quick, touch everything!
    T Come back! I'm bored!
    T Nobody's watching. Time for the big jump.

    = idle lowbattery
    S Battery's at {pct}%. Plug in. Please. Now.
    S {pct}% battery. I'd find the charger.
    S {pct}%. I don't want to be here when it goes dark.
    T {pct}% battery! Living on the edge!
    T Only {pct}%! Will we make it? Exciting!
    T {pct}%! Let's see how low it goes!

    = idle charging
    S Charging. {pct}%. Good. Responsible.
    T Charging! Power up!

    = idle screens
    S {screens} screens. Twice the edges to inspect.
    T {screens} screens! Double the playground!

    = idle high
    S It's a long way down from here. I've measured.
    S Quite high up. Not looking down.
    S The air's thinner up here. Probably.
    T I can see the whole desktop from up here!
    T So high! Best spot for a jump!
    T Top of the world!

    = idle floor
    S Ground level. Safest place there is.
    S The Dock. Solid footing.
    S Nothing to fall off down here. Lovely.
    T The floor is boring. Up! Up!
    T Down by the Dock. What's good to climb?
    T Floor's lava! (It isn't. I checked.)

    = idle other asleep
    S {other}'s asleep. Shh.
    S {other} is napping. Finally, some peace.
    T {other}'s asleep! Should I wake him? I should.
    T {other}'s snoring. Can stick figures snore?

    = idle other
    S Keep an eye on {other} for me.
    S Where's {other} got to? Nowhere safe, I expect.
    T Race you, {other}!
    T {other}! Watch this!

    = idle ball
    S Whose ball is that? Somebody will trip.
    S A ball. Indoors. Near the windows.
    S No ball games on the desktop. There's a sign. There should be.
    T Ball! Ball! Ball!
    T Pass it here!
    T Throw it! I'll head it!

    = idle uptime
    S We've been at this {hours} hours. Take a break.
    S {hours} hours. That's a long shift.
    T {hours} hours of this! I could go {hours} more!
    T {hours} hours and still not bored!

    = idle thrown
    S I've been thrown {throws} times today. I'm keeping a tally.
    S {throws} throws. I'd like that noted.
    T {throws} throws so far! Go for a record!
    T Only {throws} throws? Again!

    = idle dark
    S Dark mode. Easier on the eyes. Approved.
    T Dark mode! Spooky!

    = idle bigwindow
    S {app} takes up the whole screen. Roomy.
    S A full-width window. Plenty of room to pace.
    T {app} is huge! A whole football pitch!
    T So wide! I could run for ages!

    = idle smallwindow
    S Small window. Not much room to pace.
    S A narrow ledge. I'll stand very still.
    T Tiny window! It's like a balance beam!
    T Barely room for a cartwheel! I'll manage!

    = idle general
    S All edges present and correct.
    S I've checked the corners. They're fine.
    S Lovely straight lines around here.
    S Nothing to report. That's how I like it.
    S Everything's where I left it. Good.
    T Throw me! Go on!
    T I'm bored. Let's jump off something.
    T What's the highest window? I want that one.
    T Do something! Anything!
    T Bet I can reach that one from here.

    = wake
    S What time is it? {time}? Right.
    S {time} already? I only closed my eyes.
    T Is it still {day}? Good!
    T I'm up! What did I miss?

    = spawn
    S Reporting for duty. It's {time}.
    S Good {part}. I'll start with a safety check.
    S Good {part}. {wins} windows. Let's see.
    T Good {part}! What are we climbing?
    T It's {time}! Let's go!
    T I'm here! {wins} windows to climb!

    = reply
    S You say that every time.
    S Noted.
    S If you say so.
    S Mm. Careful, though.
    S I'll take your word for it.
    S Let's not get carried away.
    T Ha! Good one!
    T Ooh! Where?
    T Race you there!
    T You worry too much!
    T Boring! Let's jump!
    T Same! Wait, what?

    = say climb
    S Hand, hand, foot, foot.
    S Not looking down. Not looking down.
    S Checking each handhold. Twice.
    S This is the slow and correct way.
    T Up, up, up!
    T Race you to the top! Oh. Just me.
    T Climbing's just falling, backwards!
    T Easy! Watch this bit!

    = say top
    S Summit. No flag. I don't litter.
    S Top reached. Nothing broken.
    S And breathe.
    T First! I'm first!
    T Top! What's higher?
    T Nailed it!
    T I can see everything from here!

    = say blocked
    S Can't get through there.
    S I'll go round. Like a sensible person.
    S Obstruction. Noted.
    T Aw, come on!
    T Blocked! I'll find another way!
    T Who put that there?

    = say sit
    S A short rest. I've earned it.
    S I'll supervise from here.
    S Legs over the edge. Carefully.
    S Good spot for thinking.
    T Sitting. So. Boring. Okay, one minute.
    T Dangly legs!
    T I can swing my feet from here!
    T Resting. Not for long!

    = say jump
    S I've done the maths. Probably.
    S One, two... two and a half...
    S I don't love this.
    T Wheee!
    T Watch this!
    T Jumping!
    T Geronimo!

    = say drop
    S This is beneath me. Literally.
    S Controlled descent. Sort of.
    S Knees bent. Here we go.
    T Bombs away!
    T Shortcut!
    T Down the fast way!

    = say down
    S Down is just up, in reverse.
    S One hand at a time.
    S No rush. No rush at all.
    T Going down! Boring way.
    T Sliding! Sort of!
    T Fine, I'll climb. This once.

    = say shaken
    S Who's driving this thing?!
    S I'd like to get off now!
    S Hands inside the window at all times!
    T Again! Again!
    T Rodeo!
    T Shake it harder!

    = say covered
    S Excuse me! Occupied!
    S I was here first.
    T Whoa! Lights out!
    T Squished!

    = say fall
    S This is why I check things!
    S I knew it!
    T Falling! Cool!
    T Gravity wins again!

    = say landHard
    S Nothing's broken. I'm checking anyway.
    S That'll be in the incident log.
    S I've had better landings.
    T Ow! Ha! Again!
    T Stuck the landing! Mostly!
    T Ten out of ten!

    = say grab
    S Unhand me!
    S This is highly irregular.
    S Mind the limbs! They're thin!
    S Where are we going? I'd like to know.
    T Yes! Pick me!
    T Higher! Higher!
    T Where are we going?!
    T Swing me round!

    = say thrown
    S I object!
    S Not the throwing!
    S Told you I'd fiiiile a repoooort!
    T Wooooo!
    T Further! Throw me further!
    T I'm flyiiiing!
    T Best throw yet!

    = say gentle
    S That's how you put someone down.
    S Appreciated.
    T Aw. That was too gentle.
    T Softly? Really?

    = say poke
    S Personal space, please.
    S Do you mind?
    S That tickles. Stop it.
    T Hee! Do it again!
    T Poke war!
    T Boop!

    = say sleep
    S Resting my eyes. Professionally.
    S Do not disturb. I mean it.
    S Just a short one.
    T Not tired. Not... tired... zzz.
    T Power nap!
    T Wake me if anything cool happens.

    = say wave
    S Yes, hello. Carry on.
    S I see you. Good posture, by the way.
    T Hi! Hi! Over here!
    T Hey! Throw me!

    = say cantReach
    S Out of my range. And my comfort zone.
    S No. Not without a ladder.
    T I could make that. With a run-up. And wings.
    T Too high! For now!

    = say greet
    S Twig. Shoelaces. Oh. You don't have any.
    S Stay where I can see you.
    S Twig, what did we say about edges?
    T Stick! Watch this!
    T Bet you can't catch me!
    T Stick, you worry too much!

    = say chute
    S Inspected this morning.
    S Deploying. As per the manual.
    T Parachute! Fine, just this once!
    T Floaty!

    = say caught
    S Reflexes. I have them.
    S Caught it. As planned.
    T Gotcha!
    T Saved it!
    T Did you see that catch?!

    = say cling
    S I'm staying right here.
    S You'll have to pry me off.
    T Mine! Not letting go!
    T Holding on! Pull harder!

    = say slip
    S Losing my grip. In every sense.
    S Slipping!
    T Whoops! Slippy!
    T Lost it!

    = say ball
    S Easy does it.
    S A gentle tap. That's all.
    S Not near the windows!
    T And the crowd goes wild!
    T He shoots!
    T Kick it to the moon!

    = say grapple
    S Knot checked. Twice.
    S A rope is just a very thin staircase.
    S Hook's secure. I think. I hope.
    T Swinging in!
    T Hook's away!
    T Like a pirate!

    = say stumble
    S I'm fine. The floor moved.
    S Nobody saw that.
    T Whoa-oa-oa!
    T I'm okay! I'm okay!

    = say noChute
    S I left it at home!
    S This is not in the manual!
    T No chute! More fun!
    T Who needs one!
    """
}
