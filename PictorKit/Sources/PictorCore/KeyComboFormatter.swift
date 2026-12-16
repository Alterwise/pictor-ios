/// 把组合键写成「⌃⇧L」这样的文字。
public enum KeyComboFormatter {
    public static func string(for combo: KeyCombo) -> String {
        var text = ""
        if combo.modifiers.contains(.control) { text += "⌃" }
        if combo.modifiers.contains(.option) { text += "⌥" }
        if combo.modifiers.contains(.shift) { text += "⇧" }
        if combo.modifiers.contains(.command) { text += "⌘" }
        return text + keyName(combo.keyCode)
    }

    private static func keyName(_ code: UInt16) -> String {
        typealias K = VirtualKey
        let names: [UInt16: String] = [
            K.a: "A", K.b: "B", K.c: "C", K.d: "D", K.e: "E", K.f: "F", K.g: "G", K.h: "H", K.i: "I",
            K.j: "J", K.k: "K", K.l: "L", K.m: "M", K.n: "N", K.o: "O", K.p: "P", K.q: "Q", K.r: "R",
            K.s: "S", K.t: "T", K.u: "U", K.v: "V", K.w: "W", K.x: "X", K.y: "Y", K.z: "Z",
            K.zero: "0", K.one: "1", K.two: "2", K.three: "3", K.four: "4",
            K.five: "5", K.six: "6", K.seven: "7", K.eight: "8", K.nine: "9",
            K.equal: "=", K.minus: "-", K.leftBracket: "[", K.rightBracket: "]", K.quote: "'",
            K.semicolon: ";", K.backslash: "\\", K.comma: ",", K.slash: "/", K.period: ".", K.grave: "`",
            K.leftArrow: "←", K.rightArrow: "→", K.upArrow: "↑", K.downArrow: "↓",
            K.returnKey: "↩", K.delete: "⌫", K.forwardDelete: "⌦", K.escape: "⎋", K.tab: "⇥", K.space: "Space",
            K.home: "↖", K.end: "↘", K.pageUp: "⇞", K.pageDown: "⇟",
            K.f1: "F1", K.f2: "F2", K.f3: "F3", K.f4: "F4", K.f5: "F5", K.f6: "F6",
            K.f7: "F7", K.f8: "F8", K.f9: "F9", K.f10: "F10", K.f11: "F11", K.f12: "F12",
        ]
        return names[code] ?? "#\(code)"
    }
}
