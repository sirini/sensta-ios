import Foundation
import Observation
import SwiftUI

/// 웹·Android와 같은 순서로 보여 주는 리액션 20종. rawValue는 GOAPI가 주고받는 식별자다.
enum PhotoReaction: String, CaseIterable, Identifiable, Sendable {
  case like, thumbsup, love, laugh, wow, clap, celebrate, fire, perfect, best
  case support, thanks, coffee, idea, camera, rocket, eyes, hmm, sad, facepalm

  var id: String { rawValue }

  var emoji: String {
    switch self {
    case .like: "❤️"
    case .thumbsup: "👍"
    case .love: "😍"
    case .laugh: "😂"
    case .wow: "😮"
    case .clap: "👏"
    case .celebrate: "🎉"
    case .fire: "🔥"
    case .perfect: "💯"
    case .best: "🙌"
    case .support: "🫂"
    case .thanks: "🙏"
    case .coffee: "☕️"
    case .idea: "💡"
    case .camera: "📸"
    case .rocket: "🚀"
    case .eyes: "👀"
    case .hmm: "🤔"
    case .sad: "😢"
    case .facepalm: "🤦"
    }
  }

  var label: String {
    switch self {
    case .like: "좋아요"
    case .thumbsup: "공감해요"
    case .love: "반했어요"
    case .laugh: "웃겨요"
    case .wow: "놀라워요"
    case .clap: "잘했어요"
    case .celebrate: "축하해요"
    case .fire: "멋져요"
    case .perfect: "완벽해요"
    case .best: "최고"
    case .support: "응원해요"
    case .thanks: "고마워요"
    case .coffee: "수고했어요"
    case .idea: "유익해요"
    case .camera: "잘 찍었어요"
    case .rocket: "기대돼요"
    case .eyes: "주목해요"
    case .hmm: "글쎄요"
    case .sad: "슬퍼요"
    case .facepalm: "아차"
    }
  }
}

/// 종류별 개수와 내가 남긴 리액션. 한 사람은 한 대상에 하나만 남길 수 있다.
struct ReactionState: Equatable, Sendable {
  var counts: [PhotoReaction: Int] = [:]
  var mine: PhotoReaction?

  init(counts: [PhotoReaction: Int] = [:], mine: PhotoReaction? = nil) {
    self.counts = counts
    self.mine = mine
  }

  /// 앱이 모르는 새 종류는 무시하고, reactions가 없는 이전 서버 응답은 좋아요만 옮긴다.
  init(reactions: [String: Int]?, myReaction: String?, like: Int = 0, liked: Bool = false) {
    guard let reactions else {
      counts = like > 0 ? [.like: like] : [:]
      mine = liked ? .like : nil
      return
    }
    for reaction in PhotoReaction.allCases {
      if let count = reactions[reaction.rawValue], count > 0 { counts[reaction] = count }
    }
    mine = myReaction.flatMap(PhotoReaction.init(rawValue:))
  }

  var total: Int { counts.values.reduce(0, +) }

  func count(_ reaction: PhotoReaction) -> Int { counts[reaction] ?? 0 }

  /// 누가 남겼거나 내가 고른 종류만 정해진 순서로 돌려준다.
  var present: [PhotoReaction] {
    PhotoReaction.allCases.filter { count($0) > 0 || $0 == mine }
  }

  /// 내 리액션을 next로 바꾼 상태. nil이면 취소한다.
  func changed(to next: PhotoReaction?) -> ReactionState {
    guard next != mine else { return self }
    var counts = counts
    if let mine { counts[mine] = max(0, count(mine) - 1) }
    if let next { counts[next] = count(next) + 1 }
    return ReactionState(counts: counts.filter { $0.value > 0 }, mine: next)
  }

  /// 좋아요는 항상 보인다. 접을 때는 내 선택과 개수가 많은 종류를 남기되 표시 순서는 유지한다.
  func visible(maxKinds: Int) -> [PhotoReaction] {
    let others = present.filter { $0 != .like }
    guard others.count > maxKinds else { return [.like] + others }
    let ranked = others.enumerated().sorted { lhs, rhs in
      let left = lhs.element == mine ? Int.max : count(lhs.element)
      let right = rhs.element == mine ? Int.max : count(rhs.element)
      return left == right ? lhs.offset < rhs.offset : left > right
    }
    let kept = Set(ranked.prefix(maxKinds).map(\.element))
    return [.like] + others.filter(kept.contains)
  }
}

enum ReactionEndpoint {
  enum Target {
    case post(Int)
    case comment(Int)
  }

  /// 취소는 reaction에 null을 그대로 보내야 한다. 필드가 빠지면 서버가 요청을 거부한다.
  static func request(baseURL: URL, boardID: Int, target: Target, reaction: PhotoReaction?)
    throws -> URLRequest
  {
    let path: String
    let targetKey: String
    let targetID: Int
    switch target {
    case .post(let id): (path, targetKey, targetID) = ("board/reaction", "postUid", id)
    case .comment(let id): (path, targetKey, targetID) = ("comment/reaction", "commentUid", id)
    }
    guard boardID > 0, targetID > 0 else { throw NuboAPIError.invalidRequest }
    var request = try AccountEndpoint.request(baseURL: baseURL, path: path, method: "PATCH")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    let reactionValue: Any = reaction?.rawValue ?? NSNull()
    request.httpBody = try JSONSerialization.data(withJSONObject: [
      "boardUid": boardID, targetKey: targetID, "reaction": reactionValue,
    ])
    return request
  }

  struct Response: Decodable {
    let success: Bool
    let code: Int
    let result: Result?

    struct Result: Decodable {
      let reactions: [String: Int]
      let myReaction: String?
    }

    func state() throws -> ReactionState {
      guard success, code == 0 else { throw NuboAPIError.server(code: code, message: "") }
      guard let result else { throw NuboAPIError.malformedResponse }
      return ReactionState(reactions: result.reactions, myReaction: result.myReaction)
    }
  }
}

/// 사진과 소식의 리액션을 한곳에 모아 피드·탐색·상세·소식 화면이 같은 값을 보이게 한다.
/// 게시글 번호는 게시판 사이에서 겹치지 않는다.
@MainActor @Observable
final class PostReactions {
  private struct Entry: Equatable {
    var state: ReactionState
    var isPending = false
    var revision: Int
  }

  private var entries: [Int: Entry] = [:]
  private(set) var errors: [Int: String] = [:]
  /// 조회를 시작할 때 기억해 두었다가, 그 뒤에 바뀐 로컬 상태를 오래된 응답이 덮지 않게 한다.
  @ObservationIgnored private(set) var revision = 0
  @ObservationIgnored private var resetRevision = 0

  func state(for post: PhotoPost) -> ReactionState { entries[post.id]?.state ?? post.reactions }

  func reset() {
    resetRevision = advance()
    entries = [:]
    errors = [:]
  }

  /// 로그인한 요청으로 받은 게시글의 리액션을 받아들인다.
  func adopt(_ posts: [PhotoPost], requestedAt requestRevision: Int) {
    guard requestRevision >= resetRevision else { return }
    var updated = entries
    for post in posts {
      if let entry = updated[post.id], entry.isPending || entry.revision > requestRevision {
        continue
      }
      updated[post.id] = Entry(state: post.reactions, revision: requestRevision)
    }
    if updated != entries { entries = updated }
  }

  /// 익명으로 연 상세에 내가 남긴 리액션을 채운다.
  func load(postID: Int, account: AccountSession) async {
    guard account.user != nil, let baseURL = account.apiBaseURL else { return }
    let requestRevision = revision
    do {
      let request = try PhotoPostDetailEndpoint.makeRequest(apiBaseURL: baseURL, postID: postID)
      let data = try await account.sendAuthenticated(request)
      let detail = try JSONDecoder().decode(BoardViewResponseDTO.self, from: data)
        .makePhotoPostDetail(apiBaseURL: baseURL)
      guard detail.post.id == postID else { return }
      adopt([detail.post], requestedAt: requestRevision)
    } catch {
      // 개수는 이미 보이고 있고, 리액션을 남기면 서버가 정확한 상태를 돌려준다.
    }
  }

  /// 화면을 먼저 바꾸고 서버 응답으로 확정한다. 원하는 결과를 그대로 보내므로 다시 시도해도 안전하다.
  func set(_ reaction: PhotoReaction?, post: PhotoPost, boardID: Int, account: AccountSession)
    async
  {
    guard account.user != nil, let baseURL = account.apiBaseURL,
      entries[post.id]?.isPending != true
    else { return }
    let previous = state(for: post)
    let started = advance()
    errors[post.id] = nil
    entries[post.id] = Entry(
      state: previous.changed(to: reaction), isPending: true, revision: started)
    do {
      let request = try ReactionEndpoint.request(
        baseURL: baseURL, boardID: boardID, target: .post(post.id), reaction: reaction)
      let data = try await account.sendAuthenticated(request)
      let state = try JSONDecoder().decode(ReactionEndpoint.Response.self, from: data).state()
      guard started > resetRevision else { return }
      entries[post.id] = Entry(state: state, revision: advance())
    } catch {
      guard started > resetRevision else { return }
      entries[post.id] = Entry(state: previous, revision: advance())
      errors[post.id] = "리액션을 남기지 못했어요. 다시 시도해 주세요."
    }
  }

  private func advance() -> Int {
    revision += 1
    return revision
  }
}

private struct AccountEnvironmentKey: EnvironmentKey {
  static let defaultValue: AccountSession? = nil
}

extension EnvironmentValues {
  var accountSession: AccountSession? {
    get { self[AccountEnvironmentKey.self] }
    set { self[AccountEnvironmentKey.self] = newValue }
  }
}
