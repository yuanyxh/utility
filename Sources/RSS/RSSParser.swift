import Foundation

/// RSS/Atom XML parser
public final class RSSParser: NSObject, XMLParserDelegate {
    private var items: [RSSItem] = []
    private var feedName = ""
    private var currentElement = ""
    private var currentTitle = ""
    private var currentLink = ""
    private var currentDesc = ""
    private var currentPubDate = ""
    private var currentGUID = ""
    private var channelDate = ""
    private var channelDateLocked = false
    private var isItem = false

    private static let dateElements: Set<String> = [
        "pubDate", "lastBuildDate", "published", "updated",
    ]

    public func parse(data: Data, feedName: String) -> [RSSItem] {
        parseStrict(data: data, feedName: feedName) ?? []
    }

    /// nil means the XML itself was rejected; an empty array means a valid but
    /// empty feed. Callers counting feed health need that distinction.
    public func parseStrict(data: Data, feedName: String) -> [RSSItem]? {
        self.feedName = feedName
        items = []
        channelDate = ""
        channelDateLocked = false
        let parser = XMLParser(data: data)
        parser.delegate = self
        return parser.parse() ? items : nil
    }

    // MARK: - XMLParserDelegate

    public func parser(
        _: XMLParser, didStartElement elementName: String,
        namespaceURI _: String?, qualifiedName _: String?,
        attributes attributeDict: [String: String] = [:],
    ) {
        currentElement = elementName

        if !isItem, Self.dateElements.contains(elementName), !channelDateLocked {
            channelDate = ""
        }

        if elementName == "item" || elementName == "entry" {
            isItem = true
            currentTitle = ""
            currentLink = ""
            currentDesc = ""
            currentPubDate = ""
            currentGUID = ""
        }

        // Atom: <link href="..." />, take it from the attributes
        if isItem, elementName == "link", let href = attributeDict["href"],
            !href.isEmpty, currentLink.isEmpty
        {
            currentLink = href
        }
    }

    public func parser(_: XMLParser, foundCharacters string: String) {
        guard isItem else {
            // Feeds such as GitHub Trending carry the date only at channel level.
            if Self.dateElements.contains(currentElement), !channelDateLocked {
                channelDate += string
            }
            return
        }
        switch currentElement {
        case "title": currentTitle += string
        case "link":
            // Atom may put link in an attribute
            currentLink += string
        case "description", "summary", "content": currentDesc += string
        case "pubDate", "published", "updated":
            // Take only the first when there are multiple date elements (Atom has published + updated)
            if currentPubDate.isEmpty { currentPubDate = string }
        case "guid", "id": currentGUID += string
        default: break
        }
    }

    public func parser(
        _: XMLParser, didEndElement elementName: String,
        namespaceURI _: String?, qualifiedName _: String?,
    ) {
        guard isItem, elementName == "item" || elementName == "entry" else {
            // Lock only on a usable value: a blank or unsupported pubDate must not
            // outrank a later lastBuildDate, and a placeholder such as 0001-01-01
            // parses successfully but is not a real date.
            if Self.dateElements.contains(elementName),
                let parsed = parseDate(
                    channelDate.trimmingCharacters(in: .whitespacesAndNewlines)
                ),
                parsed > RSSItem.unknownDate
            {
                channelDateLocked = true
            }
            return
        }

        let rawDate = currentPubDate.trimmingCharacters(in: .whitespacesAndNewlines)
        let itemDate = parseDate(rawDate)
        // Item dates win; a feed-level date stands in when the item omits one or
        // ships a format parseDate does not know.
        let date =
            itemDate
            ?? parseDate(channelDate.trimmingCharacters(in: .whitespacesAndNewlines))
        if itemDate == nil {
            debugLog("[RSS] unparseable pubDate feed=\(feedName) raw=\(rawDate.isEmpty ? "<empty>" : rawDate)")
        }
        // Placeholder dates such as 0001-01-01 parse successfully but are not real.
        let knownDate = date.flatMap { $0 > RSSItem.unknownDate ? $0 : nil }
        let guid = currentGUID.isEmpty ? currentLink : currentGUID

        items.append(
            RSSItem(
                id: guid.trimmingCharacters(in: .whitespacesAndNewlines),
                title: currentTitle.trimmingCharacters(in: .whitespacesAndNewlines),
                link: currentLink.trimmingCharacters(in: .whitespacesAndNewlines),
                itemDescription: currentDesc.trimmingCharacters(in: .whitespacesAndNewlines),
                pubDate: knownDate ?? RSSItem.unknownDate,
                dateKnown: knownDate != nil,
                feedName: feedName,
            ),
        )
        isItem = false
    }

    // MARK: - Date Parsing

    private func parseDate(_ str: String) -> Date? {
        let posix = Locale(identifier: "en_US_POSIX")
        let formatters: [DateFormatter] = [
            {
                let f = DateFormatter()
                f.locale = posix
                f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
                return f
            }(),
            {
                let f = DateFormatter()
                f.locale = posix
                f.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
                return f
            }(),
            {
                let f = DateFormatter()
                f.locale = posix
                f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSZ"
                return f
            }(),
            {
                let f = DateFormatter()
                f.locale = posix
                f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
                return f
            }(),
            // Atom: "2026-06-17T00:58:31Z" (Z literal = UTC)
            {
                let f = DateFormatter()
                f.locale = posix
                f.dateFormat = "yyyy-MM-dd'T'HH:mm:ssX"
                return f
            }(),
            {
                let f = DateFormatter()
                f.locale = posix
                f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSX"
                return f
            }(),
        ]
        for f in formatters {
            if let date = f.date(from: str) { return date }
        }
        return nil
    }
}
