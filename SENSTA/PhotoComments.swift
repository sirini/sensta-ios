import Foundation
import Observation
import SwiftUI

struct PhotoComment: Identifiable, Equatable, Sendable {
  let id: Int
  let replyID: Int
  let writer: String
  var content: String
  let submitted: Date
  var reactions = ReactionState()
  var writerID = 0
  var canReply = true
  var stickers: [CommentSticker] = []

  var isReply: Bool { replyID > 0 && replyID != id }

  /// 그림을 그리지 않는 곳에 쓰는 내용.
  var preview: String { content.isEmpty ? stickers.first?.description ?? "" : content }
}

struct PhotoCommentsPage: Equatable, Sendable {
  let comments: [PhotoComment]
  let hasMore: Bool
  var totalCount: Int? = nil
}

protocol PhotoCommentsServing: Sendable {
  func fetchComments(boardID: Int, postID: Int, page: Int) async throws -> PhotoCommentsPage
}

enum PhotoCommentsEndpoint {
  static let pageSize = 30

  static func makeRequest(apiBaseURL: URL, boardID: Int, postID: Int, page: Int) throws
    -> URLRequest
  {
    guard boardID > 0, postID > 0, page > 0 else { throw NuboAPIError.invalidRequest }
    guard
      var components = URLComponents(
        url: apiBaseURL.appending(path: "comment/list"),
        resolvingAgainstBaseURL: false)
    else { throw NuboAPIError.invalidRequest }
    components.queryItems = [
      URLQueryItem(name: "boardUid", value: String(boardID)),
      URLQueryItem(name: "postUid", value: String(postID)),
      URLQueryItem(name: "page", value: String(page)),
      URLQueryItem(name: "limit", value: String(pageSize)),
    ]
    guard let url = components.url else { throw NuboAPIError.invalidRequest }
    var request = URLRequest(url: url)
    request.timeoutInterval = 20
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    return request
  }
}

struct PhotoCommentsResponseDTO: Decodable {
  let success: Bool
  let error: String
  let code: Int
  let result: ResultDTO?

  struct ResultDTO: Decodable {
    let boardUid: Int
    let totalCommentCount: Int
    let comments: [CommentDTO]
  }

  struct CommentDTO: Decodable {
    let uid: Int
    let replyUid: Int
    let postUid: Int
    let writer: BoardWriterDTO
    let like: Int
    let liked: Bool
    let reactions: [String: Int]?
    let myReaction: String?
    let submitted: Int64
    let status: Int
    let content: String
  }

  func makePage(boardID: Int, postID: Int, page: Int) throws -> PhotoCommentsPage {
    guard success, code == 0 else { throw NuboAPIError.server(code: code, message: error) }
    guard let result, result.boardUid == boardID,
      result.comments.allSatisfy({ $0.postUid == postID })
    else { throw NuboAPIError.malformedResponse }
    // 익명 화면은 공개 댓글만 표시하며, 필터링 전 개수로 페이지 종료를 판단한다.
    let comments = result.comments.filter { $0.status == 0 }.map {
      let (body, stickers) = CommentSticker.split($0.content)
      return PhotoComment(
        id: $0.uid, replyID: $0.replyUid, writer: $0.writer.name,
        content: $0.content == "(deleted)" ? "삭제된 댓글입니다." : body.nuboPlainText,
        submitted: Date(timeIntervalSince1970: Double($0.submitted) / 1_000),
        reactions: ReactionState(
          reactions: $0.reactions, myReaction: $0.myReaction, like: $0.like, liked: $0.liked),
        writerID: $0.writer.uid,
        canReply: $0.uid > 0 && $0.content != "(deleted)", stickers: stickers)
    }
    let limit = PhotoCommentsEndpoint.pageSize
    let lastPage =
      result.totalCommentCount / limit + (result.totalCommentCount % limit == 0 ? 0 : 1)
    return PhotoCommentsPage(
      comments: comments,
      hasMore: result.comments.count >= limit && page < lastPage,
      totalCount: result.totalCommentCount)
  }
}

@MainActor
@Observable
final class PhotoCommentsViewModel {
  private let service: any PhotoCommentsServing
  private let boardID: Int
  private let postID: Int
  private var nextPage = 1
  private var serverComments: [PhotoComment] = []
  private var localComments: [Int: PhotoComment] = [:]
  private var refreshRequested = false
  private var personalizedIdentity: UUID?
  private(set) var pendingReactionIDs: Set<Int> = []
  private(set) var reactionErrors: [Int: String] = [:]
  /// 목록을 다시 읽는 동안 바뀐 리액션을 오래된 응답이 덮지 않도록 순서를 함께 기억한다.
  private var localReactions: [Int: (state: ReactionState, revision: Int)] = [:]
  private var reactionRevision = 0
  /// 전송 중에 계정이 바뀌면 미리 보여 준 개수를 되돌리기 위한 직전 상태.
  private var reactionsBeforePending: [Int: ReactionState] = [:]
  private(set) var pendingManagementIDs: Set<Int> = []
  private(set) var managementErrors: [Int: String] = [:]
  private var uncertainRemovalIDs: Set<Int> = []
  private(set) var totalCount: Int?

  func accountChanged() {
    personalizedIdentity = nil
    for (id, state) in reactionsBeforePending { updateComment(id: id) { $0.reactions = state } }
    reactionsBeforePending = [:]
    pendingReactionIDs = []
    reactionErrors = [:]
    localReactions = [:]
    pendingManagementIDs = []
    managementErrors = [:]
    uncertainRemovalIDs = []
    for index in serverComments.indices { serverComments[index].reactions.mine = nil }
    for (id, var comment) in localComments {
      comment.reactions.mine = nil
      localComments[id] = comment
    }
    comments = merged(serverComments)
  }

  func hasPersonalizedState(for account: AccountSession) -> Bool {
    account.user != nil && personalizedIdentity == account.sessionIdentity
  }

  func canManage(_ comment: PhotoComment, account: AccountSession) -> Bool {
    comment.canReply && comment.writerID > 0 && comment.writerID == account.user?.uid
  }

  func appendConfirmed(_ comment: PhotoComment) {
    localComments[comment.id] = comment
    comments = merged(serverComments)
  }

  private func merged(_ serverComments: [PhotoComment]) -> [PhotoComment] {
    var result = Dictionary(
      serverComments.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
    for (id, comment) in localComments where result[id] == nil { result[id] = comment }
    return result.values.sorted { ($0.replyID, $0.id) < ($1.replyID, $1.id) }
  }
  private var retryResetsPage = true
  private(set) var comments: [PhotoComment] = []
  private(set) var isLoading = false
  private(set) var hasLoaded = false
  private(set) var hasMore = false
  private(set) var error: String?

  init(boardID: Int, postID: Int, service: any PhotoCommentsServing) {
    self.boardID = boardID
    self.postID = postID
    self.service = service
  }

  func loadIfNeeded(account: AccountSession? = nil) async {
    guard !hasLoaded else { return }
    await load(reset: true, account: account)
  }

  func refresh(account: AccountSession? = nil) async {
    if isLoading {
      refreshRequested = true
      return
    }
    await load(reset: true, account: account)
  }
  func retry(account: AccountSession? = nil) async {
    await load(reset: retryResetsPage, account: account)
  }
  func loadMore(account: AccountSession? = nil) async {
    guard hasMore else { return }
    await load(reset: false, account: account)
  }

  /// 화면을 먼저 바꾸고 서버 응답으로 확정한다. 실패하면 되돌리며 그대로 다시 시도할 수 있다.
  func setReaction(_ reaction: PhotoReaction?, commentID: Int, account: AccountSession) async {
    guard account.user != nil, let baseURL = account.apiBaseURL,
      !pendingReactionIDs.contains(commentID),
      let previous = comments.first(where: { $0.id == commentID })?.reactions
    else { return }
    let identity = account.sessionIdentity
    pendingReactionIDs.insert(commentID)
    reactionsBeforePending[commentID] = previous
    reactionErrors[commentID] = nil
    applyReactions(previous.changed(to: reaction), commentID: commentID)
    defer {
      if identity == account.sessionIdentity {
        pendingReactionIDs.remove(commentID)
        reactionsBeforePending[commentID] = nil
      }
    }
    do {
      let request = try ReactionEndpoint.request(
        baseURL: baseURL, boardID: boardID, target: .comment(commentID), reaction: reaction)
      let data = try await account.sendAuthenticated(request)
      let state = try JSONDecoder().decode(ReactionEndpoint.Response.self, from: data).state()
      guard identity == account.sessionIdentity else { return }
      applyReactions(state, commentID: commentID)
    } catch {
      guard identity == account.sessionIdentity else { return }
      applyReactions(previous, commentID: commentID)
      reactionErrors[commentID] = "리액션을 남기지 못했어요. 다시 시도해 주세요."
    }
  }

  private func applyReactions(_ state: ReactionState, commentID: Int) {
    reactionRevision += 1
    localReactions[commentID] = (state, reactionRevision)
    updateComment(id: commentID) { $0.reactions = state }
  }

  func modify(commentID: Int, content: String, account: AccountSession) async -> Bool {
    let content = content.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let baseURL = account.apiBaseURL,
      let comment = comments.first(where: { $0.id == commentID }),
      canManage(comment, account: account), content.utf16.count >= 2,
      !pendingManagementIDs.contains(commentID)
    else { return false }
    let identity = account.sessionIdentity
    pendingManagementIDs.insert(commentID)
    managementErrors[commentID] = nil
    defer { if identity == account.sessionIdentity { pendingManagementIDs.remove(commentID) } }
    do {
      let request = try PhotoCommentManagementEndpoint.modifyRequest(
        baseURL: baseURL, boardID: boardID, postID: postID, commentID: commentID,
        content: content, stickers: comment.stickers)
      let data = try await account.sendAuthenticated(request)
      try JSONDecoder().decode(PhotoCommentManagementEndpoint.Response.self, from: data).check()
      guard identity == account.sessionIdentity else { return false }
      updateComment(id: commentID) { $0.content = content }
      return true
    } catch {
      guard identity == account.sessionIdentity else { return false }
      managementErrors[commentID] = "댓글을 수정하지 못했어요. 초안은 보관하고 있어요."
      return false
    }
  }

  func remove(commentID: Int, account: AccountSession) async -> Bool {
    guard let baseURL = account.apiBaseURL,
      let comment = comments.first(where: { $0.id == commentID }),
      canManage(comment, account: account), !pendingManagementIDs.contains(commentID),
      !uncertainRemovalIDs.contains(commentID)
    else { return false }
    let identity = account.sessionIdentity
    let keepsPlaceholder = comments.contains { $0.id != commentID && $0.replyID == commentID }
    let baselineCount = totalCount ?? comments.filter(\.canReply).count
    pendingManagementIDs.insert(commentID)
    managementErrors[commentID] = nil
    defer { if identity == account.sessionIdentity { pendingManagementIDs.remove(commentID) } }
    do {
      let request = try PhotoCommentManagementEndpoint.removeRequest(
        baseURL: baseURL, boardID: boardID, commentID: commentID)
      let data = try await account.sendAuthenticated(request)
      try JSONDecoder().decode(PhotoCommentManagementEndpoint.Response.self, from: data).check()
      guard identity == account.sessionIdentity else { return false }
      if keepsPlaceholder {
        updateComment(id: commentID) {
          $0.content = "삭제된 댓글입니다."
          $0.stickers = []
          $0.canReply = false
        }
      } else {
        serverComments.removeAll { $0.id == commentID }
        localComments.removeValue(forKey: commentID)
        pendingReactionIDs.remove(commentID)
        reactionErrors[commentID] = nil
        comments = merged(serverComments)
        totalCount = max(0, baselineCount - 1)
      }
      account.recordCommentRemoval(
        id: commentID, postID: postID, baseline: baselineCount,
        keepsPlaceholder: keepsPlaceholder)
      return true
    } catch {
      guard identity == account.sessionIdentity else { return false }
      if case NuboAPIError.server = error {
        managementErrors[commentID] = "댓글을 삭제하지 못했어요. 작성 권한을 확인해 주세요."
      } else {
        uncertainRemovalIDs.insert(commentID)
        managementErrors[commentID] = "삭제 결과를 확인하지 못했어요. 댓글 목록을 새로고침해 주세요."
      }
      return false
    }
  }

  private func updateComment(id: Int, mutate: (inout PhotoComment) -> Void) {
    if let index = serverComments.firstIndex(where: { $0.id == id }) {
      mutate(&serverComments[index])
    }
    if var comment = localComments[id] {
      mutate(&comment)
      localComments[id] = comment
    }
    comments = merged(serverComments)
  }

  private func fetchPage(page: Int, account: AccountSession?) async throws -> PhotoCommentsPage {
    guard let account, account.user != nil, let baseURL = account.apiBaseURL else {
      return try await service.fetchComments(boardID: boardID, postID: postID, page: page)
    }
    let request = try PhotoCommentsEndpoint.makeRequest(
      apiBaseURL: baseURL, boardID: boardID, postID: postID, page: page)
    let data = try await account.sendAuthenticated(request)
    return try JSONDecoder().decode(PhotoCommentsResponseDTO.self, from: data)
      .makePage(boardID: boardID, postID: postID, page: page)
  }

  private func load(reset: Bool, account: AccountSession?) async {
    guard !isLoading else { return }
    isLoading = true
    retryResetsPage = reset
    error = nil
    defer {
      isLoading = false
      if refreshRequested {
        refreshRequested = false
        Task { await self.refresh(account: account) }
      }
    }
    do {
      var pageNumber = reset ? 1 : nextPage
      var updated = reset ? [] : serverComments
      var seen = Set(updated.map(\.id))
      let initialCount = updated.count
      let requestRevision = reactionRevision
      while true {
        let page = try await fetchPage(page: pageNumber, account: account)
        try Task.checkCancellation()
        updated += page.comments.filter { seen.insert($0.id).inserted }
        pageNumber += 1
        if updated.count > initialCount || !page.hasMore {
          for index in updated.indices {
            let id = updated[index].id
            localComments.removeValue(forKey: id)
            guard let local = localReactions[id] else { continue }
            if pendingReactionIDs.contains(id) || local.revision > requestRevision {
              updated[index].reactions = local.state
            }
          }
          serverComments = updated
          comments = merged(updated)
          totalCount = page.totalCount
          personalizedIdentity = account?.user == nil ? nil : account?.sessionIdentity
          reactionErrors = [:]
          uncertainRemovalIDs = []
          managementErrors = [:]
          hasLoaded = true
          hasMore = page.hasMore
          nextPage = pageNumber
          return
        }
      }
    } catch is CancellationError {
      return
    } catch {
      self.error = "댓글을 불러오지 못했어요. 잠시 뒤 다시 시도해 주세요."
    }
  }
}

struct PhotoCommentsSection: View {
  @State private var model: PhotoCommentsViewModel
  @State private var composer = PhotoCommentComposerModel()
  @State private var showsLogin = false
  @State private var editingComment: PhotoComment?
  @State private var deletingComment: PhotoComment?
  @State private var showsDeleteConfirmation = false
  @Environment(\.accountSession) private var account
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let boardID: Int
  let postID: Int
  let initialCount: Int
  let detailService: (any PhotoPostDetailServing)?

  init(boardID: Int, postID: Int, service: any PhotoCommentsServing, initialCount: Int = 0) {
    self.boardID = boardID
    self.postID = postID
    self.initialCount = initialCount
    self.detailService = service as? any PhotoPostDetailServing
    _model = State(
      initialValue: PhotoCommentsViewModel(boardID: boardID, postID: postID, service: service))
  }

  var body: some View {
    ScrollViewReader { proxy in
      LazyVStack(alignment: .leading, spacing: 24) {
        HStack {
          Text("댓글").font(.headline)
            .accessibilityAddTraits(.isHeader)
          Spacer()
          Button("댓글 새로고침", systemImage: "arrow.clockwise") {
            Task { await model.refresh(account: account) }
          }
          .labelStyle(.iconOnly)
          .foregroundStyle(SenstaTheme.secondary)
          .disabled(model.isLoading)
        }
        if let account {
          if account.user != nil {
            PhotoCommentComposer(model: composer) { retry in
              Task {
                if let comment = await composer.send(
                  account: account, boardID: boardID, postID: postID, allowRetry: retry)
                {
                  account.recordComment(
                    id: comment.id, postID: postID, baseline: model.totalCount ?? initialCount)
                  model.appendConfirmed(comment)
                  await model.refresh(account: account)
                  await account.achievements.check(using: account)
                }
              }
            }.id("comment-composer")
          } else {
            Button("로그인하고 댓글 남기기", systemImage: "square.and.pencil") { showsLogin = true }
              .accessibilityIdentifier("comment-login")
          }
        }
        if model.hasLoaded && model.comments.isEmpty {
          ContentUnavailableView("아직 공개 댓글이 없어요", systemImage: "bubble.left.and.bubble.right")
        }
        ForEach(model.comments) { comment in
          VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
              if comment.isReply {
                Image(systemName: "arrow.turn.down.right")
                  .foregroundStyle(SenstaTheme.secondary)
                  .accessibilityLabel("답글")
              }
              Text(comment.writer).font(.subheadline.weight(.semibold))
              Spacer(minLength: 8)
              Text(comment.submitted, format: .dateTime.month().day())
                .font(.caption).foregroundStyle(SenstaTheme.secondary)
            }
            if !comment.content.isEmpty {
              Text(comment.content)
                .font(.body)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(comment.stickers.enumerated()), id: \.offset) { _, sticker in
              CommentStickerImage(sticker: sticker)
                .accessibilityIdentifier("comment-sticker-\(comment.id)")
            }
            if comment.canReply {
              ReactionBar(
                state: comment.reactions, identifier: { "comment-\($0)-\(comment.id)" }
              ) { reaction in
                guard let account, account.user != nil else {
                  showsLogin = true
                  return
                }
                let next = comment.reactions.mine == reaction ? nil : reaction
                Task {
                  await model.setReaction(next, commentID: comment.id, account: account)
                }
              }
            }
            HStack(spacing: 18) {
              if comment.canReply && account != nil {
                Button("답글", systemImage: "arrowshape.turn.up.left") {
                  guard account?.user != nil else {
                    showsLogin = true
                    return
                  }
                  composer.reply = comment
                  if reduceMotion {
                    proxy.scrollTo("comment-composer", anchor: .center)
                  } else {
                    withAnimation { proxy.scrollTo("comment-composer", anchor: .center) }
                  }
                }
                .font(.caption)
                .disabled(composer.isSending)
                .accessibilityIdentifier("comment-reply-\(comment.id)")
              }
              if let account, model.canManage(comment, account: account) {
                Button {
                  editingComment = comment
                } label: {
                  Label("수정", systemImage: "pencil")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .font(.caption)
                .foregroundStyle(SenstaTheme.secondary)
                .disabled(model.pendingManagementIDs.contains(comment.id))
                .accessibilityIdentifier("comment-edit-\(comment.id)")
                Button(role: .destructive) {
                  deletingComment = comment
                  showsDeleteConfirmation = true
                } label: {
                  Label("삭제", systemImage: "trash")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .font(.caption)
                .disabled(model.pendingManagementIDs.contains(comment.id))
                .accessibilityIdentifier("comment-delete-\(comment.id)")
              }
            }
            if let error = model.reactionErrors[comment.id] {
              Text(error).font(.caption).foregroundStyle(SenstaTheme.secondary)
                .accessibilityIdentifier("comment-reaction-error-\(comment.id)")
            }
            if let error = model.managementErrors[comment.id] {
              HStack {
                Text(error).font(.caption).foregroundStyle(SenstaTheme.secondary)
                  .accessibilityIdentifier("comment-management-error-\(comment.id)")
                Button("목록 새로고침") { Task { await model.refresh(account: account) } }
                  .font(.caption)
              }
            }
          }
          .padding(.leading, comment.isReply ? 20 : 0)
          Divider()
        }
        if model.isLoading {
          ProgressView().frame(maxWidth: .infinity)
        } else if let error = model.error {
          VStack(spacing: 12) {
            Text(error).foregroundStyle(SenstaTheme.secondary)
            Button("다시 시도") {
              Task { await model.retry(account: account) }
            }
            .accessibilityIdentifier("photo-comments-retry")
          }
          .frame(maxWidth: .infinity)
        } else if model.hasMore {
          Button("댓글 더 보기") { Task { await model.loadMore(account: account) } }
            .frame(maxWidth: .infinity)
        }
      }
      .task(id: account?.sessionIdentity) {
        composer.reset()
        editingComment = nil
        deletingComment = nil
        showsDeleteConfirmation = false
        model.accountChanged()
        await model.refresh(account: account)
      }
      .accessibilityIdentifier("photo-comments-section")
      .sheet(isPresented: $showsLogin) {
        if let account, let detailService {
          AccountView(session: account, detailService: detailService)
            .environment(\.dynamicTypeSize, dynamicTypeSize).presentationDragIndicator(.visible)
        }
      }
      .sheet(item: $editingComment) { comment in
        PhotoCommentEditorSheet(
          comment: comment, isSaving: model.pendingManagementIDs.contains(comment.id),
          error: model.managementErrors[comment.id]
        ) { content in
          guard let account else { return }
          Task {
            if await model.modify(commentID: comment.id, content: content, account: account) {
              editingComment = nil
            }
          }
        }
        .environment(\.dynamicTypeSize, dynamicTypeSize)
      }
      .confirmationDialog(
        "댓글 삭제", isPresented: $showsDeleteConfirmation, titleVisibility: .visible,
        presenting: deletingComment
      ) { comment in
        Button("삭제하기", role: .destructive) {
          guard let account else { return }
          Task {
            if await model.remove(commentID: comment.id, account: account) {
              deletingComment = nil
              await model.refresh(account: account)
            }
          }
        }
        Button("취소", role: .cancel) { deletingComment = nil }
      } message: { _ in
        Text("답글이 있는 댓글은 내용을 지우고 자리를 남겨 대화 흐름을 보존합니다.")
      }
    }
  }
}
