import Foundation

/// A 16 by 16 character drawn by hand.
///
/// Legend: `.` empty, `O` outline, `B` body, `S` shaded body, `H` highlight,
/// `A` detail colour, `e` eye, `m` mouth, `L` left leg, `R` right leg.
struct SpriteTemplate {
    static let size = 16

    let rows: [[Character]]

    init(_ lines: [String]) {
        rows = lines.map(Array.init)
    }

    func cell(_ column: Int, _ row: Int) -> Character {
        guard row >= 0, row < rows.count, column >= 0, column < rows[row].count else { return "." }
        return rows[row][column]
    }

    static func template(for species: Species) -> SpriteTemplate {
        switch species {
        case .blob: return blob
        case .robot: return robot
        case .ghost: return ghost
        case .cat: return cat
        case .alien: return alien
        case .mushroom: return mushroom
        case .wizard: return wizard
        case .frog: return frog
        case .octopus: return octopus
        case .bear: return bear
        case .penguin: return penguin
        case .bunny: return bunny
        }
    }

    static let blob = SpriteTemplate([
        "................",
        "................",
        ".....OOOOOO.....",
        "...OOBBBBBBOO...",
        "..OBBHHBBBBBBO..",
        ".OBBHBBBBBBBBBO.",
        ".OBBBBBBBBBBBBO.",
        ".OBBeeBBBBeeBBO.",
        ".OBBeeBBBBeeBBO.",
        ".OBBBBBBBBBBBBO.",
        ".OBBBBBmmBBBBBO.",
        ".OSBBBBBBBBBBSO.",
        "..OSSSSSSSSSSO..",
        "...OOOOOOOOOO...",
        "....LL....RR....",
        "....LL....RR....",
    ])

    static let robot = SpriteTemplate([
        ".......AA.......",
        ".......OO.......",
        "..OOOOOOOOOOOO..",
        "..OBBBBBBBBBBO..",
        "..OBHHBBBBBBBO..",
        "..OBeeBBBBeeBO..",
        "..OBeeBBBBeeBO..",
        "..OBBBBBBBBBBO..",
        "..OBBmmmmmmBBO..",
        "..OOOOOOOOOOOO..",
        ".AOSBBBBBBBBSOA.",
        ".AOSBBAABBBBSOA.",
        "..OSSSSSSSSSSO..",
        "..OOOOOOOOOOOO..",
        "...LL......RR...",
        "...LL......RR...",
    ])

    static let ghost = SpriteTemplate([
        "................",
        "....OOOOOOOO....",
        "...OBBBBBBBBO...",
        "..OBHHBBBBBBBO..",
        "..OBHBBBBBBBBO..",
        "..OBeeBBBBeeBO..",
        "..OBeeBBBBeeBO..",
        "..OBBBBBBBBBBO..",
        "..OBBBBmmBBBBO..",
        "..OBBBBBBBBBBO..",
        "..OBBBBBBBBBBO..",
        "..OSBBBBBBBBSO..",
        "..OSSOSSSSOSSO..",
        "..OOO.OOOO.OOO..",
        "................",
        "................",
    ])

    static let cat = SpriteTemplate([
        "..OO........OO..",
        ".OBBO......OBBO.",
        ".OBABOOOOOOBABO.",
        ".OBBBBBBBBBBBBO.",
        ".OBHHBBBBBBBBBO.",
        ".OBeeBBBBBBeeBO.",
        ".OBeeBBBBBBeeBO.",
        ".OBBBBBAABBBBBO.",
        ".OBBBBmmmmBBBBO.",
        "..OBBBBBBBBBBO..",
        "..OSBBBBBBBBSO..",
        "..OSBBBBBBBBSO..",
        "..OSSSSSSSSSSO..",
        "..OOOOOOOOOOOO..",
        "...LL......RR...",
        "...LL......RR...",
    ])

    static let alien = SpriteTemplate([
        "..A..........A..",
        "..O..........O..",
        "...O........O...",
        "...OOOOOOOOOO...",
        "..OBBBBBBBBBBO..",
        ".OBBHHBBBBBBBBO.",
        ".OBeeeBBBBeeeBO.",
        ".OBeeeBBBBeeeBO.",
        ".OBBBBBBBBBBBBO.",
        "..OBBBBmmBBBBO..",
        "...OBBBBBBBBO...",
        "...OSBBBBBBSO...",
        "....OSSSSSSO....",
        "....OOOOOOOO....",
        "....LL....RR....",
        "....LL....RR....",
    ])

    static let mushroom = SpriteTemplate([
        "....OOOOOOOO....",
        "..OOAAAAAAAAOO..",
        ".OAAAHHAAAAAAAO.",
        ".OAAHHAAAABBAAO.",
        "OAAAAAAAAABBAAAO",
        "OAABBAAAAAAAAAAO",
        "OAABBAAAAAAAAAAO",
        ".OOOOOOOOOOOOOO.",
        "...OBBBBBBBBO...",
        "...OBeeBBeeBO...",
        "...OBeeBBeeBO...",
        "...OBBBmmBBBO...",
        "...OSBBBBBBSO...",
        "...OOOOOOOOOO...",
        "....LL....RR....",
        "....LL....RR....",
    ])

    static let wizard = SpriteTemplate([
        ".......OO.......",
        "......OAAO......",
        ".....OAAAAO.....",
        "....OAAHAAAO....",
        "...OAAAAAAAAO...",
        ".OOOOOOOOOOOOOO.",
        ".OAAAAAAAAAAAAO.",
        "..OOOOOOOOOOOO..",
        "..OBBBBBBBBBBO..",
        "..OBeeBBBBeeBO..",
        "..OBeeBBBBeeBO..",
        "..OBBBBmmBBBBO..",
        "..OSBBBBBBBBSO..",
        "..OOOOOOOOOOOO..",
        "...LL......RR...",
        "...LL......RR...",
    ])

    static let frog = SpriteTemplate([
        "................",
        "..OOOO....OOOO..",
        ".OBBBBO..OBBBBO.",
        ".OBeeBOOOOBeeBO.",
        ".OBeeBBBBBBeeBO.",
        ".OBBBBBBBBBBBBO.",
        "OBBHHBBBBBBBBBBO",
        "OBBHBBBBBBBBBBBO",
        "OBBBmmmmmmmmBBBO",
        "OBBBBBBBBBBBBBBO",
        ".OBBAAAAAAAABBO.",
        ".OSBAAAAAAAABSO.",
        "..OSSSSSSSSSSO..",
        "...OOOOOOOOOO...",
        "..LLL......RRR..",
        "..LLL......RRR..",
    ])

    static let octopus = SpriteTemplate([
        "................",
        "....OOOOOOOO....",
        "..OOBBBBBBBBOO..",
        ".OBBHHBBBBBBBBO.",
        ".OBHHBBBBBBBBBO.",
        ".OBBBBBBBBBBBBO.",
        ".OBBeeBBBBeeBBO.",
        ".OBBeeBBBBeeBBO.",
        ".OBBBBBBBBBBBBO.",
        ".OBBBBBmmBBBBBO.",
        ".OSBBBBBBBBBBSO.",
        "..OSSSSSSSSSSO..",
        ".OBBOBBOOBBOBBO.",
        ".OBAOBAOOABOABO.",
        ".OOOOOOOOOOOOOO.",
        "................",
    ])

    static let bear = SpriteTemplate([
        ".OOO........OOO.",
        "OBABO......OBABO",
        "OBBBOOOOOOOOBBBO",
        ".OBBBBBBBBBBBBO.",
        ".OBHHBBBBBBBBBO.",
        ".OBeeBBBBBBeeBO.",
        ".OBeeBBBBBBeeBO.",
        ".OBBBBAAAABBBBO.",
        ".OBBBBAmmABBBBO.",
        ".OBBBBAAAABBBBO.",
        "..OBBBBBBBBBBO..",
        "..OSBBBBBBBBSO..",
        "..OSSSSSSSSSSO..",
        "..OOOOOOOOOOOO..",
        "...LL......RR...",
        "...LL......RR...",
    ])

    static let penguin = SpriteTemplate([
        "................",
        "....OOOOOOOO....",
        "...OBBBBBBBBO...",
        "..OBHHBBBBBBBO..",
        "..OBeeBBBBeeBO..",
        "..OBeeBBBBeeBO..",
        "..OBBBAAAABBBO..",
        ".OOBBHHmmHHBBOO.",
        "OSOBHHHHHHHHBOSO",
        "OSOBHHHHHHHHBOSO",
        "OSOBHHHHHHHHBOSO",
        ".OOBHHHHHHHHBOO.",
        "..OSBHHHHHHBSO..",
        "..OOOOOOOOOOOO..",
        "...LLL....RRR...",
        "...LLL....RRR...",
    ])

    static let bunny = SpriteTemplate([
        "...OO......OO...",
        "..OBBO....OBBO..",
        "..OBAO....OBAO..",
        "..OBAO....OBAO..",
        "..OBBOOOOOOBBO..",
        ".OBBBBBBBBBBBBO.",
        ".OBHHBBBBBBBBBO.",
        ".OBeeBBBBBBeeBO.",
        ".OBeeBBBBBBeeBO.",
        ".OBBBBBAABBBBBO.",
        ".OBBBBBmmBBBBBO.",
        "..OBBBBBBBBBBO..",
        "..OSBBBBBBBBSO..",
        "..OOOOOOOOOOOO..",
        "...LL......RR...",
        "...LL......RR...",
    ])
}

/// What a character is doing, which decides how it moves.
enum SpriteMood: Equatable {
    case idle, thinking, talking, happy
}

/// One still of the animation, in whole sprite pixels so it stays crisp.
struct SpriteFrame: Equatable {
    /// Vertical shift in sprite pixels, negative is up.
    var lift = 0
    var blink = false
    /// -1 looks left, 0 ahead, 1 right.
    var look = 0
    /// 0 both feet down, 1 left foot up, 2 right foot up.
    var step = 0
    var mouthOpen = false

    static let still = SpriteFrame()

    /// The frame for a moment in time. `phase` keeps characters out of sync.
    static func at(time: Double, mood: SpriteMood, phase: Double) -> SpriteFrame {
        let t = time + phase * 7
        var frame = SpriteFrame()
        switch mood {
        case .idle:
            frame.lift = Int(t / 0.7) % 2 == 0 ? 0 : -1
            frame.blink = t.truncatingRemainder(dividingBy: 3.4) < 0.16
            let glance = Int(t / 1.3) % 6
            frame.look = glance == 2 ? -1 : glance == 4 ? 1 : 0
        case .thinking:
            let beat = Int(t / 0.2)
            frame.step = beat % 2 == 0 ? 1 : 2
            frame.look = (beat / 3) % 2 == 0 ? -1 : 1
            frame.blink = t.truncatingRemainder(dividingBy: 2.6) < 0.14
        case .talking:
            frame.mouthOpen = Int(t / 0.15) % 2 == 0
            frame.lift = Int(t / 0.45) % 2 == 0 ? 0 : -1
        case .happy:
            let hop = abs(sin(t * 7))
            frame.lift = -Int((hop * 3).rounded())
            frame.mouthOpen = true
            frame.step = hop > 0.5 ? 0 : (Int(t * 7 / .pi) % 2 == 0 ? 1 : 2)
        }
        return frame
    }
}
