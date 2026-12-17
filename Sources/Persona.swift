import AppKit

/// Situations someone might say something in.
enum Say: Hashable {
    case spawn, idle, climb, top, blocked, sit, jump, drop, down, shaken, covered, fall, landHard
    case grab, thrown, gentle, poke, sleep, wake, wave, greet
    case notice, moved, gone, cantReach
    case chute, noChute, stumble
    case caught, cling, slip
    case ball, grapple
    case hangOn, reply        // said only from the lines in Quips.swift
}

/// Who they are. Stick and Twig come from stickman-toybox.
struct Persona {
    let name: String
    let ink: CGColor
    let far: CGColor
    let tuft: Bool
    let pace: CGFloat        // walking speed, px/s
    let climb: CGFloat       // climbing speed, px/s
    let maxGap: CGFloat      // widest gap he'll jump across
    let maxUp: CGFloat       // highest he'll jump up
    let maxDrop: CGFloat     // furthest he'll jump down on purpose
    let likes: [String: CGFloat]   // how often he picks each activity; 1 is ordinary
    let flips: Double        // chance of a somersault on a long jump
    let lie: CGFloat         // how long he stays down after a fall
    let reach: CGFloat       // highest window bottom he'll jump up to hang from, above his feet
    let catchBar: Double     // chance of grabbing a window's bottom edge when flung past it
    let agile: CGFloat       // how well he gets his feet under him in the air; 1 is ordinary
    let softLand: CGFloat    // landing speed (px/s) he takes in his stride
    let hardLand: CGFloat    // landing speed that folds him up
    let chute: Double        // chance he opens a parachute on a long fall
    let grip: CGFloat        // how many times his own weight his hands will hold before they slip
    let clingy: Double       // chance a free hand grabs a window's edge as he's carried slowly past it
    let chatty: CGFloat      // how often he remarks on what's around him; 1 is about once every minute and a half
    let lines: [Say: [String]]
}

let STICK = Persona(
    name: "Stick", ink: hex("15211f"), far: hex("4a625c"), tuft: false,
    pace: 52, climb: 34, maxGap: 80, maxUp: 30, maxDrop: 150,
    likes: ["wander": 1, "idle": 1.3, "sitEdge": 1.5, "sitFlat": 1.2, "peek": 1.4, "sleep": 1.2,
            "wave": 0.8, "climb": 1, "jump": 0.35, "drop": 0.3, "down": 1.6, "monkey": 0.45, "ball": 0.7, "grapple": 0.6],
    flips: 0, lie: 1.35, reach: 85, catchBar: 0.45, agile: 0.8, softLand: 700, hardLand: 900, chute: 0.7, grip: 4.5, clingy: 0.75, chatty: 0.85,
    lines: [
        .spawn: ["Oh. A desktop.", "Where am I?", "Right. Let’s get organised."],
        .idle: ["So many windows.", "Is that a spreadsheet?", "Someone should tidy this desktop.",
                "Have you saved recently?", "That window’s been open for days.", "Quiet in here.",
                "I’m keeping an eye on things.", "Have you tried closing a few tabs?"],
        .climb: ["Carefully does it.", "Three points of contact.", "Up we go. Slowly."],
        .top: ["Made it. Obviously.", "Good view from up here.", "Nobody move this window.", "Very solid. Very sensible."],
        .blocked: ["Hm. Dead end.", "That’s in the way.", "No, thank you."],
        .sit: ["I’ll just sit here.", "Nice ledge.", "Mind if I watch?", "Don’t mind me."],
        .jump: ["Measured it twice.", "Here goes… something."],
        .drop: ["Ugh. Fine."],
        .down: ["The sensible way down.", "Carefully…"],
        .shaken: ["Whoa! Earthquake!", "Do NOT drag this one!", "I was standing on that!", "Steady. STEADY."],
        .covered: ["Hey! I was on that!", "Rude.", "Window on my head!"],
        .fall: ["Whoa—!", "Not again!"],
        .landHard: ["Ow.", "I’m fine. Mostly.", "I’ll be filing a report."],
        .grab: ["Put. Me. Down.", "I did not agree to this.", "Gently. GENTLY.", "Oh no. Oh no no no.", "Ask first!"],
        .thrown: ["Whyyyy!", "I’ll remember thiiiis!", "AAAAH!"],
        .gentle: ["Thank you.", "Much better.", "Feet first. Good."],
        .poke: ["Hey!", "Ask first!", "That’s my ribs.", "Fingerprints!"],
        .sleep: ["Five minutes.", "Wake me at lunch."],
        .wake: ["I wasn’t asleep.", "Where was I?"],
        .wave: ["Oh, hello.", "Hi. Busy?", "Don’t click anything weird."],
        .notice: ["Oh. A new window.", "Where did that come from?", "Hm. What’s in that one?"],
        .moved: ["Ah. Redecorating.", "Someone’s rearranging.", "Could you warn me first?", "That moved."],
        .gone: ["Where’d it go?", "And it’s gone.", "I was going to climb that."],
        .cantReach: ["Too high. Sensibly.", "I’m not jumping for that.", "Somebody lower that, please."],
        .greet: ["Twig, careful.", "Don’t jump off that.", "Afternoon, Twig.", "Twig, that’s too high."],
        .chute: ["Safety first.", "Packed it myself.", "This is the proper way down.", "Always carry one."],
        .noChute: ["No no no—!"],
        .caught: ["Got it. Got it.", "Phew.", "That was deliberate."],
        .cling: ["Not letting go.", "I'll just hold this.", "Put me down HERE."],
        .slip: ["My fingers!", "Fine. FINE."],
        .ball: ["A measured pass.", "Mind the windows.", "Keep it on the ground."],
        .grapple: ["I brought a rope. Obviously.", "Safety line. Attached.", "Tested to twice my weight."],
        .stumble: ["Whoa— whoa—", "Steady…", "I meant that."],
    ])

let TWIG = Persona(
    name: "Twig", ink: hex("2a3c96"), far: hex("7583bd"), tuft: true,
    pace: 70, climb: 48, maxGap: 170, maxUp: 60, maxDrop: 700,
    likes: ["wander": 1, "idle": 0.5, "sitEdge": 0.6, "sitFlat": 0.5, "peek": 0.6, "sleep": 0.6,
            "wave": 1.3, "climb": 1.5, "jump": 1.8, "drop": 1.4, "down": 0.35, "monkey": 1.6, "ball": 1.8, "grapple": 1.5],
    flips: 0.45, lie: 0.6, reach: 140, catchBar: 0.85, agile: 1.4, softLand: 800, hardLand: 1120, chute: 0.3, grip: 7, clingy: 0.35, chatty: 1.25,
    lines: [
        .spawn: ["WHEEE!", "New place! Hi!", "Ooh, windows to climb!"],
        .idle: ["Bored! Bored bored bored.", "Which window’s tallest?", "Race you to the top!",
                "I could jump that.", "This desktop needs a trampoline.", "Move a window! Go on!"],
        .climb: ["Up up UP!", "Watch this!", "Climbing time!"],
        .top: ["King of the window!", "TOP! I win!", "Look how high I am!"],
        .blocked: ["Aw, blocked!", "Who put that there?"],
        .sit: ["Swingy legs!", "Nice view!"],
        .jump: ["Watch THIS!", "Yeehaw!", "Bet I can make it!", "Hup!"],
        .drop: ["CANNONBALL!", "Geronimooo!", "WHEEE!"],
        .down: ["Boring way down…"],
        .shaken: ["EARTHQUAKE!", "Shake it more!", "Woo! Ride!"],
        .covered: ["Hey, I was on that!", "Ooh, a ceiling!"],
        .fall: ["Wheee—!", "Woah!"],
        .landHard: ["WORTH IT!", "Ha! Ow!", "Didn’t hurt!", "Did you hear that crunch? COOL!"],
        .grab: ["Uppies!", "Yes! Yes! Where to?", "Finally! My turn!", "Full speed, please!"],
        .thrown: ["WOOHOOOO!", "I’M A BIIIIRD!", "WHEEEEEE!", "CANNONBAAALL!"],
        .gentle: ["That’s it?", "Boooring.", "You call that a throw?"],
        .poke: ["Tag! You’re it!", "Hee!", "Again!"],
        .sleep: ["Just resting my eyes…", "Power nap!"],
        .wake: ["I’m up! I’m up!", "What did I miss?"],
        .wave: ["Hiii!", "Hey! Watch this!", "Throw me! Go on!"],
        .notice: ["Ooh! New window!", "What’s THAT?", "A new one! Dibs!"],
        .moved: ["Ooh, it moved!", "Do it again!", "Wait for me!", "Where’s it going?"],
        .gone: ["Hey! Bring it back!", "Aww, I wanted that one.", "Where’d it go?!"],
        .cantReach: ["So close!", "Lower it! Lower it!", "If I had a trampoline…"],
        .greet: ["Stick! Race you!", "Bet you can’t jump that!", "Stick, watch!"],
        .chute: ["Fine. Just this once.", "Floooating!", "Stick made me pack it."],
        .noChute: ["No chute! Watch!", "Chutes are for Stick!"],
        .caught: ["Caught it!", "Ha! Did you see that?", "One hand!"],
        .cling: ["Mine!", "Tug of war!"],
        .slip: ["Again!", "Whoops!"],
        .ball: ["GOAL!", "Mine! Mine!", "Top corner!", "Fetch!"],
        .grapple: ["Grappling hook!", "Going UP!", "Yee-haw!"],
        .stumble: ["Nailed it!", "Whoa whoa whoa!", "Totally on purpose!"],
    ])
