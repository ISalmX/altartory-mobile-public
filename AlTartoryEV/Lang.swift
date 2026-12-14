import SwiftUI
import ObjectiveC

/// Arabic is the source language. When English is chosen every Arabic string that reaches the screen is
/// translated through the shared dictionary (the same one used by Android and the website).
final class StationLang147: @unchecked Sendable {
    static let shared = StationLang147()
    static let key = "lang147"
    private let lock = NSLock()
    private var cache: [String: String] = [:]
    private var dict: [String: String] = [:]
    private var regex: NSRegularExpression?

    private init() {
        if let data = stationEnglishJSON147.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
            dict = obj
            let keys = obj.keys.sorted { $0.count > $1.count }
            let alt = keys.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
            regex = try? NSRegularExpression(pattern: "(?<![\\u0600-\\u06FF])(?:" + alt + ")(?![\\u0600-\\u06FF])")
        }
    }

    var isEnglish: Bool { UserDefaults.standard.string(forKey: Self.key) == "en" }

    func translate(_ s: String) -> String {
        guard isEnglish, !s.isEmpty else { return s }
        guard s.unicodeScalars.contains(where: { $0.value >= 0x0600 && $0.value <= 0x06FF }) else { return s }
        lock.lock(); defer { lock.unlock() }
        if let hit = cache[s] { return hit }
        if let hit = dict[s] { cache[s] = hit; return hit }
        var out = s
        if let re = regex {
            let ns = s as NSString
            let matches = re.matches(in: s, range: NSRange(location: 0, length: ns.length))
            for m in matches.reversed() {
                let frag = ns.substring(with: m.range)
                if let en = dict[frag] { out = (out as NSString).replacingCharacters(in: m.range, with: en) }
            }
        }
        out = out.replacingOccurrences(of: "،", with: ",").replacingOccurrences(of: "؟", with: "?")
        if cache.count > 4000 { cache.removeAll() }
        cache[s] = out
        return out
    }
}

enum StationLang {
    static var isEn: Bool { StationLang147.shared.isEnglish }
    static var direction: LayoutDirection { isEn ? .leftToRight : .rightToLeft }
    static var locale: Locale { Locale(identifier: isEn ? "en_US" : "ar_JO") }
    static func tr(_ s: String) -> String { StationLang147.shared.translate(s) }
    static func set(_ code: String) { UserDefaults.standard.set(code, forKey: StationLang147.key) }
    /// Makes LocalizedStringKey lookups (Text("…"), Button("…"), Label("…") …) go through the dictionary.
    static func install() { object_setClass(Bundle.main, StationLangBundle147.self) }
}

private final class StationLangBundle147: Bundle {
    override func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
        if StationLang147.shared.isEnglish { return StationLang147.shared.translate(key) }
        return super.localizedString(forKey: key, value: value, table: tableName)
    }
}

extension Text {
    /// Strings that are not literals (Text(someString)) are translated too.
    init(_ content: String) { self.init(verbatim: StationLang.tr(content)) }
}

struct StationLangButton147: View {
    @AppStorage(StationLang147.key) private var lang = "ar"
    var body: some View {
        Button { lang = (lang == "en") ? "ar" : "en" } label: {
            Label(lang == "en" ? "العربية" : "English", systemImage: "globe")
        }
    }
}

// Variable (non-literal) strings use StringProtocol overloads that SwiftUI never localizes.
// These concrete String overloads route them through the same dictionary.
extension Label where Title == Text, Icon == Image {
    init(_ title: String, systemImage name: String) {
        self.init { Text(verbatim: StationLang.tr(title)) } icon: { Image(systemName: name) }
    }
}

extension Button where Label == Text {
    init(_ title: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.init(role: role, action: action) { Text(verbatim: StationLang.tr(title)) }
    }
}

extension Toggle where Label == Text {
    init(_ title: String, isOn: Binding<Bool>) {
        self.init(isOn: isOn) { Text(verbatim: StationLang.tr(title)) }
    }
}

extension Picker where Label == Text {
    init(_ title: String, selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content) {
        self.init(selection: selection, content: content) { Text(verbatim: StationLang.tr(title)) }
    }
}

extension TextField where Label == Text {
    init(_ title: String, text: Binding<String>) {
        self.init(text: text) { Text(verbatim: StationLang.tr(title)) }
    }
    init(_ title: String, text: Binding<String>, axis: Axis) {
        self.init(text: text, axis: axis) { Text(verbatim: StationLang.tr(title)) }
    }
}

extension SecureField where Label == Text {
    init(_ title: String, text: Binding<String>) {
        self.init(text: text) { Text(verbatim: StationLang.tr(title)) }
    }
}

extension View {
    func navigationTitle(_ title: String) -> some View { navigationTitle(Text(verbatim: StationLang.tr(title))) }

    func confirmationDialog<A: View>(_ title: String, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic, @ViewBuilder actions: () -> A) -> some View {
        confirmationDialog(Text(verbatim: StationLang.tr(title)), isPresented: isPresented, titleVisibility: titleVisibility, actions: actions)
    }

    func confirmationDialog<A: View, M: View>(_ title: String, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic, @ViewBuilder actions: () -> A, @ViewBuilder message: () -> M) -> some View {
        confirmationDialog(Text(verbatim: StationLang.tr(title)), isPresented: isPresented, titleVisibility: titleVisibility, actions: actions, message: message)
    }

    func accessibilityLabel(_ label: String) -> some View { accessibilityLabel(Text(verbatim: StationLang.tr(label))) }
}
