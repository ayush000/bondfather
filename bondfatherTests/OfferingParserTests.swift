import Foundation
import Testing

@testable import bondfather

struct OfferingParserTests {
    private let baseURL = URL(string: "https://nasdaqbaltic.com/statistics/en/calendar")!

    private func entries() throws -> [OfferingParser.CalendarEntry] {
        try #require(OfferingParser.parseCalendar(html: Fixtures.calendarPage, baseURL: baseURL))
    }

    @Test func parsesEveryCalendarRow() throws {
        #expect(try entries().count == 4)
    }

    @Test func parsesIssuerTickerAndMarkets() throws {
        let offering = try entries()[1].offering
        #expect(offering.issuerName == "PN Project")
        #expect(offering.ticker == "PNPBOND_13")
        #expect(offering.id == "PNPBOND_13")
        #expect(offering.markets == ["TLN", "RIG", "VLN"])
    }

    @Test func parsesSubscriptionPeriodAsLocalDates() throws {
        let offering = try entries()[0].offering
        let calendar = Calendar(identifier: .gregorian)
        let start = try #require(offering.subscriptionStart)
        let end = try #require(offering.subscriptionEnd)
        #expect(
            calendar.dateComponents([.year, .month, .day, .hour], from: start)
                == DateComponents(year: 2026, month: 11, day: 6, hour: 0))
        #expect(
            calendar.dateComponents([.year, .month, .day], from: end)
                == DateComponents(year: 2026, month: 11, day: 27))
    }

    @Test func decodesAmpersandsInAnnouncementURL() throws {
        let url = try #require(try entries()[0].announcementURL)
        #expect(
            url.absoluteString
                == "https://view.news.eu.nasdaq.com/view?id=bfed96fcd25ad82d35acfe24f627ab190&lang=en&src=listed")
    }

    @Test func fallsBackToTickerWhenIssuerNameIsBlank() throws {
        let offering = try entries()[2].offering
        #expect(offering.issuerName == "LKOPBOND950")
        #expect(offering.ticker == "LKOPBOND950")
    }

    @Test func handlesRowWithoutTickerOrEndDate() throws {
        let entry = try entries()[3]
        #expect(entry.offering.issuerName == "Smith & Sons")
        #expect(entry.offering.ticker == nil)
        #expect(entry.offering.id == Offering.makeId(ticker: nil, issuerName: "Smith & Sons"))
        #expect(entry.offering.subscriptionStart != nil)
        #expect(entry.offering.subscriptionEnd == nil)
        #expect(entry.announcementURL?.absoluteString == "https://nasdaqbaltic.com/statistics/en/news/123")
    }

    @Test func returnsNilWhenPageHasNoTable() {
        #expect(OfferingParser.parseCalendar(html: "<html><body>Service unavailable</body></html>") == nil)
    }

    @Test func returnsEmptyListWhenSiteFindsNothing() {
        #expect(OfferingParser.parseCalendar(html: Fixtures.emptyCalendarPage, baseURL: baseURL) == [])
    }

    @Test func returnsEmptyListForEmptyTable() {
        #expect(OfferingParser.parseCalendar(html: "<table><tbody>\n</tbody></table>") == [])
    }

    @Test func parsesAnnouncementDetails() {
        let details = OfferingParser.parseDetails(html: Fixtures.announcementPage)
        #expect(details.interestRate == 10)
        #expect(details.isin == "LV0000104271")
        #expect(details.priceOfSecurity == "EUR 1004.2662 (100.42662%)")
        #expect(details.minimumInvestment == "EUR 1004.2662 (1 bond)")
        #expect(details.settlementDate == "02.12.2026")
    }

    @Test func parsesCommaDecimalInterestRate() {
        let details = OfferingParser.parseDetails(html: "<td>Interest rate</td><td>7,25 %</td>")
        #expect(details.interestRate == 7.25)
    }

    @Test func leavesMissingDetailsEmpty() {
        #expect(OfferingParser.parseDetails(html: "<p>No terms here.</p>") == OfferingDetails())
    }

    // MARK: - Other wordings, each taken from a real announcement

    @Test(arguments: [
        ("3 500 bonds of Volta SKAI OÜ bonds (ISIN: EE0000002475) are being publicly offered", "EE0000002475"),
        ("<td>ISIN</td><td>EE0000003499</td>", "EE0000003499"),
        ("registered in Nasdaq CSD SE under ISIN code EE0000003515. The public offering", "EE0000003515"),
        ("Eesti väärtpaberite registris ISIN koodiga EE0000005791. Võlakirjade", "EE0000005791"),
        ("ISIN-kood - EE0000005791; väärtpaberite arv", "EE0000005791"),
    ])
    func parsesISINWordings(html: String, isin: String) {
        #expect(OfferingParser.parseDetails(html: html).isin == isin)
    }

    @Test(arguments: [
        ("maturity date 1 April 2037 and fixed interest rate of 6.25% per annum, payable quarterly", 6.25),
        ("Yook will pay interest on the bonds quarterly at a fixed rate of 11.00% per annum.", 11),
        ("The bonds bear interest at a fixed rate of 6.5% per annum, calculated on a 30/360 basis", 6.5),
        ("Interest rate – 10 per cent; Yield – 10 per cent", 10),
        ("kvartaalselt intressi fikseeritud intressimääraga 11,00% aastas", 11),
    ])
    func parsesInterestRateWordings(html: String, rate: Double) {
        #expect(OfferingParser.parseDetails(html: html).interestRate == rate)
    }

    @Test(arguments: [
        (
            "<td>Price of one share</td><td>EUR 4.68</td><td>Minimum investment amount</td><td>EUR 4.68 (1 share)</td>",
            "EUR 4.68"
        ),
        ("<td>Price of one investment unit</td><td>EUR 1.00</td><td>Minimum investment amount</td>", "EUR 1.00"),
        ("<td>Issue price</td><td>EUR 500</td><td>Interest rate</td><td>7% per annum</td>", "EUR 500"),
        ("<td>Bond price</td><td>1,000 euros</td><td>Interest rate</td><td>8.3% per annum</td>", "1,000 euros"),
        ("The bonds are offered at a price of EUR 1,000 per bond. The bonds will be registered", "EUR 1,000"),
        ("The offer price is EUR 0.40, of which EUR 0.10 is the book value of the share", "EUR 0.40"),
        ("Number of Bonds Price (per Bond): EUR 1,000 Transaction Amount", "EUR 1,000"),
        ("hind ühe võlakirja kohta - 500 eurot; vastaspool - Aktsiaselts Modera", "500 eurot"),
    ])
    func parsesPriceWordings(html: String, price: String) {
        #expect(OfferingParser.parseDetails(html: html).priceOfSecurity == price)
    }

    @Test(arguments: [
        ("Settlement date February 25, 2026 *Subscription order collection deadline", "25.02.2026"),
        ("Settlement date 14 May 2026 * account operators’ closing times", "14.05.2026"),
        ("<td>Settlement</td><td>On or about 20&nbsp;March 2026</td>", "20.03.2026"),
        ("Settlement of the Offering on or about 1 April 2026 First trading day on or about 2 April", "01.04.2026"),
        ("Settlement of the offer 25 September 2026 or a date close to this", "25.09.2026"),
        ("Settlement and payment for the new shares On or about 10 December 2026", "10.12.2026"),
        ("Value Date On or about 26 March 2026 Maturity Date 26 March 2030", "26.03.2026"),
        ("<td>Pakkumise arveldus</td><td>8. detsember 2026 või sellele lähedasel kuupäeval</td>", "08.12.2026"),
    ])
    func parsesSettlementDateWordings(html: String, date: String) {
        #expect(OfferingParser.parseDetails(html: html).settlementDate == date)
    }

    @Test(arguments: [
        ("January", "01"), ("February", "02"), ("March", "03"), ("April", "04"), ("May", "05"), ("June", "06"),
        ("July", "07"), ("August", "08"), ("September", "09"), ("October", "10"), ("November", "11"),
        ("December", "12"), ("jaanuar", "01"), ("veebruar", "02"), ("märts", "03"), ("aprill", "04"), ("mai", "05"),
        ("juuni", "06"), ("juuli", "07"), ("august", "08"), ("september", "09"), ("oktoober", "10"),
        ("november", "11"), ("detsember", "12"),
    ])
    func parsesMonthNamesInEnglishAndEstonian(name: String, month: String) {
        #expect(
            OfferingParser.parseDetails(html: "Settlement date 5 \(name) 2026").settlementDate == "05.\(month).2026")
    }

    /// These mention prices, settlement and interest without stating the term itself. A blank beats a wrong value.
    @Test func ignoresTextThatDoesNotStateATerm() {
        let html = """
            <p>Up to 4,000 bonds with a nominal value of EUR 1,000 each. Interest payments Quarterly (26 June,
            26 September). Orders are accepted only at the issue price specified in the final terms. The amount stays
            blocked until settlement of the Offering is completed. Type of settlement: delivery versus payment.
            First trading day 2 April 2026.</p>
            """
        #expect(OfferingParser.parseDetails(html: html) == OfferingDetails())
    }

    @Test func decodesNonBreakingSpacesInAmounts() {
        let html = """
            <tr><td>Price of one security</td><td>EUR 1&nbsp;017.50 (101.75%)</td></tr>
            <tr><td>Minimum investment amount</td><td>EUR 1&nbsp;017.50 (1 bond)</td></tr>
            <tr><td>Interest rate</td><td>9.00%</td></tr>
            """
        let details = OfferingParser.parseDetails(html: html)
        #expect(details.priceOfSecurity == "EUR 1 017.50 (101.75%)")
        #expect(details.minimumInvestment == "EUR 1 017.50 (1 bond)")
    }

    // MARK: - Page links

    @Test func findsTheNextPage() {
        let html = Fixtures.calendarPage(ticker: "A", next: 2)
        let query = "filter=1&from=2026-01-01&to=2026-12-31&category=227&page=2"
        #expect(
            OfferingParser.nextPageURL(html: html, baseURL: baseURL)?.absoluteString
                == "https://nasdaqbaltic.com/statistics/en/calendar?\(query)")
    }

    @Test func findsNoNextPageOnTheLastOrOnlyPage() {
        let lastPage = Fixtures.calendarPage(ticker: "A", next: nil)
        #expect(OfferingParser.nextPageURL(html: lastPage, baseURL: baseURL) == nil)
        #expect(OfferingParser.nextPageURL(html: Fixtures.calendarPage, baseURL: baseURL) == nil)
        #expect(OfferingParser.nextPageURL(html: Fixtures.emptyCalendarPage, baseURL: baseURL) == nil)
    }
}
