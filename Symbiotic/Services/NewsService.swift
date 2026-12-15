import Foundation

/// One story from the feed: its headline and when it was published (nil when the feed gives no date).
struct NewsItem: Sendable {
    let title: String
    let published: Date?
}

/// Today's headlines from Google News, for Bubble to think about. Distressing stories are left out unless the
/// player turns "Filter distressing news" off in Settings.
final class NewsService: NSObject, XMLParserDelegate, @unchecked Sendable {
    static let shared = NewsService()

    static let filterKey = "filterBadNews"
    static let enabledKey = "newsThoughts"

    private let newsURL = URL(string: "https://news.google.com/rss?hl=en-US&gl=US&ceid=US:en")!
    private var items: [NewsItem] = []
    private var currentElement = ""
    private var currentTitle = ""
    private var currentDate = ""
    private var isInsideItem = false

    private static let badKeywords = ["shoot", "kill", "dead", "death", "murder", "bomb", "war", "crash", "casualty",
                                      "attack", "terror", "rape", "assault", "died", "fatal", "blood", "gun", "abuse",
                                      "stab", "hostage", "massacre", "suicide", "missile", "explosion"]

    static var filterOn: Bool {
        UserDefaults.standard.object(forKey: filterKey) == nil ? true : UserDefaults.standard.bool(forKey: filterKey)
    }

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) == nil ? true : UserDefaults.standard.bool(forKey: enabledKey)
    }

    private override init() { super.init() }

    /// RSS dates look like "Mon, 15 Dec 2026 22:10:00 GMT".
    private static let rssDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f
    }()

    /// The feed's clean stories with their publish times, or none when offline.
    func fetchLatestNews() async -> [NewsItem] {
        do {
            var request = URLRequest(url: newsURL)
            request.timeoutInterval = 15
            let (data, _) = try await URLSession.shared.data(for: request)
            let parser = XMLParser(data: data)
            parser.delegate = self
            items = []
            parser.parse()
            return items
        } catch {
            return []
        }
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        currentElement = elementName
        if elementName == "item" {
            isInsideItem = true
            currentTitle = ""
            currentDate = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if isInsideItem && currentElement == "title" {
            currentTitle += string
        } else if isInsideItem && currentElement == "pubDate" {
            currentDate += string
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        guard elementName == "item" else { return }
        isInsideItem = false
        let cleaned = cleanHeadline(currentTitle)
        guard !cleaned.isEmpty else { return }
        let lower = cleaned.lowercased()
        let isBad = NewsService.badKeywords.contains { lower.contains($0) }
        if !(isBad && NewsService.filterOn) {
            let date = NewsService.rssDate.date(from: currentDate.trimmingCharacters(in: .whitespacesAndNewlines))
            items.append(NewsItem(title: cleaned, published: date))
        }
    }

    /// Headlines end with " - The Source"; Bubble mentions the story, not where it came from.
    private func cleanHeadline(_ raw: String) -> String {
        let parts = raw.components(separatedBy: " - ")
        let text = parts.count > 1 ? parts.dropLast().joined(separator: " - ") : raw
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
