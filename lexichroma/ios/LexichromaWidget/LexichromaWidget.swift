import SwiftUI
import WidgetKit

// MARK: - Data (written by the app through home_widget, see lib/features/widget/widget_sync.dart)

private let appGroupId = "group.com.lexichroma.app"
private let dataKey = "lexichroma_words"

struct WidgetWord: Codable, Hashable {
    let date: String   // YYYY-MM-DD, local
    let lang: String   // en | fr
    let word: String
    let ipa: String
    let pos: String    // noun | verb | adj | adv
    let gloss: String
    let rarity: String

    static let sample = WidgetWord(date: "", lang: "en", word: "aureate", ipa: "/ˈɔːɹi.ət/",
                                   pos: "adj", gloss: "Golden in color or shine.", rarity: "Cinnabar · rare")

    /// POS name in the word's own language.
    var posName: String {
        switch (pos, lang) {
        case ("noun", "fr"): return "nom"
        case ("verb", "fr"): return "verbe"
        case ("adj", "fr"): return "adjectif"
        case ("adv", "fr"): return "adverbe"
        case ("adj", _): return "adjective"
        case ("adv", _): return "adverb"
        default: return pos
        }
    }
}

private func loadWords() -> [WidgetWord] {
    guard let raw = UserDefaults(suiteName: appGroupId)?.string(forKey: dataKey),
          let data = raw.data(using: .utf8),
          let words = try? JSONDecoder().decode([WidgetWord].self, from: data) else { return [] }
    return words
}

private let dayFormatter: DateFormatter = {
    let f = DateFormatter()
    f.calendar = Calendar(identifier: .gregorian)
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = .current
    f.dateFormat = "yyyy-MM-dd"
    return f
}()

// MARK: - Timeline: one entry per local midnight

struct DayEntry: TimelineEntry {
    let date: Date
    let words: [WidgetWord]   // one per followed language, same day
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> DayEntry { DayEntry(date: .now, words: [.sample]) }

    func getSnapshot(in context: Context, completion: @escaping (DayEntry) -> Void) {
        let today = entries().first
        completion(context.isPreview || today == nil ? DayEntry(date: .now, words: [.sample]) : today!)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DayEntry>) -> Void) {
        let all = entries()
        let calendar = Calendar.current
        let tomorrow = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: .now)!)
        // Stored days run out → ask again after the last one; nothing stored → retry tomorrow.
        let policy: TimelineReloadPolicy = all.count > 1 ? .atEnd : .after(tomorrow)
        completion(Timeline(entries: all.isEmpty ? [DayEntry(date: .now, words: [.sample])] : all, policy: policy))
    }

    /// Entries from today onward, each starting at its local midnight.
    private func entries() -> [DayEntry] {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: .now)
        let byDay = Dictionary(grouping: loadWords(), by: \.date)
        return byDay.keys.sorted().compactMap { key in
            guard let day = dayFormatter.date(from: key), day >= todayStart || calendar.isDateInToday(day) else { return nil }
            let start = calendar.isDateInToday(day) ? Date.now : calendar.startOfDay(for: day)
            return DayEntry(date: start, words: byDay[key]!.sorted { $0.lang < $1.lang })
        }
    }
}

// MARK: - Style (from the Lexichroma style tile)

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}

struct Pigments {
    let dark: Bool
    var paper: Color { Color(hex: dark ? 0x14182A : 0xF6F1E7) }
    var ink: Color { Color(hex: dark ? 0xEDE6D6 : 0x1F2340) }
    var inkSoft: Color { Color(hex: dark ? 0xB9B3A4 : 0x474B66) }
    var muted: Color { Color(hex: dark ? 0xA39D8F : 0x6B665A) }

    func pos(_ pos: String) -> Color {
        switch pos {
        case "verb": return Color(hex: dark ? 0xEE8A6E : 0xB23A24)
        case "adj": return Color(hex: dark ? 0x6FC2A8 : 0x256656)
        case "adv": return Color(hex: dark ? 0xE2B65A : 0x8A5F12)
        default: return Color(hex: dark ? 0x8FA6E8 : 0x2E4A9E)
        }
    }
}

/// A small watercolour bloom: overlapping blurred translucent ellipses.
struct Bloom: View {
    let color: Color
    var body: some View {
        ZStack {
            Ellipse().fill(color.opacity(0.30)).frame(width: 74, height: 58).offset(x: 6, y: 4)
            Ellipse().fill(color.opacity(0.22)).frame(width: 52, height: 44).offset(x: -14, y: -8)
            Ellipse().fill(color.opacity(0.18)).frame(width: 34, height: 30).offset(x: 20, y: -14)
            Ellipse().stroke(color.opacity(0.35), lineWidth: 1.5).frame(width: 74, height: 58).offset(x: 6, y: 4)
        }
        .blur(radius: 3)
        .accessibilityHidden(true)
    }
}

// MARK: - Views

struct WordBlock: View {
    let word: WidgetWord
    let p: Pigments
    var wordSize: CGFloat = 26
    var showGloss = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(word.word)
                .font(.system(size: wordSize, weight: .medium, design: .serif))
                .foregroundStyle(p.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if !word.ipa.isEmpty {
                Text(word.ipa).font(.system(size: 12, design: .serif).italic()).foregroundStyle(p.inkSoft).lineLimit(1)
            }
            Text(word.posName.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.4)
                .foregroundStyle(p.pos(word.pos))
            if showGloss {
                Text(word.gloss).font(.system(size: 14, design: .serif)).foregroundStyle(p.ink).lineLimit(2)
            }
        }
    }
}

struct LexichromaWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    let entry: DayEntry

    var body: some View {
        let p = Pigments(dark: scheme == .dark)
        let first = entry.words.first ?? .sample
        switch family {
        case .accessoryInline:
            Text("\(first.word) · \(first.posName)")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(first.word).font(.system(.headline, design: .serif))
                Text(first.gloss).font(.caption).lineLimit(2)
            }
        case .systemMedium:
            ZStack(alignment: .topTrailing) {
                Bloom(color: p.pos(first.pos)).offset(x: 18, y: -14)
                VStack(alignment: .leading, spacing: 10) {
                    Text(first.lang == "fr" ? "MOT DU JOUR" : "WORD OF THE DAY")
                        .font(.system(size: 10, weight: .semibold)).tracking(1.4).foregroundStyle(p.muted)
                    if entry.words.count > 1 {
                        HStack(alignment: .top, spacing: 14) {
                            ForEach(entry.words.prefix(2), id: \.self) { WordBlock(word: $0, p: p, wordSize: 22) }
                        }
                    } else {
                        WordBlock(word: first, p: p, wordSize: 28, showGloss: true)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        default:
            ZStack(alignment: .topTrailing) {
                Bloom(color: p.pos(first.pos)).offset(x: 22, y: -18)
                VStack(alignment: .leading, spacing: 0) {
                    Text(first.lang == "fr" ? "AUJOURD’HUI" : "TODAY")
                        .font(.system(size: 10, weight: .semibold)).tracking(1.4).foregroundStyle(p.muted)
                    Spacer(minLength: 0)
                    WordBlock(word: first, p: p, wordSize: 26)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct LexichromaWidget: Widget {
    let kind = "LexichromaWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            LexichromaWidgetView(entry: entry)
                .containerBackground(for: .widget) { BackgroundView() }
                .widgetURL(URL(string: "lexichroma://today"))
        }
        .configurationDisplayName("Lexichroma")
        .description("Today’s word, in full colour.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

private struct BackgroundView: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View { Pigments(dark: scheme == .dark).paper }
}

@main
struct LexichromaWidgetBundle: WidgetBundle {
    var body: some Widget { LexichromaWidget() }
}

#Preview(as: .systemSmall) {
    LexichromaWidget()
} timeline: {
    DayEntry(date: .now, words: [.sample])
}
