import Foundation

/// 앱이 다루는 NUBO 게시판.
enum NuboBoard: String, Sendable {
  case photo
  case news
}

struct PhotoFeedPage: Equatable, Sendable {
  let totalPostCount: Int
  let posts: [PhotoPost]
  var hasMorePages: Bool = false
  var boardID: Int? = nil
}

struct PhotoPost: Identifiable, Equatable, Sendable {
  let id: Int
  let title: String
  let content: String
  let submitted: Date
  let viewCount: Int
  let coverURL: URL?
  let commentCount: Int
  var reactions = ReactionState()
  let writer: PhotoPostWriter
}

struct PhotoPostWriter: Equatable, Sendable {
  let id: Int
  let name: String
  let profileURL: URL?
  let badgeKeys: [String]
}

struct BoardListResponseDTO: Decodable, Sendable {
  let success: Bool
  let error: String
  let code: Int
  let result: BoardListResultDTO?

  func makeFeedPage(apiBaseURL: URL, requestedPage: Int = 1) throws -> PhotoFeedPage {
    guard success, code == 0 else {
      throw NuboAPIError.server(code: code, message: error)
    }
    guard let result else {
      throw NuboAPIError.malformedResponse
    }

    let blockedWriterIDs = Set(result.blackList)
    let posts = result.posts
      .filter { !blockedWriterIDs.contains($0.writer.uid) }
      .map { $0.makePhotoPost(apiBaseURL: apiBaseURL) }

    // 공지는 매 페이지의 일반글 한도를 줄이며, 차단 필터 전 개수로 마지막 페이지를 판단한다.
    let pageSize = result.config.rowCount - result.notices.count
    let pageCount =
      pageSize > 0
      ? result.totalPostCount / pageSize + (result.totalPostCount % pageSize == 0 ? 0 : 1)
      : 0
    return PhotoFeedPage(
      totalPostCount: result.totalPostCount,
      posts: posts,
      hasMorePages: pageSize > 0 && result.posts.count >= pageSize && requestedPage < pageCount,
      boardID: result.config.uid
    )
  }
}

struct BoardListResultDTO: Decodable, Sendable {
  let totalPostCount: Int
  let config: BoardConfigDTO
  let notices: [BoardPostDTO]
  let posts: [BoardPostDTO]
  let blackList: [Int]
  let isAdmin: Bool
}

struct BoardConfigDTO: Decodable, Sendable {
  let uid: Int
  let id: String
  let name: String
  let rowCount: Int
}

struct BoardPostDTO: Decodable, Sendable {
  let uid: Int
  let title: String
  let content: String
  let submitted: Int64
  let modified: Int64
  let hit: Int
  let status: Int
  let category: BoardCategoryDTO
  let cover: String
  let comment: Int
  let like: Int
  let liked: Bool
  let reactions: [String: Int]?
  let myReaction: String?
  let writer: BoardWriterDTO

  func makePhotoPost(apiBaseURL: URL) -> PhotoPost {
    PhotoPost(
      id: uid,
      title: title.decodedHTMLEntities,
      content: content,
      submitted: Date(timeIntervalSince1970: Double(submitted) / 1_000),
      viewCount: hit,
      coverURL: MediaURLResolver.url(
        for: MediaURLResolver.previewImagePath(for: cover),
        apiBaseURL: apiBaseURL
      ),
      commentCount: comment,
      reactions: ReactionState(
        reactions: reactions, myReaction: myReaction, like: like, liked: liked),
      writer: PhotoPostWriter(
        id: writer.uid,
        name: writer.name,
        profileURL: MediaURLResolver.url(for: writer.profile, apiBaseURL: apiBaseURL),
        badgeKeys: writer.badges?.map(\.key) ?? []
      )
    )
  }
}

enum MediaURLResolver {
  static func previewImagePath(for path: String) -> String {
    let pattern = #"(/upload/thumbnails/(?:[^/]+/)*)t([^/?]+)(?=$|[?#])"#
    return path.replacingOccurrences(
      of: pattern,
      with: "$1f$2",
      options: .regularExpression
    )
  }

  static func url(for path: String, apiBaseURL: URL) -> URL? {
    guard !path.isEmpty,
      let url = URL(string: path, relativeTo: apiBaseURL)?.absoluteURL,
      url.scheme == "https"
    else {
      return nil
    }
    return url
  }
}

struct BoardCategoryDTO: Decodable, Sendable {
  let uid: Int
  let name: String
}

struct BoardWriterDTO: Decodable, Sendable {
  let uid: Int
  let name: String
  let profile: String
  let signature: String
  let badges: [BoardBadgeDTO]?
}

struct BoardBadgeDTO: Decodable, Sendable {
  let key: String
  let name: String
  let description: String
  let iconKey: String
  let earnedAt: Int64
}
