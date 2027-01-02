import Foundation

// MARK: - Font Awesome icon paths (web parity, Dec 30 2026)
//
// Noah's global icon rule (item 18): every icon in the native
// app is the Font Awesome icon the WEB app uses for that
// control. The web's picks are inline SVGs in home.js (the
// "fa-in" set: PLUSI / CHECKI / DLI / INFOI / BELLI / BOOKI /
// TRASHI / XMARKI / ELLIPSI / THUMBDOWNI / THUMBUI / FIREI,
// plus the 24x24 stroke glyphs the
// Coming Soon card bar and the gallery Save Image button use).
// The path data below is transcribed verbatim from home.js;
// KHFAIcon (FAIcons.swift) renders it natively. This file is
// Foundation-only so the parser is unit-tested.

struct KHFAIconDef {
    var viewW: Double
    var viewH: Double
    var path: String
    /// Stroke glyphs (24x24, fill none) instead of filled paths.
    var stroke: Bool = false
    var strokeWidth: Double = 1.8
}

enum KHFA {
    /// fa-plus (home.js PLUSI).
    static let plus = KHFAIconDef(viewW: 448, viewH: 512, path: "M256 80c0-17.7-14.3-32-32-32s-32 14.3-32 32l0 144L48 224c-17.7 0-32 14.3-32 32s14.3 32 32 32l144 0 0 144c0 17.7 14.3 32 32 32s32-14.3 32-32l0-144 144 0c17.7 0 32-14.3 32-32s-14.3-32-32-32l-144 0 0-144z")
    /// fa-check (home.js CHECKI).
    static let check = KHFAIconDef(viewW: 448, viewH: 512, path: "M438.6 105.4c12.5 12.5 12.5 32.8 0 45.3l-256 256c-12.5 12.5-32.8 12.5-45.3 0l-128-128c-12.5-12.5-12.5-32.8 0-45.3s32.8-12.5 45.3 0L160 338.7 393.4 105.4c12.5-12.5 32.8-12.5 45.3 0z")
    /// fa-arrow-down (home.js DLI).
    static let arrowDown = KHFAIconDef(viewW: 384, viewH: 512, path: "M169.4 470.6c12.5 12.5 32.8 12.5 45.3 0l160-160c12.5-12.5 12.5-32.8 0-45.3s-32.8-12.5-45.3 0L224 370.8 224 64c0-17.7-14.3-32-32-32s-32 14.3-32 32l0 306.7L54.6 265.4c-12.5-12.5-32.8-12.5-45.3 0s-12.5 32.8 0 45.3l160 160z")
    /// fa-info (home.js INFOI).
    static let info = KHFAIconDef(viewW: 192, viewH: 512, path: "M48 80a48 48 0 1 1 96 0A48 48 0 1 1 48 80zM0 224c0-17.7 14.3-32 32-32l64 0c17.7 0 32 14.3 32 32l0 224 32 0c17.7 0 32 14.3 32 32s-14.3 32-32 32L32 512c-17.7 0-32-14.3-32-32s14.3-32 32-32l32 0 0-192-32 0c-17.7 0-32-14.3-32-32z")
    /// fa-bell (home.js BELLI).
    static let bell = KHFAIconDef(viewW: 448, viewH: 512, path: "M224 0c-17.7 0-32 14.3-32 32l0 19.2C119 66 64 130.6 64 208l0 18.8c0 47-17.3 92.4-48.5 127.6l-7.4 8.3c-8.4 9.4-10.4 22.9-5.3 34.4S19.4 416 32 416l384 0c12.6 0 24-7.4 29.2-18.9s3.1-25-5.3-34.4l-7.4-8.3C401.3 319.2 384 273.9 384 226.8l0-18.8c0-77.4-55-142-128-156.8L256 32c0-17.7-14.3-32-32-32zm45.3 493.3c12-12 18.7-28.3 18.7-45.3l-64 0-64 0c0 17 6.7 33.3 18.7 45.3s28.3 18.7 45.3 18.7s33.3-6.7 45.3-18.7z")
    /// fa-bolt, solid (Font Awesome 6 path data). NOT a
    /// web-parity glyph: Noah directed it for the character
    /// page's powers button (build 99, Item 15 — "I like a
    /// white lightning bolt instead of the i"), where the
    /// web uses fa-info. Owner-directed divergence, kept to
    /// that one button.
    static let bolt = KHFAIconDef(viewW: 448, viewH: 512, path: "M349.4 44.6c5.9-13.7 1.5-29.7-10.6-38.5s-28.6-8-39.9 1.8l-256 224c-10 8.8-13.6 22.9-8.9 35.3S50.7 288 64 288H175.5L98.6 467.4c-5.9 13.7-1.5 29.7 10.6 38.5s28.6 8 39.9-1.8l256-224c10-8.8 13.6-22.9 8.9-35.3s-16.6-20.7-30-20.7H272.5L349.4 44.6z")
    /// fa-book (home.js BOOKI).
    static let book = KHFAIconDef(viewW: 448, viewH: 512, path: "M96 0C43 0 0 43 0 96L0 416c0 53 43 96 96 96l288 0c17.7 0 32-14.3 32-32s-14.3-32-32-32l-16 0 0-64 16 0c17.7 0 32-14.3 32-32l0-320c0-17.7-14.3-32-32-32L96 0zM64 416c0-17.7 14.3-32 32-32l208 0 0 64L96 448c-17.7 0-32-14.3-32-32z")
    /// fa-trash (home.js TRASHI).
    static let trash = KHFAIconDef(viewW: 448, viewH: 512, path: "M135.2 17.7L128 32 32 32C14.3 32 0 46.3 0 64S14.3 96 32 96l384 0c17.7 0 32-14.3 32-32s-14.3-32-32-32l-96 0-7.2-14.3C307.4 6.8 296.3 0 284.2 0L163.8 0c-12.1 0-23.2 6.8-28.6 17.7zM416 128L32 128 53.2 467c1.6 25.3 22.6 45 47.9 45l245.8 0c25.3 0 46.3-19.7 47.9-45L416 128z")
    /// fa-xmark (home.js XMARKI).
    static let xmark = KHFAIconDef(viewW: 384, viewH: 512, path: "M342.6 150.6c12.5-12.5 12.5-32.8 0-45.3s-32.8-12.5-45.3 0L192 210.7 86.6 105.4c-12.5-12.5-32.8-12.5-45.3 0s-12.5 32.8 0 45.3L146.7 256 41.4 361.4c-12.5 12.5-12.5 32.8 0 45.3s32.8 12.5 45.3 0L192 301.3 297.4 406.6c12.5 12.5 32.8 12.5 45.3 0s12.5-32.8 0-45.3L237.3 256 342.6 150.6z")
    /// fa-ellipsis-vertical (home.js ELLIPSI).
    static let ellipsisVertical = KHFAIconDef(viewW: 128, viewH: 512, path: "M64 360a56 56 0 1 0 0 112 56 56 0 1 0 0-112zm0-160a56 56 0 1 0 0 112 56 56 0 1 0 0-112zM120 96A56 56 0 1 0 8 96a56 56 0 1 0 112 0z")
    /// fa-thumbs-down (home.js THUMBDOWNI) — the rating row's
    /// Dislike glyph (Noah's pick, Dec 30: FA set 4).
    static let thumbsDown = KHFAIconDef(viewW: 512, viewH: 512, path: "M313.4 479.1c26-5.2 42.9-30.5 37.7-56.5l-2.3-11.4c-5.3-26.7-15.1-52.1-28.8-75.2l144 0c26.5 0 48-21.5 48-48c0-18.5-10.5-34.6-25.9-42.6C497 236.6 504 223.1 504 208c0-23.4-16.8-42.9-38.9-47.1c4.4-7.3 6.9-15.8 6.9-24.9c0-21.3-13.9-39.4-33.1-45.6c.7-3.3 1.1-6.8 1.1-10.4c0-26.5-21.5-48-48-48l-97.5 0c-19 0-37.5 5.6-53.3 16.1L202.7 73.8C176 91.6 160 121.6 160 153.7l0 38.3 0 48 0 24.9c0 29.2 13.3 56.7 36 75l7.4 5.9c26.5 21.2 44.6 51 51.2 84.2l2.3 11.4c5.2 26 30.5 42.9 56.5 37.7zM32 384l64 0c17.7 0 32-14.3 32-32l0-224c0-17.7-14.3-32-32-32L32 96C14.3 96 0 110.3 0 128L0 352c0 17.7 14.3 32 32 32z")
    /// fa-thumbs-up (home.js THUMBUI) — the rating row's Like.
    static let thumbsUp = KHFAIconDef(viewW: 512, viewH: 512, path: "M313.4 32.9c26 5.2 42.9 30.5 37.7 56.5l-2.3 11.4c-5.3 26.7-15.1 52.1-28.8 75.2l144 0c26.5 0 48 21.5 48 48c0 18.5-10.5 34.6-25.9 42.6C497 275.4 504 288.9 504 304c0 23.4-16.8 42.9-38.9 47.1c4.4 7.3 6.9 15.8 6.9 24.9c0 21.3-13.9 39.4-33.1 45.6c.7 3.3 1.1 6.8 1.1 10.4c0 26.5-21.5 48-48 48l-97.5 0c-19 0-37.5-5.6-53.3-16.1l-38.5-25.7C176 420.4 160 390.4 160 358.3l0-38.3 0-48 0-24.9c0-29.2 13.3-56.7 36-75l7.4-5.9c26.5-21.2 44.6-51 51.2-84.2l2.3-11.4c5.2-26 30.5-42.9 56.5-37.7zM32 192l64 0c17.7 0 32 14.3 32 32l0 224c0 17.7-14.3 32-32 32l-64 0c-17.7 0-32-14.3-32-32L0 224c0-17.7 14.3-32 32-32z")
    /// fa-fire (home.js FIREI) — the rating row's Love.
    static let fire = KHFAIconDef(viewW: 448, viewH: 512, path: "M159.3 5.4c7.8-7.3 19.9-7.2 27.7 .1c27.6 25.9 53.5 53.8 77.7 84c11-14.4 23.5-30.1 37-42.9c7.9-7.4 20.1-7.4 28 .1c34.6 33 63.9 76.6 84.5 118c20.3 40.8 33.8 82.5 33.8 111.9C448 404.2 348.2 512 224 512C98.4 512 0 404.1 0 276.5c0-38.4 17.8-85.3 45.4-131.7C73.3 97.7 112.7 48.6 159.3 5.4zM225.7 416c25.3 0 47.7-7 68.8-21c42.1-29.4 53.4-88.2 28.1-134.4c-4.5-9-16-9.6-22.5-2l-25.2 29.3c-6.6 7.6-18.5 7.4-24.7-.5c-16.5-21-46-58.5-62.8-79.8c-6.3-8-18.3-8.1-24.7-.1c-33.8 42.5-50.8 69.3-50.8 99.4C112 375.4 162.6 416 225.7 416z")
    /// fa-list-ul (FA 6.x solid) — Item C: the Library view
    /// toggle's "switch to List view" glyph (Noah's pick,
    /// Dec 30).
    static let listUl = KHFAIconDef(viewW: 512, viewH: 512, path: "M48 144a48 48 0 1 0 0-96 48 48 0 1 0 0 96zM192 64c-17.7 0-32 14.3-32 32s14.3 32 32 32l288 0c17.7 0 32-14.3 32-32s-14.3-32-32-32L192 64zm0 160c-17.7 0-32 14.3-32 32s14.3 32 32 32l288 0c17.7 0 32-14.3 32-32s-14.3-32-32-32l-288 0zm0 160c-17.7 0-32 14.3-32 32s14.3 32 32 32l288 0c17.7 0 32-14.3 32-32s-14.3-32-32-32l-288 0zM48 464a48 48 0 1 0 0-96 48 48 0 1 0 0 96zM96 256a48 48 0 1 0 -96 0 48 48 0 1 0 96 0z")
    /// fa-grip (FA 6.x solid) — Item C: the Library view
    /// toggle's "switch to Cover view" glyph (Noah's pick,
    /// Dec 30).
    static let grip = KHFAIconDef(viewW: 512, viewH: 512, path: "M88 96c22.1 0 40 17.9 40 40l0 48c0 22.1-17.9 40-40 40l-48 0c-22.1 0-40-17.9-40-40l0-48c0-22.1 17.9-40 40-40l48 0zM280 224l-48 0c-22.1 0-40-17.9-40-40l0-48c0-22.1 17.9-40 40-40l48 0c22.1 0 40 17.9 40 40l0 48c0 22.1-17.9 40-40 40zm192 0l-48 0c-22.1 0-40-17.9-40-40l0-48c0-22.1 17.9-40 40-40l48 0c22.1 0 40 17.9 40 40l0 48c0 22.1-17.9 40-40 40zm0 192l-48 0c-22.1 0-40-17.9-40-40l0-48c0-22.1 17.9-40 40-40l48 0c22.1 0 40 17.9 40 40l0 48c0 22.1-17.9 40-40 40zM280 288c22.1 0 40 17.9 40 40l0 48c0 22.1-17.9 40-40 40l-48 0c-22.1 0-40-17.9-40-40l0-48c0-22.1 17.9-40 40-40l48 0zM88 416l-48 0c-22.1 0-40-17.9-40-40l0-48c0-22.1 17.9-40 40-40l48 0c22.1 0 40 17.9 40 40l0 48c0 22.1-17.9 40-40 40z")
    /// The Coming Soon card bar's bell (home.js BELL, stroke).
    static let bellStroke = KHFAIconDef(viewW: 24, viewH: 24, path: "M6 17V11a6 6 0 0 1 12 0v6l1.5 2h-15zM10 21a2 2 0 0 0 4 0", stroke: true, strokeWidth: 1.8)
    /// The Coming Soon card bar's plus (home.js PLUS, stroke).
    static let plusStroke = KHFAIconDef(viewW: 24, viewH: 24, path: "M12 5v14M5 12h14", stroke: true, strokeWidth: 1.8)
    /// The gallery Save Image glyph (home.js saveBtn, stroke).
    static let saveImage = KHFAIconDef(viewW: 24, viewH: 24, path: "M12 4v11M7.5 10.5L12 15l4.5-4.5M5 19h14", stroke: true, strokeWidth: 1.8)
    /// The web's close glyph (home.js XI, stroke).
    static let xStroke = KHFAIconDef(viewW: 24, viewH: 24, path: "M6 6l12 12M18 6L6 18", stroke: true, strokeWidth: 2)
    static let undo = KHFAIconDef(viewW: 24, viewH: 24, path: "M5 12a7 7 0 1 1 2.1 5 M5 6.5V12h5.5", stroke: true, strokeWidth: 2)
    static let sort = KHFAIconDef(viewW: 24, viewH: 24, path: "M7 4v16m0 0-3-3m3 3 3-3M17 20V4m0 0-3 3m3-3 3 3", stroke: true, strokeWidth: 2)
    static let coverFlow = KHFAIconDef(viewW: 24, viewH: 24, path: "M5 7h14v14H5z M8 3h14v14", stroke: true, strokeWidth: 2)
    static let pencil = KHFAIconDef(viewW: 24, viewH: 24, path: "m15 5 4 4M4 20l4.5-1L20 7.5a2.1 2.1 0 0 0-3-3L5.5 16 4 20Z", stroke: true, strokeWidth: 2)
    static let clock = KHFAIconDef(viewW: 24, viewH: 24, path: "M20 12a8 8 0 1 0-16 0a8 8 0 1 0 16 0 M12 7.5V12l3 2", stroke: true, strokeWidth: 2)
    static let alert = KHFAIconDef(viewW: 24, viewH: 24, path: "M12 6v7M12 17.5v.1", stroke: true, strokeWidth: 2)
    static let share = KHFAIconDef(viewW: 24, viewH: 24, path: "M12 16V3M7.5 7.5L12 3l4.5 4.5M5 12v9h14v-9", stroke: true, strokeWidth: 2)
    static let previous = KHFAIconDef(viewW: 24, viewH: 24, path: "m15 5-7 7 7 7", stroke: true, strokeWidth: 2)
    static let next = KHFAIconDef(viewW: 24, viewH: 24, path: "m9 5 7 7-7 7", stroke: true, strokeWidth: 2)
    static let fill = KHFAIconDef(viewW: 20, viewH: 20, path: "M12 3h5v5M17 3l-5.5 5.5M8 17H3v-5M3 17l5.5-5.5", stroke: true, strokeWidth: 2)
    static let spread = KHFAIconDef(viewW: 24, viewH: 24, path: "M3 4h18v16H3z M12 4v16", stroke: true, strokeWidth: 2)
    static let gear = KHFAIconDef(viewW: 24, viewH: 24, path: "M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9c.26.6.85 1 1.51 1H21a2 2 0 1 1 0 4h-.09c-.66 0-1.25.4-1.51 1z M15 12a3 3 0 1 0-6 0a3 3 0 1 0 6 0", stroke: true, strokeWidth: 2)
}

/// One resolved (absolute) path command.
enum KHPathCmd: Equatable {
    case move(x: Double, y: Double)
    case line(x: Double, y: Double)
    case cubic(c1x: Double, c1y: Double, c2x: Double, c2y: Double, x: Double, y: Double)
    case quad(cx: Double, cy: Double, x: Double, y: Double)
    case arc(cx: Double, cy: Double, rx: Double, ry: Double,
             startDeg: Double, deltaDeg: Double)
    case close
}

/// A minimal SVG path parser covering the command set the
/// Font Awesome paths use (M/L/H/V/C/S/Q/T/A/Z, absolute and
/// relative, implicit repeats). Arcs are resolved to center
/// parameterization at parse time.
enum KHPathParser {
    static func parse(_ d: String) -> [KHPathCmd] {
        // Tokenize into command letters and numbers.
        var tokens: [Token] = []
        var i = d.startIndex
        let letters = "MmLlHhVvCcSsQqTtAaZz"
        while i < d.endIndex {
            let ch = d[i]
            if letters.contains(ch) {
                tokens.append(.cmd(ch))
                i = d.index(after: i)
            } else if ch == "," || ch.isWhitespace {
                i = d.index(after: i)
            } else {
                // A number: optional sign, digits, dot, exponent.
                var j = i
                var s = ""
                if j < d.endIndex && (d[j] == "-" || d[j] == "+") { s.append(d[j]); j = d.index(after: j) }
                var seenDot = false
                while j < d.endIndex {
                    let c = d[j]
                    if c.isNumber { s.append(c); j = d.index(after: j) }
                    else if c == "." && !seenDot { seenDot = true; s.append(c); j = d.index(after: j) }
                    else if (c == "e" || c == "E") && !s.isEmpty {
                        s.append(c); j = d.index(after: j)
                        if j < d.endIndex && (d[j] == "-" || d[j] == "+") { s.append(d[j]); j = d.index(after: j) }
                    } else { break }
                }
                if let v = Double(s) { tokens.append(.num(v)) }
                i = j > i ? j : d.index(after: i)
            }
        }

        var out: [KHPathCmd] = []
        var pos = 0
        var cur = (x: 0.0, y: 0.0)
        var start = (x: 0.0, y: 0.0)
        var prevCubicC2: (x: Double, y: Double)? = nil
        var prevQuadC: (x: Double, y: Double)? = nil
        var cmd: Character = "M"

        func nums(_ n: Int) -> [Double]? {
            var vals: [Double] = []
            var p = pos
            while vals.count < n, p < tokens.count, case .num(let v) = tokens[p] {
                vals.append(v); p += 1
            }
            guard vals.count == n else { return nil }
            pos = p
            return vals
        }
        func hasNum() -> Bool {
            pos < tokens.count && { if case .num = tokens[pos] { return true }; return false }()
        }

        while pos < tokens.count {
            if case .cmd(let c) = tokens[pos] {
                cmd = c
                pos += 1
                if cmd == "Z" || cmd == "z" {
                    out.append(.close)
                    cur = start
                    prevCubicC2 = nil; prevQuadC = nil
                    continue
                }
            }
            let rel = cmd.isLowercase
            let up = Character(cmd.uppercased())
            var progressed = true
            switch up {
            case "M":
                guard let v = nums(2) else { progressed = false; break }
                var x = v[0], y = v[1]
                if rel { x += cur.x; y += cur.y }
                out.append(.move(x: x, y: y))
                cur = (x, y); start = (x, y)
                prevCubicC2 = nil; prevQuadC = nil
                cmd = rel ? "l" : "L" // implicit lineto after moveto
            case "L":
                guard let v = nums(2) else { progressed = false; break }
                var x = v[0], y = v[1]
                if rel { x += cur.x; y += cur.y }
                out.append(.line(x: x, y: y))
                cur = (x, y)
                prevCubicC2 = nil; prevQuadC = nil
            case "H":
                guard let v = nums(1) else { progressed = false; break }
                let x = rel ? cur.x + v[0] : v[0]
                out.append(.line(x: x, y: cur.y))
                cur = (x, cur.y)
                prevCubicC2 = nil; prevQuadC = nil
            case "V":
                guard let v = nums(1) else { progressed = false; break }
                let y = rel ? cur.y + v[0] : v[0]
                out.append(.line(x: cur.x, y: y))
                cur = (cur.x, y)
                prevCubicC2 = nil; prevQuadC = nil
            case "C":
                guard let v = nums(6) else { progressed = false; break }
                var c1 = (v[0], v[1]), c2 = (v[2], v[3]), p = (v[4], v[5])
                if rel {
                    c1 = (c1.0 + cur.x, c1.1 + cur.y)
                    c2 = (c2.0 + cur.x, c2.1 + cur.y)
                    p = (p.0 + cur.x, p.1 + cur.y)
                }
                out.append(.cubic(c1x: c1.0, c1y: c1.1, c2x: c2.0, c2y: c2.1, x: p.0, y: p.1))
                prevCubicC2 = c2; prevQuadC = nil
                cur = p
            case "S":
                guard let v = nums(4) else { progressed = false; break }
                var c2 = (v[0], v[1]), p = (v[2], v[3])
                if rel {
                    c2 = (c2.0 + cur.x, c2.1 + cur.y)
                    p = (p.0 + cur.x, p.1 + cur.y)
                }
                let c1 = prevCubicC2.map { (2 * cur.x - $0.x, 2 * cur.y - $0.y) } ?? cur
                out.append(.cubic(c1x: c1.0, c1y: c1.1, c2x: c2.0, c2y: c2.1, x: p.0, y: p.1))
                prevCubicC2 = c2; prevQuadC = nil
                cur = p
            case "Q":
                guard let v = nums(4) else { progressed = false; break }
                var c = (v[0], v[1]), p = (v[2], v[3])
                if rel {
                    c = (c.0 + cur.x, c.1 + cur.y)
                    p = (p.0 + cur.x, p.1 + cur.y)
                }
                out.append(.quad(cx: c.0, cy: c.1, x: p.0, y: p.1))
                prevQuadC = c; prevCubicC2 = nil
                cur = p
            case "T":
                guard let v = nums(2) else { progressed = false; break }
                var p = (v[0], v[1])
                if rel { p = (p.0 + cur.x, p.1 + cur.y) }
                let c = prevQuadC.map { (x: 2 * cur.x - $0.x, y: 2 * cur.y - $0.y) } ?? cur
                out.append(.quad(cx: c.x, cy: c.y, x: p.0, y: p.1))
                prevQuadC = c; prevCubicC2 = nil
                cur = p
            case "A":
                guard let v = nums(7) else { progressed = false; break }
                let rx = abs(v[0]), ry = abs(v[1]), rot = v[2]
                let large = v[3] != 0, sweep = v[4] != 0
                var p = (v[5], v[6])
                if rel { p = (p.0 + cur.x, p.1 + cur.y) }
                if rx == 0 || ry == 0 {
                    out.append(.line(x: p.0, y: p.1))
                } else if let arc = khArcCenter(from: cur, to: p, rx: rx, ry: ry,
                                              rotDeg: rot, large: large, sweep: sweep) {
                    out.append(.arc(cx: arc.cx, cy: arc.cy, rx: arc.rx, ry: arc.ry,
                                    startDeg: arc.startDeg, deltaDeg: arc.deltaDeg))
                } else {
                    out.append(.line(x: p.0, y: p.1))
                }
                prevCubicC2 = nil; prevQuadC = nil
                cur = p
            default:
                progressed = false
            }
            if !progressed {
                // Skip whatever this was and move on.
                if hasNum() { _ = nums(1) } else if pos < tokens.count { pos += 1 }
                if pos >= tokens.count { break }
            }
        }
        return out
    }

    private enum Token {
        case cmd(Character)
        case num(Double)
    }
}

/// SVG arc endpoint-to-center conversion (SVG 1.1 F.6.5),
/// rotation supported.
func khArcCenter(from: (x: Double, y: Double), to: (x: Double, y: Double),
                 rx: Double, ry: Double, rotDeg: Double,
                 large: Bool, sweep: Bool)
    -> (cx: Double, cy: Double, rx: Double, ry: Double, startDeg: Double, deltaDeg: Double)? {
    let phi = rotDeg * .pi / 180
    let cosP = cos(phi), sinP = sin(phi)
    let dx = (from.x - to.x) / 2, dy = (from.y - to.y) / 2
    let x1p = cosP * dx + sinP * dy
    let y1p = -sinP * dx + cosP * dy
    var rx = rx, ry = ry
    let lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
    if lambda > 1 {
        let s = sqrt(lambda)
        rx *= s; ry *= s
    }
    let num = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p
    let den = rx * rx * y1p * y1p + ry * ry * x1p * x1p
    guard den != 0 else { return nil }
    var co = sqrt(max(0, num / den))
    if large == sweep { co = -co }
    let cxp = co * rx * y1p / ry
    let cyp = -co * ry * x1p / rx
    let cx = cosP * cxp - sinP * cyp + (from.x + to.x) / 2
    let cy = sinP * cxp + cosP * cyp + (from.y + to.y) / 2
    func angle(_ ux: Double, _ uy: Double, _ vx: Double, _ vy: Double) -> Double {
        let dot = ux * vx + uy * vy
        let len = sqrt((ux * ux + uy * uy) * (vx * vx + vy * vy))
        var a = acos(min(1, max(-1, dot / len)))
        if ux * vy - uy * vx < 0 { a = -a }
        return a
    }
    let ux = (x1p - cxp) / rx, uy = (y1p - cyp) / ry
    let vx = (-x1p - cxp) / rx, vy = (-y1p - cyp) / ry
    let start = angle(1, 0, ux, uy)
    var delta = angle(ux, uy, vx, vy)
    if !sweep && delta > 0 { delta -= 2 * .pi }
    if sweep && delta < 0 { delta += 2 * .pi }
    return (cx, cy, rx, ry, start * 180 / .pi, delta * 180 / .pi)
}

/// The bounding box of a parsed path (control points and arc
/// extremes included) — used by the tests to prove each icon's
/// path data parses into the right shape.
func khPathBBox(_ cmds: [KHPathCmd]) -> (minX: Double, minY: Double, maxX: Double, maxY: Double) {
    var minX = Double.infinity, minY = Double.infinity
    var maxX = -Double.infinity, maxY = -Double.infinity
    func eat(_ x: Double, _ y: Double) {
        minX = min(minX, x); minY = min(minY, y)
        maxX = max(maxX, x); maxY = max(maxY, y)
    }
    for c in cmds {
        switch c {
        case .move(let x, let y), .line(let x, let y):
            eat(x, y)
        case .cubic(let a, let b, let cc, let d, let x, let y):
            eat(a, b); eat(cc, d); eat(x, y)
        case .quad(let a, let b, let x, let y):
            eat(a, b); eat(x, y)
        case .arc(let cx, let cy, let rx, let ry, let start, let delta):
            // Only the swept extremes count: the endpoints,
            // plus any cardinal point (0/90/180/270 degrees)
            // the sweep passes through.
            func arcPt(_ deg: Double) {
                let r = deg * .pi / 180
                eat(cx + rx * cos(r), cy + ry * sin(r))
            }
            arcPt(start); arcPt(start + delta)
            for card in [0.0, 90.0, 180.0, 270.0] {
                var rel = (card - start).truncatingRemainder(dividingBy: 360)
                if delta >= 0 {
                    if rel < 0 { rel += 360 }
                    if rel <= delta { arcPt(card) }
                } else {
                    if rel > 0 { rel -= 360 }
                    if rel >= delta { arcPt(card) }
                }
            }
        case .close:
            break
        }
    }
    return (minX, minY, maxX, maxY)
}

/// One rating at a time; tapping the current rating clears it.
func khNextRating(current: Int, tapped: Int) -> Int {
    current == tapped ? 0 : tapped
}
