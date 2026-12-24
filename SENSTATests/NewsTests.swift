import Foundation
import Testing

@testable import SENSTA

private final class NewsFixtureMarker {}

@MainActor struct NewsTests {
  private let baseURL = URL(string: "https://example.com/goapi/")!

  @Test func splitsProductionArticleAndDropsEmptyParagraphs() {
    let html =
      "<p><strong>요약 &amp; 안내</strong></p><p><br></p><h2>핵심 내용</h2>"
      + "<ul><li>첫째</li><li>둘째</li></ul><hr><p>끝 <a href=\"https://a.b/?x=1\">원문</a></p>"
    #expect(
      ArticleParser.blocks(from: html) == [
        .paragraph("<strong>요약 &amp; 안내</strong>"), .heading("핵심 내용"),
        .listItem("첫째", number: nil), .listItem("둘째", number: nil), .divider,
        .paragraph("끝 <a href=\"https://a.b/?x=1\">원문</a>"),
      ])
  }

  @Test func readsNumberedItemsQuotesAndImages() {
    let html =
      "<ol><li><p>하나</p></li><li><p>둘</p></li></ol><blockquote><p>인용</p></blockquote>"
      + "<p><img src=\"/upload/a.webp\" alt=\"사진\"></p>태그 없는 글"
    #expect(
      ArticleParser.blocks(from: html) == [
        .listItem("하나", number: 1), .listItem("둘", number: 2), .quote("인용"),
        .image(source: "/upload/a.webp", description: "사진"), .paragraph("태그 없는 글"),
      ])
  }

  @Test func inlineTextKeepsEmphasisAndOnlyWebLinks() throws {
    let text = ArticleParser.inlineText(
      from: "<strong>굵게</strong> <a href=\"https://a.b/?x=1&amp;y=2\">원문</a>"
        + "<a href=\"javascript:alert(1)\">막힘</a><br>끝")
    #expect(String(text.characters) == "굵게 원문막힘\n끝")
    #expect(text.runs.compactMap(\.link) == [URL(string: "https://a.b/?x=1&y=2")!])
    #expect(text.runs.first?.inlinePresentationIntent == .stronglyEmphasized)
  }

  @Test func decodesEntitiesOnlyOnce() {
    #expect("A &amp; B &#x27;C&#39;".decodedHTMLEntities == "A & B 'C'")
    #expect("&amp;lt;b&amp;gt;".decodedHTMLEntities == "&lt;b&gt;")
    #expect("&#zz; &# 100%".decodedHTMLEntities == "&#zz; &# 100%")
  }

  @Test func readingTimeAndRelativeDateFollowAndroidRules() throws {
    #expect(ArticleParser.readingMinutes("<p></p>") == 1)
    #expect(ArticleParser.readingMinutes("<p>\(String(repeating: "가", count: 450))</p>") == 1)
    #expect(ArticleParser.readingMinutes("<p>\(String(repeating: "가", count: 451))</p>") == 2)
    let now = try Date("2026-12-23T12:00:00+09:00", strategy: .iso8601)
    #expect(NewsDate.text(for: now.addingTimeInterval(60), now: now) == "방금 전")
    #expect(NewsDate.text(for: now.addingTimeInterval(-5 * 60), now: now) == "5분 전")
    #expect(NewsDate.text(for: now.addingTimeInterval(-23 * 3600), now: now) == "23시간 전")
    #expect(NewsDate.text(for: now.addingTimeInterval(-6 * 86400), now: now) == "6일 전")
    #expect(NewsDate.text(for: now.addingTimeInterval(-7 * 86400), now: now) == "2026년 12월 16일")
  }

  @Test func newsRequestsUseNewsBoardAndCountViews() throws {
    func query(_ request: URLRequest) -> [String: String] {
      let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
      return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }
    let list = query(
      try PhotoFeedEndpoint.makeRequest(
        apiBaseURL: baseURL, page: 2, keyword: "AI", option: .hashtag, board: .news))
    #expect(list == ["id": "news", "page": "2", "option": "3", "keyword": "AI"])
    let view = query(
      try PhotoPostDetailEndpoint.makeRequest(
        apiBaseURL: baseURL, postID: 301, board: .news, countsView: true))
    #expect(view["id"] == "news")
    #expect(view["needUpdateHit"] == "1")
  }

  @Test func shareURLFollowsBoard() throws {
    let url = Bundle(for: NewsFixtureMarker.self).url(
      forResource: "board-view-photo", withExtension: "json")!
    var json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    var result = json["result"] as! [String: Any]
    var config = result["config"] as! [String: Any]
    config["id"] = "news"
    result["config"] = config
    json["result"] = result
    let detail = try JSONDecoder().decode(
      BoardViewResponseDTO.self, from: JSONSerialization.data(withJSONObject: json)
    ).makePhotoPostDetail(apiBaseURL: baseURL)
    #expect(detail.shareURL?.absoluteString == "https://example.com/board/news/101")
  }

  @Test func articleCountsViewOnlyOnceAndKeepsContentOnFailure() async {
    let service = ArticleScript()
    let model = NewsArticleModel(postID: 301, service: service)
    await model.load(account: nil)
    guard case .loaded = model.state else {
      Issue.record("기사를 불러오지 못했습니다")
      return
    }
    await model.load(account: nil)
    #expect(await service.countedViews == [true, false])
    await service.fail()
    let loaded = model.state
    await model.load(account: nil)
    #expect(model.state == loaded)
  }

  @Test func notificationKnowsNewsBoard() throws {
    let data = Data(
      #"{"success":true,"error":"","code":0,"result":[{"uid":1,"fromUser":{"uid":9,"name":"빛","profile":""},"type":3,"id":"news","boardType":0,"postUid":301,"checked":false,"timestamp":1}]}"#
        .utf8)
    let items = try JSONDecoder().decode(PhotoNotificationResponseDTO.self, from: data)
      .makeNotifications(apiBaseURL: baseURL)
    #expect(items.first?.isNews == true)
  }
}

private actor ArticleScript: PhotoPostDetailServing {
  private(set) var countedViews: [Bool] = []
  private var fails = false

  func fail() { fails = true }
  func fetchPost(id: Int) async throws -> PhotoPostDetail { throw NuboAPIError.invalidRequest }
  func fetchNewsArticle(id: Int, countsView: Bool) async throws -> PhotoPostDetail {
    if fails { throw NuboAPIError.networkUnavailable }
    countedViews.append(countsView)
    return PhotoPostDetail(
      post: PhotoPost(
        id: id, title: "소식", content: "<p>본문</p>", submitted: .distantPast, viewCount: 1,
        coverURL: nil, commentCount: 0,
        writer: PhotoPostWriter(id: 9, name: "Newsta", profileURL: nil, badgeKeys: [])),
      images: [], tags: [], attachments: [], previousPostID: nil, nextPostID: nil, shareURL: nil,
      boardID: 3)
  }
}
