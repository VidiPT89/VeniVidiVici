import SwiftUI

struct SpritePalette {
    let body: Color
    let shade: Color
    let light: Color
    let outline: Color
    let accent: Color
    let eye: Color
    let tongue: Color

    init(hue: Double, accentHue: Double) {
        body = Color(hue: hue, saturation: 0.60, brightness: 0.93)
        shade = Color(hue: hue, saturation: 0.70, brightness: 0.70)
        light = Color(hue: hue, saturation: 0.28, brightness: 1.0)
        outline = Color(hue: hue, saturation: 0.55, brightness: 0.20)
        accent = Color(hue: accentHue, saturation: 0.72, brightness: 0.96)
        eye = .white
        tongue = Color(red: 0.93, green: 0.33, blue: 0.47)
    }
}

enum SpriteRenderer {
    /// Draws a character into `rect`, snapping every pixel to whole points.
    static func draw(
        in context: inout GraphicsContext,
        rect: CGRect,
        species: Species,
        palette: SpritePalette,
        frame: SpriteFrame
    ) {
        let template = SpriteTemplate.template(for: species)
        let grid = SpriteTemplate.size
        let pixel = max(1, floor(min(rect.width, rect.height) / CGFloat(grid)))
        let originX = (rect.minX + (rect.width - pixel * CGFloat(grid)) / 2).rounded()
        let originY = (rect.minY + (rect.height - pixel * CGFloat(grid)) / 2).rounded()

        func fill(_ column: Int, _ row: Int, _ color: Color) {
            let square = CGRect(
                x: originX + CGFloat(column) * pixel,
                y: originY + CGFloat(row + frame.lift) * pixel,
                width: pixel,
                height: pixel
            )
            context.fill(Path(square), with: .color(color))
        }

        for row in 0..<grid {
            for column in 0..<grid {
                let cell = template.cell(column, row)
                switch cell {
                case ".":
                    continue
                case "O": fill(column, row, palette.outline)
                case "B": fill(column, row, palette.body)
                case "S": fill(column, row, palette.shade)
                case "H": fill(column, row, palette.light)
                case "A": fill(column, row, palette.accent)
                case "m":
                    fill(column, row, palette.outline)
                    if frame.mouthOpen, template.cell(column, row + 1) == "B" {
                        fill(column, row + 1, palette.tongue)
                    }
                case "e":
                    drawEye(column, row, template: template, palette: palette, frame: frame, fill: fill)
                case "L", "R":
                    let lifted = (cell == "L" && frame.step == 1) || (cell == "R" && frame.step == 2)
                    let isFoot = template.cell(column, row + 1) != cell
                    if !(lifted && isFoot) { fill(column, row, palette.outline) }
                default:
                    continue
                }
            }
        }
    }

    private static func drawEye(
        _ column: Int,
        _ row: Int,
        template: SpriteTemplate,
        palette: SpritePalette,
        frame: SpriteFrame,
        fill: (Int, Int, Color) -> Void
    ) {
        if frame.blink {
            let isLowerLid = template.cell(column, row + 1) != "e"
            fill(column, row, isLowerLid ? palette.outline : palette.body)
            return
        }
        var first = column
        while template.cell(first - 1, row) == "e" { first -= 1 }
        var last = column
        while template.cell(last + 1, row) == "e" { last += 1 }
        let width = last - first + 1

        let pupil: Int
        switch frame.look {
        case -1: pupil = first
        case 1: pupil = last
        default:
            if width % 2 == 1 {
                pupil = first + width / 2
            } else {
                // Even eyes cannot centre a pupil, so both look towards the nose.
                pupil = last < SpriteTemplate.size / 2 ? last : first
            }
        }
        fill(column, row, column == pupil ? palette.outline : palette.eye)
    }
}

/// An animated pixel character.
struct PixelAvatar: View {
    let species: Species
    let hue: Double
    let accentHue: Double
    var mood: SpriteMood = .idle
    var size: CGFloat = 96
    var animated = true
    var showsShadow = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(agent: Agent, mood: SpriteMood = .idle, size: CGFloat = 96, animated: Bool = true, showsShadow: Bool = true) {
        species = agent.species
        hue = agent.hue
        accentHue = agent.accentHue
        self.mood = mood
        self.size = size
        self.animated = animated
        self.showsShadow = showsShadow
    }

    init(species: Species, hue: Double, accentHue: Double, mood: SpriteMood = .idle, size: CGFloat = 96, animated: Bool = true, showsShadow: Bool = true) {
        self.species = species
        self.hue = hue
        self.accentHue = accentHue
        self.mood = mood
        self.size = size
        self.animated = animated
        self.showsShadow = showsShadow
    }

    var body: some View {
        Group {
            if animated && !reduceMotion {
                TimelineView(.periodic(from: .now, by: 1.0 / 14.0)) { timeline in
                    canvas(frame: SpriteFrame.at(
                        time: timeline.date.timeIntervalSinceReferenceDate,
                        mood: mood,
                        phase: hue
                    ))
                }
            } else {
                canvas(frame: .still)
            }
        }
        // The drawing area is taller than the layout box, so a hop is never cut off at the top.
        .frame(width: size, height: size + headroom)
        .frame(width: size, height: size, alignment: .bottom)
        .accessibilityHidden(true)
    }

    private var headroom: CGFloat {
        max(1, floor(size / CGFloat(SpriteTemplate.size))) * 3
    }

    private func canvas(frame: SpriteFrame) -> some View {
        Canvas(rendersAsynchronously: false) { context, canvasSize in
            let bounds = CGRect(x: 0, y: headroom, width: canvasSize.width, height: canvasSize.height - headroom)
            if showsShadow {
                let pixel = max(1, floor(canvasSize.width / CGFloat(SpriteTemplate.size)))
                let shrink = CGFloat(-frame.lift) * pixel
                let width = pixel * 10 - shrink * 1.6
                let shadow = CGRect(
                    x: (canvasSize.width - width) / 2,
                    y: canvasSize.height - pixel * 1.1,
                    width: width,
                    height: pixel
                )
                context.fill(Path(shadow), with: .color(.black.opacity(0.22)))
            }
            SpriteRenderer.draw(
                in: &context,
                rect: bounds,
                species: species,
                palette: SpritePalette(hue: hue, accentHue: accentHue),
                frame: frame
            )
        }
    }
}

/// Drifting, twinkling pixels behind the interface.
struct PixelBackdrop: View {
    var density = 70
    var intensity = 1.0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Theme.background, Theme.backgroundDeep],
                startPoint: .top,
                endPoint: .bottom
            )
            if reduceMotion {
                field(time: 0)
            } else {
                TimelineView(.periodic(from: .now, by: 1.0 / 12.0)) { timeline in
                    field(time: timeline.date.timeIntervalSinceReferenceDate)
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func field(time: Double) -> some View {
        let colors: [Color] = [Theme.gold, Theme.pink, Theme.mint, Theme.accent]
        let strength = (colorScheme == .dark ? 0.55 : 0.34) * intensity
        return Canvas { context, size in
            var generator = SeededGenerator(seed: 89)
            for index in 0..<density {
                let x = Double.random(in: 0...1, using: &generator)
                let y = Double.random(in: 0...1, using: &generator)
                let speed = Double.random(in: 0.3...1.2, using: &generator)
                let phase = Double.random(in: 0...6.28, using: &generator)
                let side = CGFloat(Int.random(in: 2...4, using: &generator))
                let twinkle = (sin(time * speed + phase) + 1) / 2
                let drift = (y + time * speed * 0.004).truncatingRemainder(dividingBy: 1)
                let square = CGRect(
                    x: (x * size.width).rounded(),
                    y: ((1 - drift) * size.height).rounded(),
                    width: side,
                    height: side
                )
                context.fill(
                    Path(square),
                    with: .color(colors[index % colors.count].opacity(strength * (0.15 + 0.85 * twinkle)))
                )
            }
        }
    }
}

struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed &* 0x9E3779B97F4A7C15 | 1
    }

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}

/// Block letters for the logo, 5 by 7 pixels each.
enum PixelFont {
    static let glyphs: [Character: [String]] = [
        "V": ["X...X", "X...X", "X...X", "X...X", ".X.X.", ".X.X.", "..X.."],
        "E": ["XXXXX", "X....", "X....", "XXXX.", "X....", "X....", "XXXXX"],
        "N": ["X...X", "XX..X", "XX..X", "X.X.X", "X..XX", "X..XX", "X...X"],
        "I": ["XXXXX", "..X..", "..X..", "..X..", "..X..", "..X..", "XXXXX"],
        "D": ["XXXX.", "X...X", "X...X", "X...X", "X...X", "X...X", "XXXX."],
        "C": [".XXXX", "X....", "X....", "X....", "X....", "X....", ".XXXX"],
    ]

    static func columns(for word: String) -> Int {
        max(0, word.count * 6 - 1)
    }
}

/// A word in block letters. `progress` from 0 to 1 pops the pixels in one by one.
struct PixelWord: View {
    let word: String
    let color: Color
    var pixel: CGFloat = 8
    var progress: Double = 1

    var body: some View {
        Canvas { context, _ in
            let total = Double(PixelFont.columns(for: word) + 7)
            for (index, character) in word.enumerated() {
                guard let glyph = PixelFont.glyphs[character] else { continue }
                for (row, line) in glyph.enumerated() {
                    for (column, mark) in line.enumerated() where mark == "X" {
                        let gridColumn = index * 6 + column
                        let order = Double(gridColumn + row) / total
                        let local = min(1, max(0, (progress - order * 0.7) / 0.3))
                        guard local > 0 else { continue }
                        let overshoot = local < 1 ? 1 + 0.35 * sin(local * .pi) : 1
                        let side = pixel * CGFloat(local * overshoot)
                        let centreX = (CGFloat(gridColumn) + 0.5) * pixel
                        let centreY = (CGFloat(row) + 0.5) * pixel
                        let shadow = CGRect(
                            x: centreX - side / 2 + pixel * 0.35,
                            y: centreY - side / 2 + pixel * 0.35,
                            width: side,
                            height: side
                        )
                        context.fill(Path(shadow), with: .color(Theme.pixelShadow.opacity(0.55)))
                        let square = CGRect(x: centreX - side / 2, y: centreY - side / 2, width: side, height: side)
                        context.fill(Path(square), with: .color(color))
                    }
                }
            }
        }
        .frame(
            width: CGFloat(PixelFont.columns(for: word)) * pixel + pixel * 0.4,
            height: 7 * pixel + pixel * 0.4
        )
        .accessibilityHidden(true)
    }
}
