import Observation
import SwiftUI

private struct NewsServiceKey: EnvironmentKey {
  static let defaultValue: any PhotoFeedServing = UnavailablePhotoFeedService()
}

extension EnvironmentValues {
  /// 로그인하지 않았을 때 쓰는 소식 목록 서비스.
  var newsService: any PhotoFeedServing {
    get { self[NewsServiceKey.self] }
    set { self[NewsServiceKey.self] = newValue }
  }
}

enum NewsRoute: Hashable, Identifiable {
  case list
  case article(Int)

  var id: Self { self }
}

struct NewsRouteView: View {
  let route: NewsRoute
  let detailService: any PhotoPostDetailServing

  var body: some View {
    switch route {
    case .list: NewsListView(detailService: detailService)
    case .article(let id): NewsArticleView(postID: id, detailService: detailService)
    }
  }
}

enum NewsDate {
  /// 하루가 안 지났으면 경과 시간, 일주일까지는 며칠 전, 그 뒤에는 날짜로 보여 준다.
  static func text(for date: Date, now: Date = .now) -> String {
    let minutes = Int(now.timeIntervalSince(date) / 60)
    switch minutes {
    case ..<1: return "방금 전"
    case ..<60: return "\(minutes)분 전"
    case ..<(24 * 60): return "\(minutes / 60)시간 전"
    case ..<(7 * 24 * 60): return "\(minutes / (24 * 60))일 전"
    default: return day(date)
    }
  }

  static func day(_ date: Date) -> String {
    var style = Date.FormatStyle(date: .long, time: .omitted, locale: Locale(identifier: "ko_KR"))
    style.timeZone = TimeZone(identifier: "Asia/Seoul")!
    return date.formatted(style)
  }
}

struct NewsListView: View {
  var tag: String?
  let detailService: any PhotoPostDetailServing
  @Environment(\.accountSession) private var account
  @Environment(\.newsService) private var newsService

  var body: some View {
    let service: any PhotoFeedServing =
      if let account {
        AccountPhotoFeedService(fallback: newsService, account: account, board: .news)
      } else { newsService }
    NewsList(tag: tag, service: service, detailService: detailService)
  }
}

private struct NewsList: View {
  let tag: String?
  let detailService: any PhotoPostDetailServing
  @State private var model: PhotoFeedViewModel
  @Environment(\.accountSession) private var account

  init(
    tag: String?, service: any PhotoFeedServing, detailService: any PhotoPostDetailServing
  ) {
    self.tag = tag
    self.detailService = detailService
    _model = State(
      initialValue: PhotoFeedViewModel(
        service: PhotoSearchResultsService(source: service, keyword: tag ?? "", option: .hashtag)))
  }

  var body: some View {
    GeometryReader { geometry in
      let width = max(geometry.size.width - 40, 1)
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) {
          VStack(alignment: .leading, spacing: 4) {
            Text(tag.map { "#\($0)" } ?? "소식").font(
              SenstaTheme.display(32, relativeTo: .largeTitle)
            )
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("news-heading")
            Text(tag == nil ? "카메라와 사진, IT 업계의 새로운 소식" : "이 태그가 달린 소식")
              .font(.subheadline).foregroundStyle(SenstaTheme.secondary)
          }
          .padding(.top, 12)
          .padding(.bottom, 16)
          PolicyNoticeCard(account: account).padding(.bottom, 20)
          content(width: width)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 32)
      }
      .refreshable { await model.refresh() }
    }
    .navigationTitle("소식")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.visible, for: .navigationBar)
    .task { await model.loadIfNeeded() }
    .senstaScreenStyle()
  }

  @ViewBuilder
  private func content(width: CGFloat) -> some View {
    switch model.state {
    case .idle, .loading:
      ProgressView("소식을 불러오는 중…").frame(maxWidth: .infinity).padding(40)
    case .empty:
      ContentUnavailableView("아직 소식이 없어요", systemImage: "newspaper")
    case .failed(let message):
      ContentUnavailableView {
        Label("소식을 불러오지 못했어요", systemImage: "wifi.exclamationmark")
      } description: {
        Text(message)
      } actions: {
        Button("다시 시도") { Task { await model.retry() } }.buttonStyle(.senstaProminent)
      }
    case .loaded(let posts):
      let visible = posts.filter {
        account?.userSafety.blockedUserIDs.contains($0.writer.id) != true
      }
      if let message = model.refreshError {
        Text(message).font(.subheadline).foregroundStyle(SenstaTheme.secondary).padding(.bottom, 12)
      }
      ForEach(visible) { post in
        NavigationLink {
          NewsArticleView(postID: post.id, detailService: detailService)
        } label: {
          if post.id == visible.first?.id && tag == nil {
            NewsLead(post: post, width: width)
          } else {
            NewsRow(post: post)
          }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("news-item-\(post.id)")
        .task { await model.loadMoreIfNeeded(currentPostID: post.id) }
      }
      if model.isLoadingMore {
        ProgressView().frame(maxWidth: .infinity).padding(20)
      } else if let message = model.loadMoreError {
        VStack(spacing: 8) {
          Text(message).font(.subheadline).foregroundStyle(SenstaTheme.secondary)
          Button("다음 소식 다시 불러오기") { Task { await model.loadMore() } }
        }
        .frame(maxWidth: .infinity)
        .padding(20)
      }
    }
  }
}

/// 가장 새로운 소식 한 편을 크게 보여 준다.
private struct NewsLead: View {
  let post: PhotoPost
  let width: CGFloat

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if post.coverURL != nil {
        NewsCover(url: post.coverURL, size: CGSize(width: width, height: width / 1.6))
      }
      Text(post.title)
        .font(SenstaTheme.display(24, relativeTo: .title2))
        .multilineTextAlignment(.leading)
      Text(post.content.nuboSingleLineText)
        .font(.subheadline)
        .foregroundStyle(SenstaTheme.secondary)
        .lineLimit(3)
        .multilineTextAlignment(.leading)
      NewsMeta(post: post)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.bottom, 24)
    .contentShape(Rectangle())
  }
}

private struct NewsRow: View {
  let post: PhotoPost
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    VStack(spacing: 0) {
      Divider()
      HStack(alignment: .top, spacing: 16) {
        VStack(alignment: .leading, spacing: 8) {
          Text(post.title)
            .font(SenstaTheme.display(17, relativeTo: .headline))
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 3)
            .multilineTextAlignment(.leading)
          NewsMeta(post: post)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if post.coverURL != nil, !dynamicTypeSize.isAccessibilitySize {
          NewsCover(url: post.coverURL, size: CGSize(width: 108, height: 80))
        }
      }
      .padding(.vertical, 16)
    }
    .contentShape(Rectangle())
  }
}

private struct NewsCover: View {
  let url: URL?
  let size: CGSize

  var body: some View {
    CachedAsyncPhotoImage(url: url, targetSize: size) { phase in
      if case .success(let image) = phase {
        image.resizable().scaledToFill()
      } else {
        Rectangle().fill(SenstaTheme.container)
      }
    }
    .frame(width: size.width, height: size.height)
    .clipShape(RoundedRectangle(cornerRadius: SenstaTheme.cornerRadius))
    .accessibilityHidden(true)
  }
}

private struct NewsMeta: View {
  let post: PhotoPost
  @Environment(\.accountSession) private var account

  var body: some View {
    Text(parts.joined(separator: " · "))
      .font(.caption)
      .foregroundStyle(SenstaTheme.secondary)
      .multilineTextAlignment(.leading)
  }

  private var parts: [String] {
    var parts = [
      NewsDate.text(for: post.submitted),
      "\(ArticleParser.readingMinutes(post.content))분 읽기",
    ]
    let reactions = account?.postReactions.state(for: post) ?? post.reactions
    if reactions.total > 0 {
      let emojis = reactions.present.sorted { reactions.count($0) > reactions.count($1) }
        .prefix(3).map(\.emoji).joined()
      parts.append("\(emojis) \(reactions.total)")
    }
    let comments = account?.commentCounts[post.id] ?? post.commentCount
    if comments > 0 { parts.append("댓글 \(comments)") }
    return parts
  }
}

@MainActor @Observable
final class NewsArticleModel {
  enum State: Equatable {
    case loading
    case loaded(PhotoPostDetail)
    case failed(String)
  }

  let postID: Int
  private let service: any PhotoPostDetailServing
  private var countedView = false
  private var generation = 0
  private(set) var state: State = .loading

  init(postID: Int, service: any PhotoPostDetailServing) {
    self.postID = postID
    self.service = service
  }

  /// 조회수는 기사를 처음 열 때 한 번만 올린다. 이미 읽던 기사는 실패해도 그대로 둔다.
  func load(account: AccountSession?) async {
    generation += 1
    let current = generation
    if case .failed = state { state = .loading }
    do {
      let detail: PhotoPostDetail
      if let account, account.user != nil, let baseURL = account.apiBaseURL {
        let requestRevision = account.postReactions.revision
        let request = try PhotoPostDetailEndpoint.makeRequest(
          apiBaseURL: baseURL, postID: postID, board: .news, countsView: !countedView)
        let data = try await account.sendAuthenticated(request)
        detail = try JSONDecoder().decode(BoardViewResponseDTO.self, from: data)
          .makePhotoPostDetail(apiBaseURL: baseURL)
        account.postReactions.adopt([detail.post], requestedAt: requestRevision)
      } else {
        detail = try await service.fetchNewsArticle(id: postID, countsView: !countedView)
      }
      try Task.checkCancellation()
      guard current == generation else { return }
      guard detail.post.id == postID else { throw NuboAPIError.malformedResponse }
      countedView = true
      state = .loaded(detail)
    } catch is CancellationError {
    } catch {
      guard current == generation else { return }
      if case .loaded = state { return }
      state = .failed(
        (error as? NuboAPIError)?.errorDescription ?? "잠시 뒤 다시 시도해 주세요.")
    }
  }
}

struct NewsArticleView: View {
  let detailService: any PhotoPostDetailServing
  @State private var model: NewsArticleModel
  @State private var showsLogin = false
  @State private var showsReport = false
  @Environment(\.accountSession) private var account
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  init(postID: Int, detailService: any PhotoPostDetailServing) {
    self.detailService = detailService
    _model = State(initialValue: NewsArticleModel(postID: postID, service: detailService))
  }

  var body: some View {
    Group {
      switch model.state {
      case .loading:
        ProgressView("소식을 불러오는 중…").frame(maxWidth: .infinity, maxHeight: .infinity)
      case .failed(let message):
        ContentUnavailableView {
          Label("소식을 불러오지 못했어요", systemImage: "wifi.exclamationmark")
        } description: {
          Text(message)
        } actions: {
          Button("다시 시도") { Task { await model.load(account: account) } }
            .buttonStyle(.senstaProminent)
        }
      case .loaded(let detail):
        if account?.userSafety.states[detail.post.writer.id]?.isBlocked == true {
          ContentUnavailableView("차단한 사용자의 글입니다", systemImage: "newspaper")
        } else {
          GeometryReader { geometry in
            article(detail, width: max(geometry.size.width, 1))
          }
        }
      }
    }
    .navigationTitle("소식")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.visible, for: .navigationBar)
    .toolbar {
      if case .loaded(let detail) = model.state {
        ToolbarItemGroup(placement: .topBarTrailing) {
          if let shareURL = detail.shareURL {
            ShareLink(item: shareURL, subject: Text(detail.post.title)) {
              Image(systemName: "square.and.arrow.up")
            }
            .accessibilityLabel("소식 공유")
            .accessibilityIdentifier("news-share")
          }
          if canReport(detail.post) {
            Button("소식 신고", systemImage: "exclamationmark.bubble") { showsReport = true }
              .accessibilityIdentifier("news-report")
          }
        }
      }
    }
    .sheet(isPresented: $showsLogin) {
      if let account {
        AccountView(session: account, detailService: detailService)
          .environment(\.dynamicTypeSize, dynamicTypeSize).presentationDragIndicator(.visible)
      }
    }
    .sheet(isPresented: $showsReport) {
      if let account, case .loaded(let detail) = model.state {
        UserReportSheet(
          targetUserID: detail.post.writer.id, targetName: detail.post.writer.name,
          context: .news(postID: detail.post.id), account: account)
      }
    }
    .task(id: account?.sessionIdentity) { await model.load(account: account) }
    .senstaScreenStyle()
  }

  private func canReport(_ post: PhotoPost) -> Bool {
    guard let account, let user = account.user else { return false }
    return post.writer.id > 0 && post.writer.id != user.uid
      && account.userSafety.states[post.writer.id]?.isReported != true
  }

  private func article(_ detail: PhotoPostDetail, width: CGFloat) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        VStack(alignment: .leading, spacing: 10) {
          Text(detail.post.title)
            .font(SenstaTheme.display(27, relativeTo: .title))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("news-article-title")
          Text(
            "\(NewsDate.day(detail.post.submitted)) · "
              + "\(ArticleParser.readingMinutes(detail.post.content))분 읽기 · "
              + "조회 \(detail.post.viewCount.formatted())"
          )
          .font(.footnote)
          .foregroundStyle(SenstaTheme.secondary)
        }
        .padding(.horizontal, 20)

        ForEach(detail.images) { image in
          ArticleImage(
            url: image.largeURL ?? image.smallURL, description: image.description, width: width)
        }

        ArticleBody(
          html: detail.post.content, apiBaseURL: account?.apiBaseURL ?? detail.shareURL,
          width: width - 40
        )
        .padding(.horizontal, 20)

        if !detail.tags.isEmpty {
          FlowLayout(spacing: 8) {
            ForEach(detail.tags) { tag in
              NavigationLink {
                NewsListView(tag: tag.name, detailService: detailService)
              } label: {
                TagLabel(name: tag.name)
              }
              .buttonStyle(.plain)
              .accessibilityIdentifier("news-tag-\(tag.id)")
            }
          }
          .padding(.horizontal, 20)
        }

        PostReactionBar(
          post: detail.post, boardID: detail.boardID, account: account,
          identifier: { "news-\($0)" }
        ) { showsLogin = true }
        .padding(.horizontal, 20)

        if let boardID = detail.boardID {
          Divider()
          PhotoCommentsSection(
            boardID: boardID, postID: detail.post.id, service: detailService,
            initialCount: detail.post.commentCount
          )
          .padding(.horizontal, 20)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.vertical, 16)
    }
  }
}

struct TagLabel: View {
  let name: String

  var body: some View {
    Text("#\(name)")
      .font(.subheadline.weight(.medium))
      .foregroundStyle(SenstaTheme.onPrimaryContainer)
      .padding(.horizontal, 10)
      .padding(.vertical, 7)
      .background(
        SenstaTheme.primaryContainer, in: RoundedRectangle(cornerRadius: SenstaTheme.cornerRadius)
      )
      .padding(.vertical, 5)
      .contentShape(Rectangle())
  }
}

/// 홈 사진 위에서 최신 소식 제목을 차례로 보여 준다. 제목은 기사로, 머리말은 목록으로 이동한다.
struct HomeNewsTicker: View {
  let headlines: [PhotoPost]
  let onOpen: (NewsRoute) -> Void
  @State private var index = 0
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    if !headlines.isEmpty {
      let post = headlines[index % headlines.count]
      HStack(spacing: 0) {
        Button {
          onOpen(.list)
        } label: {
          Text("소식").font(.subheadline.weight(.bold))
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("소식 목록 보기")
        .accessibilityIdentifier("home-news-list")
        Button {
          onOpen(.article(post.id))
        } label: {
          Text(post.title)
            .font(.subheadline)
            .lineLimit(1)
            .id(post.id)
            .transition(
              reduceMotion
                ? .opacity
                : .asymmetric(
                  insertion: .move(edge: .bottom).combined(with: .opacity),
                  removal: .move(edge: .top).combined(with: .opacity))
            )
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.trailing, 12)
            .contentShape(Rectangle())
        }
        .accessibilityHint("소식을 읽습니다.")
        .accessibilityIdentifier("home-news-headline")
      }
      .buttonStyle(.plain)
      .foregroundStyle(.white)
      .background(.black.opacity(0.42))
      .clipShape(RoundedRectangle(cornerRadius: SenstaTheme.cornerRadius))
      // 화면이 보이지 않거나 VoiceOver로 읽는 동안에는 제목을 넘기지 않는다.
      .task(id: "\(headlines.count)-\(scenePhase == .active)-\(voiceOverEnabled)") {
        guard headlines.count > 1, scenePhase == .active, !voiceOverEnabled else { return }
        while (try? await Task.sleep(for: .seconds(5))) != nil {
          withAnimation(.easeInOut(duration: 0.35)) { index = (index + 1) % headlines.count }
        }
      }
    }
  }
}
