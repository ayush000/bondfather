import Foundation

/// Parses the Nasdaq Baltic calendar and announcement pages.
///
/// The pages are scraped with regular expressions, so a layout change on nasdaqbaltic.com
/// can break parsing. The unit tests pin the markup this parser expects.
nonisolated enum OfferingParser {
    struct CalendarEntry: Hashable, Sendable {
        let offering: Offering
        let announcementURL: URL?
    }

    /// Parses the rows of the calendar table.
    ///
    /// When nothing matches the filter, the site leaves the table out and says "Nothing found" instead, so that
    /// counts as an empty calendar. Returns nil when the page has neither, which usually means an error page or a
    /// layout change.
    static func parseCalendar(html: String, baseURL: URL? = nil) -> [CalendarEntry]? {
        guard let bodyStart = html.range(of: "<tbody>"),
            let bodyEnd = html.range(of: "</tbody>", range: bodyStart.upperBound..<html.endIndex)
        else { return html.contains(/>\s*Nothing found\s*</) ? [] : nil }
        let body = html[bodyStart.upperBound..<bodyEnd.lowerBound]
        return body.matches(of: /(?s)<tr[^>]*>(.*?)<\/tr>/).compactMap { parseRow($0.1, baseURL: baseURL) }
    }

    /// The address of the calendar page after this one, or nil on the last page. The site lists 25 events per page.
    static func nextPageURL(html: String, baseURL: URL) -> URL? {
        html.firstMatch(of: /<a class="page-link"[^>]*href="([^"]+)"[^>]*>\s*next\b/).flatMap { match in
            URL(string: decodeEntities(String(match.1)), relativeTo: baseURL)?.absoluteURL
        }
    }

    /// Extracts the bond terms from an offering's announcement page.
    ///
    /// Nasdaq's own notices list the terms in a table with fixed labels. Notices written by the issuer word them
    /// freely, and some are only in Estonian, so each term is looked up under its table label first and then under
    /// the other wordings seen in practice. A term that isn't found stays nil.
    static func parseDetails(html: String) -> OfferingDetails {
        let text = decodeEntities(html.replacing(/<[^>]+>/, with: " ")).replacing(/\s+/, with: " ")

        var details = OfferingDetails()
        details.isin = firstCapture(
            in: text, patterns: [#"\bISIN(?:[\s-]*(?:code|kood\w*))?[\s:–-]*([A-Z]{2}[A-Z0-9]{9}[0-9])\b"#])
        details.interestRate = firstCapture(in: text, patterns: interestRatePatterns)
            .flatMap { Double($0.replacing(",", with: ".")) }
        details.priceOfSecurity = firstCapture(in: text, patterns: pricePatterns)
        details.minimumInvestment = firstCapture(
            in: text, patterns: [#"Minimum investment amount[\s:]*(.+?)"# + nextLabel])
        details.settlementDate = firstCapture(in: text, patterns: settlementDatePatterns).flatMap(numericDate)
        return details
    }

    // MARK: - Announcement wordings

    /// Ends a free-text table value: it runs until the next known field label.
    private static let nextLabel =
        #"(?=\s+(?:Price of one|Minimum investment|Interest rate|Offering period|Settlement date|ISIN code)\b|$)"#

    private static let interestRatePatterns: [String] = {
        let rate = #"([0-9]+(?:[.,][0-9]+)?)\s*(?:%|per\s?cent)"#
        return [
            // "Interest rate 8.00%", "fixed interest rate of 6.25% per annum", "Interest rate – 10 per cent"
            #"Interest rate[\s:–-]*(?:of\s+)?"# + rate,
            // "bear interest at a fixed rate of 6.5% per annum"
            #"\binterest\b[^.%]{0,60}?\brate of\s+"# + rate,
            // "intressimääraga 11,00% aastas"
            #"\bintressimäär\w*[\s:–-]*"# + rate,
        ]
    }()

    private static let pricePatterns: [String] = {
        let number = #"(?:[0-9]{1,3}(?:[ ,][0-9]{3})+|[0-9]+)(?:[.,][0-9]+)?"#
        let amount = #"(?:EUR\s?\#(number)|\#(number)\s?(?:EUR|euros?|eurot)\b)"#
        return [
            // "Price of one security EUR 1004.2662 (100.42662%)", also "one share" and "one investment unit"
            #"Price of one (?:security|share|bond|investment unit|unit)[\s:]*(\#(amount).{0,300}?)"# + nextLabel,
            // "Issue price EUR 500", "offered at a price of 1,000 euros per bond", "Price (per Bond): EUR 1,000",
            // "hind ühe võlakirja kohta - 500 eurot"
            #"\b(?:price|hind)\b[^0-9.%]{0,40}?(\#(amount))"#,
        ]
    }()

    private static let settlementDatePatterns: [String] = {
        // "02.12.2026", "14 May 2026", "8. detsember 2026", "June 17, 2026"
        let date =
            #"(?:on or about\s+)?([0-9]{2}\.[0-9]{2}\.[0-9]{4}|[0-9]{1,2}\.? \p{L}+ [0-9]{4}|\p{L}+ [0-9]{1,2},? [0-9]{4})"#
        return [
            // "Settlement date 02.12.2026", "Settlement of the Offering on or about 1 April 2026"
            #"\bSettlement(?: date| of the offer(?:ing)?| and payment for the new shares)?[\s:]*"# + date,
            // "Value Date On or about 26 March 2026"
            #"\bValue date[\s:]*"# + date,
            // "Pakkumise arveldus 8. detsember 2026"
            #"\barveldus[\s:]*"# + date,
        ]
    }()

    /// How the names of the months start in English and Estonian, January first.
    private static let monthPrefixes = [
        ["jan", "jaan"], ["feb", "veeb"], ["mar", "mär"], ["apr"], ["may", "mai"], ["jun", "juun"],
        ["jul", "juul"], ["aug"], ["sep"], ["oct", "okt"], ["nov"], ["dec", "det"],
    ]

    /// Rewrites a date to the `dd.MM.yyyy` that Nasdaq's own notices use, or returns nil when it isn't a date.
    private static func numericDate(_ text: String) -> String? {
        if text.wholeMatch(of: /\d{2}\.\d{2}\.\d{4}/) != nil { return text }
        let numbers = text.matches(of: /\d+/).compactMap { Int($0.output) }
        guard numbers.count == 2, (1...31).contains(numbers[0]),
            let name = text.firstMatch(of: /\p{L}+/)?.output.lowercased(),
            let month = monthPrefixes.firstIndex(where: { $0.contains(where: name.hasPrefix) })
        else { return nil }
        return String(format: "%02d.%02d.%04d", numbers[0], month + 1, numbers[1])
    }

    // MARK: - Calendar rows

    private static func parseRow(_ row: Substring, baseURL: URL?) -> CalendarEntry? {
        let cells = row.matches(of: /(?s)<td[^>]*>(.*?)<\/td>/).map(\.1)
        guard cells.count >= 4 else { return nil }

        let dates = cells[0].matches(of: /(\d{2})\.(\d{2})\.(\d{4})/).compactMap { match in
            date(day: match.1, month: match.2, year: match.3)
        }

        // The issuer cell looks like `Issuer Name<br><strong>TICKER</strong>`. The name can be blank.
        let issuerCell = cells[1]
        let ticker = issuerCell.firstMatch(of: /(?s)<strong>(.*?)<\/strong>/).map { plainText($0.1) } ?? ""
        let issuerName: String
        if let lineBreak = issuerCell.range(of: "<br>") {
            let name = plainText(issuerCell[..<lineBreak.lowerBound])
            issuerName = name.isEmpty ? ticker : name
        } else {
            issuerName = plainText(issuerCell)
        }
        guard !issuerName.isEmpty else { return nil }

        let markets = cells[3].matches(of: /tickercode[^"]*">(\w+)</).map { String($0.1) }
        let announcementURL = cells[2].firstMatch(of: /href="([^"]+)"/).flatMap { match in
            URL(string: decodeEntities(String(match.1)), relativeTo: baseURL)?.absoluteURL
        }

        let offering = Offering(
            ticker: ticker,
            issuerName: issuerName,
            subscriptionStart: dates.first,
            subscriptionEnd: dates.dropFirst().first,
            markets: markets
        )
        return CalendarEntry(offering: offering, announcementURL: announcementURL)
    }

    // MARK: - Helpers

    /// The first capture of the first pattern that matches, ignoring case.
    private static func firstCapture(in text: String, patterns: [String]) -> String? {
        for pattern in patterns {
            guard let regex = try? Regex(pattern, as: (Substring, Substring).self).ignoresCase(),
                let match = text.firstMatch(of: regex)
            else { continue }
            return match.1.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    /// Calendar dates are Gregorian `dd.MM.yyyy`, interpreted as midnight in the device's time zone.
    private static func date(day: Substring, month: Substring, year: Substring) -> Date? {
        guard let day = Int(day), let month = Int(month), let year = Int(year) else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day))
    }

    private static func plainText(_ html: Substring) -> String {
        decodeEntities(String(html).replacing(/<[^>]+>/, with: ""))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeEntities(_ text: String) -> String {
        text
            .replacing("&quot;", with: "\"")
            .replacing("&#039;", with: "'")
            .replacing("&#39;", with: "'")
            .replacing("&lt;", with: "<")
            .replacing("&gt;", with: ">")
            .replacing("&nbsp;", with: " ")
            .replacing("&amp;", with: "&")
    }
}
