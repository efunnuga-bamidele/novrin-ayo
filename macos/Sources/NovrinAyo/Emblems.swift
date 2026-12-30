import NovrinUI

extension Emblem {
    /// A carved bowl with four seeds.
    static let ayo = Emblem(light: 0xFFD9A0, middle: 0xB3682A, dark: 0x451C08, body: circle, marks: [
        Mark("M120 44C164 44 194 76 194 116S164 188 120 188 46 156 46 116 76 44 120 44Z", stroke: 9, opacity: 0.7),
        Mark("M92 70a21 21 0 1 0 .1 0ZM148 78a21 21 0 1 0 .1 0ZM88 124a21 21 0 1 0 .1 0ZM144 132a21 21 0 1 0 .1 0Z"),
    ])
    static let puzzles = Emblem(light: 0xFFD67A, middle: 0xD26A1D, dark: 0x5E2109, body: "M62 66H92C82 40 96 20 120 20S158 40 148 66H178A22 22 0 0 1 200 88V112C222 104 232 122 226 140S206 160 200 154V190A22 22 0 0 1 178 212H62A22 22 0 0 1 40 190V88A22 22 0 0 1 62 66Z", marks: [
        Mark("M84 98a16 16 0 1 0 .1 0ZM120 134a16 16 0 1 0 .1 0ZM156 98a16 16 0 1 0 .1 0Z"),
    ])
    static let games = Emblem(light: 0x9FFFF0, middle: 0x2AA195, dark: 0x0C3F47, body: folded, marks: [
        Mark("M64 92h84M64 124h112M64 156h70", stroke: 12),
    ])
    static let learn = Emblem(light: 0xFF9CCB, middle: 0xC0286F, dark: 0x560B37, body: dome, marks: [
        Mark("M120 84C104 70 82 68 64 72v82c18-4 40-2 56 12 16-14 38-16 56-12V72c-18-4-40-2-56 12ZM120 84v82", stroke: 10),
    ])
    static let rules = Emblem(light: 0xC5F5A5, middle: 0x4C9A3A, dark: 0x173F17, body: square, marks: [
        Mark("M70 78l12 12 22-24M70 146l12 12 22-24", stroke: 11), Mark("M122 80h50M122 148h50", stroke: 11),
    ])
}
