# Desk Buddy

Stick and Twig from [stickman-toybox](https://github.com/3CordGuy/stickman-toybox), let loose on your Mac desktop. They walk along the bottom of the screen and the tops of your windows, climb up and down window sides, jump up to hang from a window's bottom edge and go hand over hand along it, jump between windows, sit with their legs over the edge, nap, and ride along when you drag a window (if you drag it too fast, they fall off). When a window near them opens, moves, comes to the front or closes, they stop what they're doing, look, say something, and usually go and try to climb it.

Pick one up by any limb and throw them about. Click one to poke it. Off their feet they are a real ragdoll: they dangle and swing from wherever you hold them, flail when thrown, and land on their feet, stagger a few steps, or end up in a heap and pick themselves up, depending on how fast and which way up they come down. On a long fall they sometimes open a parachute (Stick usually, Twig only now and then). Drag a window that one is hanging from or climbing and he swings from his hands as it moves; shake it and he loses his grip and is flung off (Twig holds on harder than Stick).

They catch hold of windows too. Dropped or flung past a window's side or bottom edge, they may grab it, swing from their hands with whatever speed they came in at, and then climb up (Twig catches most of what he passes, Stick fewer than half). Carry one gently past any window edge and a free hand may take hold of it (Stick, who would rather not be carried, does this most): keep pulling and his arm stretches until his fingers slip; let go and he stays on the window, hanging from its bottom edge, clinging to its side, or hauling himself up onto its top.

Now and then one of them gets out a grappling hook: he twirls it, throws it up to a window edge too high to reach any other way, gives the rope a tug, swings out under it and climbs hand over hand to the top (or, on a window's bottom edge, hangs there). Twig does it about three times as often as Stick. Close or cover the window while he is on the rope and he comes down with it.

**Drop a Ball** in the menu gives them a ball. It bounces on window tops and the floor, rolls, goes with the window it has come to rest on, and you can pick it up and throw it. They wander over and kick it when it is lying on whatever they are standing on, watch it while it is moving, head it if it drops on them, and get knocked staggering if you throw it hard at one. The same menu item takes it away again.

They talk about what is actually on your desktop. Standing on a browser window Stick wonders how many tabs is too many; on a terminal he asks you not to type `rm` anything while he is up there; Twig wants you to push to main. They notice when an app's window opens or closes, count your windows ("11 windows open. That's a lot of edges to check."), know what time it is and what day, tell you to plug in at 12% battery, and wonder where you have gone when the mouse has been still for a few minutes. If one passes a remark and the other is standing nearby, he may answer. There are about 700 lines, sorted by the kind of app (browser, code, terminal, chat, mail, calls, music, design, spreadsheets and twenty-odd more), and neither of them repeats a line until a good many others have gone by. Each speaks unprompted about once every minute or two (Twig more than Stick); **Speech Bubbles** in the menu turns it all off.

All of that comes from things any app may read without asking: which app a window belongs to and where the window is, the clock, the battery level, and how many seconds since the mouse or keyboard was last touched. Never a window's title and never what is in it, which would need the Screen Recording permission that the app does not ask for. Nothing is sent anywhere; the app makes no network connections.

It is meant to sit quietly in the background. The loop runs at 60 frames a second only while the physics is running or you are dragging one, at 30 while they walk or climb, and at 12 or fewer when they are standing about, sitting or asleep; window positions are checked five times a second rather than thirty unless something has just moved. Each buddy is drawn in a small layer of his own that is redrawn only when he has visibly changed. They rest between doing things, and speak rarely unless you play with them. On the Mac it was written on, that comes to roughly 3–8% of one core while they are moving about.

The first time it runs it shows a short welcome window saying what it is, what it needs and what it can see; **About Desk Buddy** in the menu opens it again. The menu bar icon (a climbing figure) turns each of them on or off, drops them by the pointer, drops a ball, turns speech bubbles off, pauses them, and quits.

## Build and run

Needs macOS 13 or later and the Xcode command line tools (`xcode-select --install`). No Xcode project, no dependencies.

    ./build.sh
    open "build/Desk Buddy.app"

The app is built for both Apple Silicon and Intel Macs. To send it to someone, `./package.sh` builds it and makes `dist/Desk Buddy <version>.dmg` (the app beside an Applications shortcut to drag it onto) and the same thing as a `.zip`, each with a note on how to open it: the app is not notarized, so the first time they have to allow it under System Settings → Privacy & Security → Open Anyway. The version is the one line in the `VERSION` file; it is stamped into the app, shown at the bottom of the menu, and used in the file names.

To start it at login, add `build/Desk Buddy.app` under System Settings → General → Login Items.

Window positions need no permission: they come from `CGWindowListCopyWindowInfo`, which gives window frames without Screen Recording access.

### Climbing inside windows

With **Climb Inside Windows** ticked in the menu, they also use edges inside windows: the bottom of a toolbar or tab bar is a shelf, and split-view dividers and the sides of panes are walls. This is what gives them somewhere to go when every window is maximised. It reads the layout (roles and frames only, never text) through the Accessibility API, so it needs you to allow Desk Buddy under System Settings → Privacy & Security → Accessibility. The app never asks for that by itself: until it is allowed the menu item reads **Climb Inside Windows (needs Accessibility…)** and they keep to window outlines; choose the item and it explains, then has macOS ask (macOS words its prompt as letting the app "control this computer"; Desk Buddy only reads). Once it is allowed, a line under the menu item says how many edges it has found. It works in apps that describe their layout to macOS, which most native apps do (Finder, Mail, Notes, Xcode, Terminal); browsers and apps built on web technology (Chrome, VS Code, Slack and the like) mostly don't, so there they keep to the window's outline. Only windows near a buddy are read, one at a time, every few seconds.

Out of the box the app is signed ad hoc, so macOS treats each rebuild as a new app and forgets the permission: after `./build.sh` you would have to remove Desk Buddy from the Accessibility list and allow it again. To stop that, run `./Tools/make-signing-cert.sh` once: it puts a self-signed code-signing certificate called "Desk Buddy Local Signing" in your login keychain, and `build.sh` signs with it whenever it is there, which gives the app the same identity at every build. It is for building on your own Mac only: it is not an Apple Developer ID and does not notarize anything, so other people still choose Open Anyway the first time. To remove it, delete the certificate and its private key in Keychain Access.

## How it works

| File | What's in it |
|---|---|
| `Sources/World.swift` | Reads the on-screen windows (front to back) and turns them into **ledges** (the visible parts of window tops, and each screen's floor above the Dock), **bars** (window bottoms, to hang from) and **walls** (the visible parts of window sides), plus whatever `UIScanner` found inside. Anything covered by a window in front is cut out. |
| `Sources/UIScanner.swift` | Walks a window's Accessibility tree on a background queue and returns the toolbar, divider and pane edges inside it. |
| `Sources/Ragdoll.swift` | His body when he is off his feet: eleven points joined by sticks (Verlet integration), with collisions against window tops, floors and screen edges, muscles that hold a pose without spinning him, a reflex that turns him feet down, and parachute drag. About 6 µs a frame. |
| `Sources/Buddy.swift` | One character: jumping and climbing, handing over to the ragdoll when carried, thrown or falling and deciding how he lands, riding a moving window, and `decide()`, which picks what to do next from what's reachable, weighted by personality and energy. |
| `Sources/Ball.swift` | The ball: bouncing, rolling and going to sleep when it stops, so it costs nothing lying still. Also the little `Sprite` protocol that lets the overlay draw it the same way as a buddy. |
| `Sources/Quips.swift` | **What they say about your desktop**: the lines, as plain text under headings (`= on browser`, `= idle lunch`, ...; `S` for Stick, `T` for Twig, `{app}` for the app's name), how an app's name is sorted into a kind, and how a line is chosen for the moment without repeating a recent one. |
| `Sources/Welcome.swift` | The welcome window shown on first launch and from **About Desk Buddy** in the menu: what it is, what it needs, and exactly what it can see. |
| `Tools/make-signing-cert.sh` | Makes the local signing certificate described under *Climbing inside windows*. |
| `Tools/icon.swift`, `Tools/make-icon.sh` | The app icon, drawn in code. `./Tools/make-icon.sh` regenerates `Resources/AppIcon.icns`. |
| `Sources/Persona.swift` | **Who they are**: speeds, how far they'll jump or drop, what they like doing, and everything they say. |
| `Sources/Skeleton.swift` | The stick figure: two-bone reaching for arms and legs, and the drawing (same ink colours and rounded joints as the toybox, plus a pale outline so they show up on dark windows). |
| `Sources/main.swift` | The see-through overlay (one per screen, above everything, click-through except right over a buddy) with a small layer per buddy, the loop and how fast it runs, the mouse and the menu bar menu. |

### Changing a personality

Edit `STICK` or `TWIG` in `Sources/Persona.swift`. `likes` multiplies how often an activity is picked (`climb`, `jump`, `drop`, `down`, `sitEdge`, `sleep`, `grapple`, `ball`, ...). `maxGap`, `maxUp` and `maxDrop` set how bold they are. `catchBar` is the chance of catching an edge flown past, `clingy` the chance a free hand grabs one while carried, `grip` how hard they hold on, `chute` how often the parachute opens. `lines` is what they say in each situation.

## Tests

Headless, on a made-up desktop, no windows touched:

    # 20 minutes each of Stick and Twig, with windows popping up beside them: do they notice, climb, get around, and never get stuck or leave the screen?
    # Then a maximised window with a toolbar and sidebar: do they reach the toolbar shelf and hang from the window in front?
    # Then 300 grabs and throws each, drops from five heights, hops off windows, throws among stacked windows and the drop-in at launch: do they always get up again, and how do they land?
    # Then a window dragged and shaken under one who is hanging from it or climbing it: does he swing, hold on through a slow drag, and come off a hard shake?
    # Then catching: dropped beside, flung at and tossed up past a window's edges, and carried across them by the head: does he catch them, let go when pulled, stay on when let go of, and always get down again?
    # Then the grappling hook to a window's top and bottom edge, with the window closed or dragged while he is on the rope; and the ball: bouncing, riding its window, being kicked, headed and thrown at them.
    # Then what they say: is every line sayable, are app names sorted into the right kind, and over half an hour on named windows do they talk about what's there without repeating themselves or talking all the time?
    swiftc -swift-version 5 -O -parse-as-library Sources/{Geometry,World,Persona,Skeleton,Ragdoll,Buddy,Ball,Quips}.swift Tests/sim.swift -o /tmp/sim && /tmp/sim

    # Every pose drawn at 4x into a PNG, on a light and a dark background
    swiftc -swift-version 5 -parse-as-library Sources/{Geometry,World,Persona,Skeleton,Ragdoll,Buddy,Ball,Quips}.swift Tests/gallery.swift -o /tmp/gallery && /tmp/gallery gallery.png

    # film strips of the physics: swung by a hand, thrown, a parachute, a stagger, a heap
    swiftc -swift-version 5 -parse-as-library Sources/{Geometry,World,Persona,Skeleton,Ragdoll,Buddy,Ball,Quips}.swift Tests/strip.swift -o /tmp/strip && /tmp/strip strip.png

Run the app with `DESKBUDDY_DEBUG=<folder>` set to save a picture of the ledges, walls and buddies every two seconds, along with each buddy's own layer as it is on screen, log what each one is doing, and write what each look inside a window found (app, element counts by role, edges) to `scan.log` there:

    DESKBUDDY_DEBUG=/tmp/db "build/Desk Buddy.app/Contents/MacOS/DeskBuddy"

The Caveat Brush font (OFL) comes from the toybox; its licence is in `Resources/`.
