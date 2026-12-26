import Foundation

private final class FixtureProtocol: URLProtocol {
    static var bytes = Data()
    static var status = 200
    static var length: Int?
    static var responseURL = ReleaseNotice.api
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        precondition(request.url == ReleaseNotice.api)
        let headers = Self.length.map { ["Content-Length": String($0)] } ?? [:]
        let reply = HTTPURLResponse(url: Self.responseURL, statusCode: Self.status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: reply, cacheStoragePolicy: .notAllowed)
        for i in stride(from: 0, to: Self.bytes.count, by: 32_768) {
            client?.urlProtocol(self, didLoad: Self.bytes.subdata(in: i..<min(i+32_768,Self.bytes.count)))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main enum UpdateChecks {
    @MainActor static func main() async throws {
        var passed = 0
        func expect(_ actual: Bool, _ why: String) {
            if !actual { print("FAIL",why); exit(1) }
            passed += 1; print("PASS",why)
        }
        func release(_ tag: String, _ url: String? = nil, draft: Bool = false, preview: Bool = false) -> ReleaseNotice {
            ReleaseNotice(tag_name: tag, html_url: url ?? ReleaseNotice.pagePrefix+tag, draft:draft, prerelease:preview)
        }
        func wait(_ checker: UpdateChecker) async throws {
            for _ in 0..<500 where checker.state == .checking { try await Task.sleep(nanoseconds:1_000_000) }
            expect(checker.state != .checking,"asynchronous check settled")
        }
        for tag in ["v2.0-beta", "v2..1", "3.", "4/5", "٠.٥", "-2", "v", "1.02", String(repeating:"9",count:50)] {
            expect(release(tag).verified == nil,"reject malformed stable tag "+tag)
        }
        expect(release("v0.6",draft:true).verified == nil,"draft refused")
        expect(release("v0.6",preview:true).verified == nil,"prerelease refused")
        for u in ["https://example.invalid/release","https://github.com/aghamorad/hello-word/releases/tag/v0.7","http://github.com/aghamorad/hello-word/releases/tag/v0.6"] {
            expect(release("v0.6",u).verified == nil,"link must be exact trusted HTTPS release with same tag")
        }
        expect(UpdateChecker.isNewer("v0.10", than:"0.9"),"version compares numerically")
        expect(!UpdateChecker.isNewer("v0.5.0", than:"0.5"),"trailing zero equality")
        expect(!UpdateChecker.isNewer("v1.0-b1", than:"0.5"),"malformed candidate can't be newer")
        expect(!UpdateChecker.isNewer("v1.0", than:"broken"),"invalid local version can't be compared")
        var count = 0, links = [URL](), fail = false, notices = 0
        let checker = UpdateChecker(version:"0.5",load:{
            count += 1; try await Task.sleep(nanoseconds:2_000_000)
            if fail { throw URLError(.notConnectedToInternet) }
            return release("v0.6")
        },opener:{ links.append($0) })
        checker.onChange = { notices += 1 }
        checker.openRelease(); expect(links.isEmpty,"can't open without verified result")
        for _ in 0..<100 { checker.check() }
        try await wait(checker)
        expect(count == 1 && notices == 2,"100 checks share one transaction")
        expect(checker.state == .stale && checker.stamp == "v0.6 IS OUT","valid newer notice")
        checker.openRelease(); expect(links.map(\.absoluteString) == [ReleaseNotice.pagePrefix+"v0.6"],"opens only fixed release URL")
        fail = true; checker.check()
        expect(checker.latest == nil && checker.releaseURL == nil,"retry clears stale link immediately")
        try await wait(checker);checker.openRelease()
        expect(checker.state == .unknown && links.count == 1,"failure can't open stale link or claim current")
        let unversioned = UpdateChecker(version:"unknown",load:{fatalError("must not fetch")}); unversioned.check()
        expect(unversioned.state == .unknown,"unversioned build does not reach network")
        let actual = Data(#"{"tag_name":"v0.6","html_url":"https://github.com/aghamorad/hello-word/releases/tag/v0.6","draft":false,"prerelease":false}"#.utf8)
        func transport(_ data:Data,status:Int=200,length:Int?=nil,url:URL=ReleaseNotice.api) async -> ReleaseNotice? {
            FixtureProtocol.bytes=data; FixtureProtocol.length=length;FixtureProtocol.status=status;FixtureProtocol.responseURL=url
            let c=URLSessionConfiguration.ephemeral; c.protocolClasses=[FixtureProtocol.self]
            return try? await ReleaseHTTP.fetch(configuration:c)
        }
        let good = await transport(actual)
        expect(good?.verified?.0=="0.6","bounded offline HTTP transaction accepts exact metadata")
        let wrong = await transport(actual,url:URL(string:"https://example.invalid/latest")!)
        expect(wrong == nil,"wrong final response URL refused")
        for code in [302,404,429] {
            let bad=await transport(actual,status:code);expect(bad == nil,"status \(code) refused")
        }
        let badLength = await transport(actual,length:ReleaseHTTP.limit + 1)
        expect(badLength == nil,"excess declared metadata size refused")
        let large=actual+Data(repeating:32,count:ReleaseHTTP.limit)
        let overflow=await transport(large)
        expect(overflow == nil,"incremental receive refuses oversized body with no declared size")
        let malformed=await transport(Data(#"{"tag_name":"v0.6"}"#.utf8))
        expect(malformed == nil,"incomplete metadata rejected")
        print("\(passed)/\(passed) offline update checks passed")
    }
}
