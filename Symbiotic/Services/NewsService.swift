import Foundation

class NewsService: NSObject, XMLParserDelegate {
    static let shared = NewsService()
    
    private let newsURL = URL(string: "https://news.google.com/rss?hl=en-US&gl=US&ceid=US:en")!
    private var headlines: [String] = []
    private var currentElement = ""
    private var currentTitle = ""
    private var isInsideItem = false
    
    private override init() {
        super.init()
    }
    
    func fetchLatestNews() async -> [String] {
        do {
            let (data, _) = try await URLSession.shared.data(from: newsURL)
            let parser = XMLParser(data: data)
            parser.delegate = self
            
            self.headlines = []
            parser.parse()
            
            // Limit to top 15 clean headlines
            return Array(headlines.prefix(15))
        } catch {
            print("❌ NewsService: Failed to fetch news: \(error.localizedDescription)")
            return []
        }
    }
    
    // MARK: - XMLParserDelegate
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String] = [:]) {
        currentElement = elementName
        if elementName == "item" {
            isInsideItem = true
            currentTitle = ""
        }
    }
    
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if isInsideItem && currentElement == "title" {
            currentTitle += string
        }
    }
    
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "item" {
            isInsideItem = false
            // Clean headline (remove " - Source" suffix)
            let cleaned = cleanHeadline(currentTitle)
            if !cleaned.isEmpty {
                let lower = cleaned.lowercased()
                let badKeywords = ["shoot", "kill", "dead", "death", "murder", "bomb", "war", "crash", "casualty", "attack", "terror", "rape", "assault", "died", "fatal", "blood", "gun"]
                let isBad = badKeywords.contains(where: { lower.contains($0) })
                
                let filterOn = UserDefaults.standard.object(forKey: "filterBadNews") == nil ? true : UserDefaults.standard.bool(forKey: "filterBadNews")
                
                if !(isBad && filterOn) {
                    headlines.append(cleaned)
                }
            }
        }
    }
    
    private func cleanHeadline(_ raw: String) -> String {
        // News headlines often end with " - The New York Times" etc.
        // We want the creature to sound like they are observing the event, not reading a cite.
        let components = raw.components(separatedBy: " - ")
        if components.count > 1 {
            return components.dropLast().joined(separator: " - ").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
