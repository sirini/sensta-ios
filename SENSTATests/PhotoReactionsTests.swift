import Foundation
import Testing

@testable import SENSTA

private let likeBaseURL = URL(string: "https://example.com/goapi/")!
private let originalPair = AccountTokens(token: "old", refresh: "refresh-old")
private let newPair = AccountTokens(token: "new", refresh: "refresh-new")
private final class LikeFixtureMarker {}

@MainActor private final class LikeTokenStore: AccountTokenStoring {
  var value: AccountTokens? = originalPair
  func read() throws -> AccountTokens? { value }
  func save(_ tokens: AccountTokens) throws { value = tokens }
  func clear() throws { value = nil }
}

private actor LikeServiceStub: AccountServing {
  enum Mode { case normal, expired, rejected, pausedRefresh, pausedMutation, uncertainMutation }
  let mode: Mode
  var refreshCount = 0
  var mutationCount = 0
  var requestCount = 0
  var reaction: String?
  var continuation: CheckedContinuation<Void, Never>?
  init(_ mode: Mode = .normal) { self.mode = mode }
  func signin(email: String, password: String) async throws -> (AccountUser, AccountTokens) {
    (try await load(token: ""), originalPair)
  }
  func load(token: String) async throws -> AccountUser {
    AccountUser(uid: 7, name: "사진가", id: "photo@example.com", blocked: false)
  }
  func logout(token: String) async throws {}
  func refresh(_ refresh: String) async throws -> AccountTokens {
    refreshCount += 1
    if mode == .pausedRefresh { await withCheckedContinuation { continuation = $0 } }
    if mode == .rejected { throw NuboAPIError.server(code: 4, message: "") }
    return newPair
  }
  func choose(_ value: String?) { reaction = value }
  func resume() {
    continuation?.resume()
    continuation = nil
  }
  private var reactionFields: [String: Any] {
    var counts = ["like": 4, "fire": 1]
    if let reaction { counts[reaction, default: 0] += 1 }
    return ["reactions": counts, "myReaction": reaction ?? NSNull() as Any]
  }
  func data(for request: URLRequest) async throws -> Data {
    requestCount += 1
    if [.expired, .rejected, .pausedRefresh].contains(mode),
      request.value(forHTTPHeaderField: "Authorization") == "Bearer old"
    {
      throw NuboAPIError.httpStatus(401)
    }
    if request.httpMethod == "PATCH" {
      mutationCount += 1
      let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
      reaction = body["reaction"] as? String
      if mode == .pausedMutation { await withCheckedContinuation { continuation = $0 } }
      if mode == .uncertainMutation { throw NuboAPIError.networkFailure }
      return try JSONSerialization.data(withJSONObject: [
        "success": true, "code": 0, "result": reactionFields,
      ])
    }
    let url = Bundle(for: LikeFixtureMarker.self).url(
      forResource: "board-view-photo", withExtension: "json")!
    var json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    var result = json["result"] as! [String: Any]
    var post = result["post"] as! [String: Any]
    post.merge(reactionFields) { _, new in new }
    result["post"] = post
    json["result"] = result
    return try JSONSerialization.data(withJSONObject: json)
  }
}

@MainActor struct PhotoReactionsTests {
  private func setup(_ service: LikeServiceStub) async -> (AccountSession, LikeTokenStore) {
    let store = LikeTokenStore()
    let session = AccountSession(service: service, store: store, apiBaseURL: likeBaseURL)
    await session.restore()
    return (session, store)
  }

  private let post = PhotoPost(
    id: 101, title: "사진", content: "", submitted: .distantPast, viewCount: 0, coverURL: nil,
    commentCount: 0, reactions: ReactionState(counts: [.like: 4, .fire: 1]),
    writer: PhotoPostWriter(id: 42, name: "사진가", profileURL: nil, badgeKeys: []))

  private func post(_ state: ReactionState) -> PhotoPost {
    var post = post
    post.reactions = state
    return post
  }

  @Test func bodyKeepsExplicitNullForCancellation() throws {
    for (target, path, key) in [
      (ReactionEndpoint.Target.post(101), "/goapi/board/reaction", "postUid"),
      (.comment(101), "/goapi/comment/reaction", "commentUid"),
    ] {
      let set = try ReactionEndpoint.request(
        baseURL: likeBaseURL, boardID: 2, target: target, reaction: .thumbsup)
      let body = try JSONSerialization.jsonObject(with: set.httpBody!) as! [String: Any]
      #expect(set.url?.path == path)
      #expect(set.httpMethod == "PATCH")
      #expect(body.count == 3)
      #expect(body["boardUid"] as? Int == 2)
      #expect(body[key] as? Int == 101)
      #expect(body["reaction"] as? String == "thumbsup")

      let cancel = try ReactionEndpoint.request(
        baseURL: likeBaseURL, boardID: 2, target: target, reaction: nil)
      let cancelBody = try JSONSerialization.jsonObject(with: cancel.httpBody!) as! [String: Any]
      #expect(cancelBody["reaction"] is NSNull)
    }
    #expect(throws: NuboAPIError.invalidRequest) {
      try ReactionEndpoint.request(
        baseURL: likeBaseURL, boardID: 0, target: .post(101), reaction: .like)
    }
  }

  @Test func catalogMatchesServerKinds() {
    #expect(
      Set(PhotoReaction.allCases.map(\.rawValue)) == [
        "like", "best", "facepalm", "hmm", "laugh", "celebrate", "fire", "support", "sad", "eyes",
        "thumbsup", "love", "clap", "wow", "thanks", "perfect", "rocket", "idea", "camera",
        "coffee",
      ])
  }

  @Test func decodesUnknownKindsAndLegacyLikes() {
    let state = ReactionState(reactions: ["like": 2, "future": 9, "sad": 0], myReaction: "future")
    #expect(state == ReactionState(counts: [.like: 2]))
    #expect(
      ReactionState(reactions: nil, myReaction: nil, like: 3, liked: true)
        == ReactionState(counts: [.like: 3], mine: .like))
  }

  @Test func transitionMovesMyReactionAndFoldsRareKinds() {
    let start = ReactionState(counts: [.like: 1, .fire: 5, .sad: 2, .eyes: 3], mine: .like)
    let changed = start.changed(to: .coffee)
    #expect(changed.count(.like) == 0)
    #expect(changed.count(.coffee) == 1)
    #expect(changed.total == start.total)
    #expect(changed.changed(to: nil).total == start.total - 1)
    // 좋아요는 0개여도 보이고, 내 선택은 개수가 적어도 접히지 않는다.
    #expect(changed.visible(maxKinds: 2) == [.like, .fire, .coffee])
    #expect(ReactionState().visible(maxKinds: 3) == [.like])
  }

  @Test func setsReplacesAndCancelsReaction() async {
    let service = LikeServiceStub()
    let (account, _) = await setup(service)
    let store = account.postReactions
    #expect(store.state(for: post).mine == nil)
    await store.set(.like, post: post, boardID: 2, account: account)
    #expect(store.state(for: post) == ReactionState(counts: [.like: 5, .fire: 1], mine: .like))
    await store.set(.fire, post: post, boardID: 2, account: account)
    #expect(store.state(for: post) == ReactionState(counts: [.like: 4, .fire: 2], mine: .fire))
    await store.set(nil, post: post, boardID: 2, account: account)
    #expect(store.state(for: post) == ReactionState(counts: [.like: 4, .fire: 1]))
    #expect(await service.mutationCount == 3)
  }

  @Test func loadsPersonalStateForAnonymousDetail() async {
    let service = LikeServiceStub()
    let (account, _) = await setup(service)
    await service.choose("fire")
    await account.postReactions.load(postID: 101, account: account)
    #expect(account.postReactions.state(for: post).mine == .fire)
  }

  @Test func staleListDoesNotOverwriteNewerReaction() async {
    let (account, _) = await setup(LikeServiceStub())
    let store = account.postReactions
    let requestedAt = store.revision
    await store.set(.like, post: post, boardID: 2, account: account)
    store.adopt([post], requestedAt: requestedAt)
    #expect(store.state(for: post).mine == .like)
    let newer = ReactionState(counts: [.sad: 1])
    store.adopt([post(newer)], requestedAt: store.revision)
    #expect(store.state(for: post) == newer)
    // 로그아웃 전에 시작한 조회는 새 세션에 섞이지 않는다.
    let beforeReset = store.revision
    store.reset()
    store.adopt([post(newer)], requestedAt: beforeReset)
    #expect(store.state(for: post) == post.reactions)
  }

  @Test func concurrentExpiredRequestsShareRotationAndSavePair() async throws {
    let service = LikeServiceStub(.pausedRefresh)
    let (account, store) = await setup(service)
    let request = try PhotoPostDetailEndpoint.makeRequest(apiBaseURL: likeBaseURL, postID: 101)
    let first = Task { try await account.sendAuthenticated(request) }
    while await service.refreshCount == 0 { await Task.yield() }
    let second = Task { try await account.sendAuthenticated(request) }
    while await service.requestCount < 2 { await Task.yield() }
    await service.resume()
    _ = try await first.value
    _ = try await second.value
    #expect(await service.refreshCount == 1)
    #expect(store.value == newPair)
  }

  @Test func rejectedRefreshRemovesAuthentication() async throws {
    let service = LikeServiceStub(.rejected)
    let (account, store) = await setup(service)
    let request = try PhotoPostDetailEndpoint.makeRequest(apiBaseURL: likeBaseURL, postID: 101)
    await #expect(throws: NuboAPIError.httpStatus(401)) {
      try await account.sendAuthenticated(request)
    }
    #expect(account.user == nil)
    #expect(store.value == nil)
  }

  @Test func preventsTokenDeliveryOutsideConfiguredAPI() async throws {
    let service = LikeServiceStub()
    let (account, _) = await setup(service)
    for url in [
      "https://other.example/goapi/board/view", "https://example.com/not-goapi/board/view",
    ] {
      await #expect(throws: NuboAPIError.invalidRequest) {
        try await account.sendAuthenticated(URLRequest(url: URL(string: url)!))
      }
    }
    #expect(await service.requestCount == 0)
  }

  @Test func optimisticStateIgnoresDuplicateTapAndLateLogoutResponse() async {
    let service = LikeServiceStub(.pausedMutation)
    let (account, _) = await setup(service)
    let store = account.postReactions
    let first = Task { await store.set(.like, post: post, boardID: 2, account: account) }
    while await service.mutationCount == 0 { await Task.yield() }
    #expect(store.state(for: post).mine == .like)
    await store.set(.sad, post: post, boardID: 2, account: account)
    #expect(await service.mutationCount == 1)
    await account.logout()
    await service.resume()
    await first.value
    #expect(store.state(for: post) == post.reactions)
  }

  @Test func logoutDuringRefreshDoesNotResurrectTokens() async throws {
    let service = LikeServiceStub(.pausedRefresh)
    let (account, store) = await setup(service)
    let request = try PhotoPostDetailEndpoint.makeRequest(apiBaseURL: likeBaseURL, postID: 101)
    let pending = Task { try await account.sendAuthenticated(request) }
    while await service.refreshCount == 0 { await Task.yield() }
    await account.logout()
    await service.resume()
    await #expect(throws: CancellationError.self) { try await pending.value }
    #expect(account.user == nil)
    #expect(store.value == nil)
    #expect(await service.requestCount == 1)
  }

  @Test func failureRollsBackAndAllowsRetry() async {
    let service = LikeServiceStub(.uncertainMutation)
    let (account, _) = await setup(service)
    let store = account.postReactions
    await store.set(.like, post: post, boardID: 2, account: account)
    #expect(store.state(for: post) == post.reactions)
    #expect(store.errors[101] != nil)
    await store.set(.like, post: post, boardID: 2, account: account)
    #expect(await service.mutationCount == 2)
  }
}
