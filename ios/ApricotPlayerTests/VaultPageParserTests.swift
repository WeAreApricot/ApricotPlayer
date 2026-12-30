import Foundation
import Testing
@testable import ApricotPlayer

struct VaultPageParserTests {
    @Test func readsRecentTitlesBySection() {
        let page = VaultPageParser.parse(VaultSample.homePage)
        #expect(page.titles(in: .movies, section: VaultCategory.movies.recentSection) == [VaultSample.movie])
        #expect(page.titles(in: .shows, section: VaultCategory.shows.recentSection) == [VaultSample.show])
    }

    @Test func readsLoginForm() {
        let page = VaultPageParser.parse(VaultSample.loginPage)
        #expect(page.token == "t&1")
        #expect(page.hasPasswordField)
    }

    @Test func readsNextPageOnlyFromAudioVault() {
        let link = #"<a href="https://direct.audiovault.net/movies?search=a&amp;page=2" rel="next">›</a>"#
        #expect(VaultPageParser.parse(link).nextPage?.query() == "search=a&page=2")
        #expect(VaultPageParser.parse(#"<a href="https://example.com/movies?page=2" rel="next">›</a>"#).nextPage == nil)
    }

    @Test(arguments: ["", "<", "<!--", "<td", "<a href=", "<a href='", "</", "<script>", "&#xFFFFFF;", "<tr><td>1</td></tr></td>"])
    func survivesBrokenPages(_ html: String) {
        #expect(VaultPageParser.parse(html).records.isEmpty)
    }

    @Test func escapesQuery() {
        let url = VaultAddress.catalog(.shows, query: "star & co+č")
        #expect(url.absoluteString == "https://direct.audiovault.net/shows?search=star%20%26%20co%2B%C4%8D")
    }

    @Test(arguments: [
        "http://direct.audiovault.net/login", "https://audiovault.net.example.com/", "https://user@direct.audiovault.net/"
    ])
    func refusesUntrustedAddresses(_ address: String) throws {
        #expect(try VaultAddress.isTrusted(#require(URL(string: address))) == false)
    }

    @Test func sendsLoginFormOnlyToAudioVault() throws {
        var login = URLRequest(url: VaultAddress.login)
        login.httpMethod = "POST"
        let storage = URLRequest(url: try #require(URL(string: "https://files.example.com/a.mp3")))
        let plain = URLRequest(url: try #require(URL(string: "http://direct.audiovault.net/")))
        #expect(VaultRedirectPolicy.allows(storage, from: login) == false)
        #expect(VaultRedirectPolicy.allows(storage, from: URLRequest(url: VaultSample.movie.downloadURL)))
        #expect(VaultRedirectPolicy.allows(plain, from: nil) == false)
        #expect(VaultRedirectPolicy.allows(URLRequest(url: VaultAddress.home), from: login))
    }
}
