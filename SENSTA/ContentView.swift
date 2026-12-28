import SwiftUI

struct ContentView: View {
  @State private var model: PhotoFeedViewModel
  @State private var notificationCenter = PhotoNotificationCenter()
  @State private var showAccount = false
  @State private var showSearch = false
  @State private var showUpload = false
  @State private var showAchievementProfile = false
  @State private var selectedPostID: Int?
  @State private var newsRoute: NewsRoute?
  @State private var headlines: [PhotoPost] = []
  @State private var selectedMessageUserID: Int?
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.newsService) private var newsService
  var account: AccountSession? = nil
  private let detailService: any PhotoPostDetailServing
  private let feedService: any PhotoFeedServing
  private let pushNotifications: PushNotificationManager

  init(
    service: any PhotoFeedServing, detailService: any PhotoPostDetailServing,
    pushNotifications: PushNotificationManager = .shared
  ) {
    _model = State(initialValue: PhotoFeedViewModel(service: service))
    self.detailService = detailService
    self.feedService = service
    self.pushNotifications = pushNotifications
  }

  var body: some View {
    NavigationStack {
      Group {
        switch model.state {
        case .idle, .loading:
          ProgressView("사진을 불러오는 중…")
        case .empty:
          ContentUnavailableView(
            "아직 사진이 없어요",
            systemImage: "photo.on.rectangle.angled",
            description: Text("첫 번째 사진을 기다리고 있어요.")
          )
        case .failed(let message):
          ContentUnavailableView {
            Label("사진을 불러오지 못했어요", systemImage: "wifi.exclamationmark")
          } description: {
            Text(message)
          } actions: {
            Button("다시 시도") {
              Task { await model.retry() }
            }
            .buttonStyle(.senstaProminent)
          }
        case .loaded(let posts):
          let visiblePosts = posts.filter {
            account?.userSafety.blockedUserIDs.contains($0.writer.id) != true
          }
          Group {
            if visiblePosts.isEmpty {
              ContentUnavailableView {
                Label("표시할 사진이 없어요", systemImage: "photo.on.rectangle.angled")
              } description: {
                Text("새로운 사진을 기다리거나 다시 확인해 주세요.")
              } actions: {
                Button("새로고침") { Task { await model.refresh() } }
                  .buttonStyle(.senstaProminent)
              }
            } else {
              PhotoFeedList(
                posts: visiblePosts,
                boardID: model.boardID,
                topInset: headlines.isEmpty ? 52 : 106,
                isLoadingMore: model.isLoadingMore,
                loadMoreError: model.loadMoreError,
                onOpenPost: { selectedPostID = $0 },
                onOpenSearch: { showSearch = true },
                onLogin: { showAccount = true },
                onRefresh: {
                  await model.refresh()
                  await loadHeadlines()
                  if let account, account.user != nil {
                    await notificationCenter.load(using: account, force: true)
                    await account.achievements.check(using: account)
                  }
                },
                onLoadMore: { await model.loadMoreIfNeeded(currentPostID: $0) },
                onRetryLoadMore: { await model.loadMore() }
              )
            }
          }
          .overlay(alignment: .top) {
            if let message = model.refreshError {
              VStack(spacing: 8) {
                Text(message)
                Button("새로고침 재시도") { Task { await model.refresh() } }
              }
              .font(.subheadline)
              .padding()
              .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
              .padding()
              .padding(.top, headlines.isEmpty ? 44 : 98)
              .accessibilityIdentifier("photo-feed-refresh-error")
            }
          }
          .overlay(alignment: .top) {
            VStack(alignment: .trailing, spacing: 10) {
              HStack(spacing: 10) {
                if let account {
                  Button {
                    showAccount = true
                  } label: {
                    if account.user != nil {
                      if account.profileURL != nil {
                        AccountAvatar(url: account.profileURL, size: 36)
                          .frame(width: 44, height: 44)
                          .background(.black.opacity(0.25), in: Circle())
                      } else {
                        Image(systemName: "person.crop.circle")
                          .font(.title2.weight(.regular))
                          .foregroundStyle(.white)
                          .frame(width: 44, height: 44)
                          .background(.black.opacity(0.25), in: Circle())
                          .accessibilityIdentifier("photo-feed-account-without-profile")
                      }
                    } else {
                      Image(systemName: "ipad.and.arrow.forward")
                        .environment(\.layoutDirection, .leftToRight)
                        .font(.body.weight(.medium)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).background(.black.opacity(0.25), in: Circle())
                    }
                  }.accessibilityLabel(account.user == nil ? "로그인" : "내 계정")
                    .accessibilityValue(account.user == nil ? "로그아웃 상태" : "로그인 상태")
                    .accessibilityIdentifier("photo-feed-account")
                }
                if let account, account.user != nil {
                  NavigationLink {
                    PhotoNotificationsView(
                      center: notificationCenter, account: account, detailService: detailService,
                      feedService: feedService, pushNotifications: pushNotifications)
                  } label: {
                    PhotoNotificationBell(hasUnread: notificationCenter.hasUnread)
                  }
                  .accessibilityLabel(notificationCenter.hasUnread ? "읽지 않은 알림" : "알림")
                  .accessibilityValue(notificationCenter.hasUnread ? "새 알림 있음" : "새 알림 없음")
                  .accessibilityIdentifier("photo-feed-notifications")
                }
              }
              HomeNewsTicker(headlines: headlines) { newsRoute = $0 }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.horizontal, 16)
            .padding(.top, 8)
          }
          .overlay(alignment: .bottom) {
            Button {
              if account?.user == nil {
                showAccount = true
              } else {
                showUpload = true
              }
            } label: {
              Image(systemName: "plus")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 58, height: 58)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.45), lineWidth: 1))
                .shadow(color: .black.opacity(0.28), radius: 12, y: 5)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(account?.user == nil ? "로그인하고 사진 올리기" : "사진 올리기")
            .accessibilityIdentifier("photo-feed-upload")
            .padding(.bottom, 12)
          }
          .toolbar(.hidden, for: .navigationBar)
        }
      }
      .navigationTitle("SENSTA")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          if account != nil {
            Button("내 계정", systemImage: "person.crop.circle") { showAccount = true }
          }
        }
        ToolbarItem(placement: .topBarLeading) {
          Image(systemName: "camera.aperture")
            .accessibilityHidden(true)
        }
      }
      .navigationDestination(item: $selectedPostID) { postID in
        PhotoPostDetailView(postID: postID, service: detailService) { change in
          model.apply(change)
          Task { await model.refresh() }
        }
        // 상세가 열린 채 다른 알림을 누르면 이전 글이 남지 않도록 글마다 화면을 새로 만든다.
        .id(postID)
      }
      .navigationDestination(item: $newsRoute) { route in
        NewsRouteView(route: route, detailService: detailService).id(route)
      }
      .navigationDestination(isPresented: $showSearch) {
        PhotoSearchView(service: activeFeedService, detailService: detailService)
      }
      .navigationDestination(isPresented: $showAchievementProfile) {
        if let account, let user = account.user {
          PhotographerView(
            writer: PhotoPostWriter(
              id: user.uid, name: user.name, profileURL: account.profileURL, badgeKeys: []),
            service: detailService
          )
        }
      }
      .navigationDestination(item: $selectedMessageUserID) { userID in
        if let account {
          RemoteDirectMessageDestinationView(
            userID: userID, account: account, feedService: activeFeedService,
            detailService: detailService)
        }
      }
    }
    .sheet(isPresented: $showAccount) {
      if let account {
        AccountView(session: account, detailService: detailService, feedService: feedService)
          .environment(\.dynamicTypeSize, dynamicTypeSize)
          .presentationDragIndicator(.visible)
      }
    }
    .fullScreenCover(isPresented: $showUpload) {
      if let account, account.user != nil {
        PhotoUploadView(account: account) {
          showUpload = false
          Task {
            await model.refresh()
            await account.achievements.check(using: account)
          }
        }
      }
    }
    .achievementCelebration(account: showAccount || showUpload ? nil : account) {
      showAchievementProfile = true
    }
    .consentPrompts(account: showAccount || showUpload ? nil : account)
    .task {
      await model.loadIfNeeded()
    }
    .task(id: account?.sessionIdentity) { await loadHeadlines() }
    .task(id: account?.sessionIdentity) {
      guard let account, account.user != nil else {
        notificationCenter.reset()
        account?.achievements.reset()
        if let account {
          await model.replaceService(
            AccountPhotoFeedService(fallback: feedService, account: account))
          await account.consent.loadLegal(using: account)
        }
        return
      }
      await model.replaceService(AccountPhotoFeedService(fallback: feedService, account: account))
      await notificationCenter.load(using: account)
      // 환영 창이 업적 축하창보다 먼저 뜨도록 동의 상태를 먼저 읽는다.
      await account.consent.load(using: account)
      await account.achievements.check(using: account)
      openRemoteNotificationIfPossible()
    }
    .onChange(of: pushNotifications.destination, initial: true) { _, _ in
      openRemoteNotificationIfPossible()
    }
    .onChange(of: account?.userSafety.blockedUserIDs ?? []) { _, _ in
      Task { await model.refresh() }
    }
    .onChange(of: scenePhase) { _, phase in
      guard phase == .active, let account else { return }
      Task {
        await account.consent.load(using: account)
        guard account.user != nil else { return }
        await pushNotifications.synchronize(with: account)
        await notificationCenter.load(using: account, force: true)
        await account.achievements.check(using: account)
      }
    }
  }

  private func openRemoteNotificationIfPossible() {
    guard account?.user != nil, let destination = pushNotifications.destination else { return }
    showAccount = false
    showUpload = false
    switch destination {
    case .post(let postID):
      selectedPostID = postID
    case .news(let postID):
      newsRoute = .article(postID)
    case .directMessage(let userID):
      selectedMessageUserID = userID
    }
    pushNotifications.clearDestination()
  }

  /// 홈에 흘려 보낼 최신 소식. 실패해도 사진 감상을 방해하지 않고 이전 제목을 유지한다.
  private func loadHeadlines() async {
    let service: any PhotoFeedServing =
      if let account {
        AccountPhotoFeedService(fallback: newsService, account: account, board: .news)
      } else { newsService }
    guard let page = try? await service.fetchPage(1) else { return }
    headlines = Array(page.posts.prefix(5))
  }

  private var activeFeedService: any PhotoFeedServing {
    guard let account else { return feedService }
    return AccountPhotoFeedService(fallback: feedService, account: account)
  }
}

private struct PhotoFeedList: View {
  let posts: [PhotoPost]
  let boardID: Int?
  let topInset: CGFloat
  let isLoadingMore: Bool
  let loadMoreError: String?
  let onOpenPost: @MainActor @Sendable (Int) -> Void
  let onOpenSearch: @MainActor @Sendable () -> Void
  let onLogin: @MainActor @Sendable () -> Void
  let onRefresh: @MainActor @Sendable () async -> Void
  let onLoadMore: @MainActor @Sendable (Int) async -> Void
  let onRetryLoadMore: @MainActor @Sendable () async -> Void
  @State private var visiblePostID: Int?
  @Environment(\.displayScale) private var displayScale

  var body: some View {
    GeometryReader { geometry in
      let viewportSize = CGSize(
        width: geometry.size.width
          + geometry.safeAreaInsets.leading
          + geometry.safeAreaInsets.trailing,
        height: geometry.size.height
          + geometry.safeAreaInsets.top
          + geometry.safeAreaInsets.bottom
      )

      ScrollView(.vertical) {
        LazyVStack(spacing: 0) {
          ForEach(Array(posts.enumerated()), id: \.element.id) { index, post in
            PhotoFeedCard(
              post: post,
              boardID: boardID,
              isCurrent: (visiblePostID ?? posts.first?.id) == post.id,
              size: viewportSize,
              safeAreaInsets: geometry.safeAreaInsets,
              onOpenPost: { onOpenPost(post.id) },
              onOpenSearch: onOpenSearch,
              onLogin: onLogin
            )
            .frame(width: viewportSize.width, height: viewportSize.height)
            .id(post.id)
            .task(id: post.id, priority: .utility) {
              await prefetchNextCover(after: index, targetSize: viewportSize)
            }
          }
        }
        .scrollTargetLayout()
      }
      .scrollIndicators(.hidden)
      .scrollTargetBehavior(.paging)
      .scrollPosition(id: $visiblePostID)
      .onChange(of: visiblePostID) { _, currentID in
        if let currentID { Task { await onLoadMore(currentID) } }
      }
      .onChange(of: posts.last?.id, initial: true) { _, _ in
        if let currentID = visiblePostID ?? posts.first?.id {
          Task { await onLoadMore(currentID) }
        }
      }
      .overlay(alignment: .top) {
        if visiblePostID == posts.last?.id {
          VStack(spacing: 8) {
            if isLoadingMore {
              ProgressView("다음 사진을 불러오는 중…")
            } else if let loadMoreError {
              Text(loadMoreError)
              Button("다음 사진 다시 불러오기") { Task { await onRetryLoadMore() } }
                .accessibilityIdentifier("photo-feed-load-more-retry")
            }
          }
          .font(.subheadline)
          .padding()
          .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
          .padding(.top, geometry.safeAreaInsets.top + topInset)
          .padding(.horizontal)
          .opacity(isLoadingMore || loadMoreError != nil ? 1 : 0)
        }
      }
      .refreshable {
        await onRefresh()
      }
      .ignoresSafeArea()
    }
    .background(Color.black.ignoresSafeArea())
  }

  private func prefetchNextCover(after index: Int, targetSize: CGSize) async {
    let nextIndex = posts.index(after: index)
    guard posts.indices.contains(nextIndex) else { return }
    await PhotoImagePipeline.shared.prefetch(
      posts[nextIndex].coverURL,
      targetSize: targetSize,
      displayScale: displayScale
    )
  }
}

private struct PhotoFeedCard: View {
  @Environment(\.accountSession) private var account
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var burst = 0
  @State private var isZoomed = false
  let post: PhotoPost
  let boardID: Int?
  let isCurrent: Bool
  let size: CGSize
  let safeAreaInsets: EdgeInsets
  let onOpenPost: @MainActor @Sendable () -> Void
  let onOpenSearch: @MainActor @Sendable () -> Void
  let onLogin: @MainActor @Sendable () -> Void

  var body: some View {
    ZStack(alignment: .topLeading) {
      cover

      LinearGradient(
        stops: [
          .init(color: .clear, location: 0),
          .init(color: .black.opacity(0.12), location: 0.28),
          .init(color: .black.opacity(0.9), location: 1),
        ],
        startPoint: .top,
        endPoint: .bottom
      )
      .frame(height: max(size.height * 0.5, 300))
      .frame(maxHeight: .infinity, alignment: .bottom)
      .allowsHitTesting(false)

      Color.clear
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: leaveLike)
        .onTapGesture(perform: onOpenPost)
        .accessibilityElement()
        .accessibilityLabel("\(post.writer.name)의 \(post.title)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, onOpenPost)
        .accessibilityAction(named: "좋아요 남기기", leaveLike)
        .accessibilityIdentifier("photo-feed-card")

      Text("SENSTA")
        .font(.custom(SenstaTheme.displayFontName, fixedSize: 20))
        .foregroundStyle(.white)
        .padding(.leading, 18)
        .padding(.top, safeAreaInsets.top + 16)
        .allowsHitTesting(false)
        .accessibilityIdentifier("sensta-feed-wordmark")

      VStack(alignment: .leading, spacing: 12) {
        writerHeader
          .allowsHitTesting(false)

        Text(post.title)
          .font(SenstaTheme.display(23, relativeTo: .title2))
          .foregroundStyle(.white)
          .lineLimit(2)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.trailing, 56)
          .accessibilityIdentifier("photo-feed-title-\(post.id)")
          .allowsHitTesting(false)
          .overlay(alignment: .trailing) {
            Button(action: onOpenSearch) {
              Image(systemName: "magnifyingglass")
                .font(.body.weight(.medium))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.black.opacity(0.25), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("탐색")
            .accessibilityIdentifier("photo-feed-search")
          }

        PostReactionBar(
          post: post, boardID: boardID, account: account, maxKinds: 3,
          identifier: { "photo-feed-\($0)-\(post.id)" }, onLogin: onLogin
        )
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)

        countLabel(
          "bubble.right", count: account?.commentCounts[post.id] ?? post.commentCount, name: "댓글"
        )
        .font(.caption)
        .accessibilityIdentifier("photo-feed-comments-\(post.id)")
        .allowsHitTesting(false)
      }
      .padding(.horizontal, 18)
      .padding(.bottom, safeAreaInsets.bottom + 72)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)

      ReactionBurst(emoji: (reactions.mine ?? .like).emoji, trigger: burst)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }
    .frame(width: size.width, height: size.height)
    .background(Color.black)
    .clipped()
    .contentShape(Rectangle())
    .accessibilityElement(children: .contain)
  }

  private var reactions: ReactionState {
    account?.postReactions.state(for: post) ?? post.reactions
  }

  /// 두 번 누르기는 남기기만 한다. 이미 남긴 리액션을 바꾸거나 취소하지 않는다.
  private func leaveLike() {
    guard let account, account.user != nil else {
      onLogin()
      return
    }
    burst += 1
    guard reactions.mine == nil, let boardID else { return }
    Task { await account.postReactions.set(.like, post: post, boardID: boardID, account: account) }
  }

  private var writerHeader: some View {
    HStack(spacing: 10) {
      if post.writer.profileURL != nil { profileImage }

      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 5) {
          Text(post.writer.name)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .truncationMode(.tail)
            .layoutPriority(1)
          if post.writer.badgeKeys.contains("sensta-app") {
            Image(systemName: "camera.aperture")
              .font(.caption)
              .foregroundStyle(.white.opacity(0.9))
              .accessibilityLabel("SENSTA 앱 포토그래퍼")
          }
        }
        Text("PHOTOGRAPHER")
          .font(.caption2)
          .tracking(1)
          .foregroundStyle(.white.opacity(0.72))
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  @ViewBuilder
  private var profileImage: some View {
    if let url = post.writer.profileURL {
      CachedAsyncPhotoImage(url: url, targetSize: CGSize(width: 38, height: 38)) { phase in
        if case .success(let image) = phase {
          image.resizable().scaledToFill()
        } else {
          Image(systemName: "person.crop.circle.fill")
            .resizable()
            .foregroundStyle(.white.opacity(0.72))
        }
      }
      .frame(width: 38, height: 38)
      .clipShape(Circle())
      .accessibilityLabel("\(post.writer.name) 프로필 사진")
    } else {
      EmptyView()
    }
  }

  private var cover: some View {
    ZStack {
      Color.secondary.opacity(0.12)

      if post.coverURL != nil {
        CachedAsyncPhotoImage(url: post.coverURL, targetSize: size) { phase in
          switch phase {
          case .empty:
            missingPhoto.opacity(0.35)
          case .success(let image):
            image
              .resizable()
              .scaledToFill()
              .frame(width: size.width, height: size.height)
              .scaleEffect(isZoomed ? 1.06 : 1)
          case .failure:
            missingPhoto
          }
        }
      } else {
        missingPhoto
      }
    }
    .frame(width: size.width, height: size.height)
    // 넘길 때 페이지보다 덜 움직여 깊이를 준다. 드러나는 빈 부분은 항상 화면 밖에 있다.
    .visualEffect { [reduceMotion] content, proxy in
      content.offset(
        y: reduceMotion ? 0 : -proxy.frame(in: .scrollView(axis: .vertical)).minY * 0.25)
    }
    .clipped()
    // 멈춰 있는 사진은 아주 천천히 다가온다.
    .onChange(of: isCurrent && !reduceMotion, initial: true) { _, zooms in
      withAnimation(zooms ? .easeOut(duration: 9) : nil) { isZoomed = zooms }
    }
    .accessibilityHidden(true)
  }

  private var missingPhoto: some View {
    Image(systemName: "photo")
      .font(.largeTitle)
      .foregroundStyle(.white.opacity(0.6))
  }

  private func countLabel(_ systemImage: String, count: Int, name: String) -> some View {
    Label(count.formatted(.number.notation(.compactName)), systemImage: systemImage)
      .foregroundStyle(.white.opacity(0.86))
      .accessibilityLabel("\(name) \(count)개")
  }
}

/// 사진을 두 번 누르면 가운데에서 튀어나왔다가 사라지는 리액션.
private struct ReactionBurst: View {
  let emoji: String
  let trigger: Int
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private struct Frame {
    var scale = 1.0
    var opacity = 0.0
  }

  var body: some View {
    Text(emoji)
      .font(.system(size: 96))
      .accessibilityHidden(true)
      .keyframeAnimator(initialValue: Frame(), trigger: trigger) { [reduceMotion] content, frame in
        content.scaleEffect(reduceMotion ? 1 : frame.scale).opacity(frame.opacity)
      } keyframes: { _ in
        KeyframeTrack(\.scale) {
          MoveKeyframe(0.3)
          SpringKeyframe(1, duration: 0.45, spring: .bouncy)
        }
        KeyframeTrack(\.opacity) {
          MoveKeyframe(1)
          LinearKeyframe(1, duration: 0.45)
          LinearKeyframe(0, duration: 0.26)
        }
      }
      .accessibilityHidden(true)
  }
}

#Preview {
  ContentView(
    service: PreviewPhotoFeedService(),
    detailService: PreviewPhotoPostDetailService()
  )
}

private struct PreviewPhotoPostDetailService: PhotoPostDetailServing {
  func fetchPost(id: Int) async throws -> PhotoPostDetail {
    PhotoPostDetail(
      post: PhotoPost(
        id: id,
        title: "사진으로 이어지는 커뮤니티",
        content: "SENSTA에서 사진과 이야기를 함께 만나보세요.",
        submitted: .now,
        viewCount: 24,
        coverURL: nil,
        commentCount: 3,
        reactions: ReactionState(counts: [.like: 12]),
        writer: PhotoPostWriter(
          id: 1,
          name: "SENSTA",
          profileURL: nil,
          badgeKeys: ["sensta-app"]
        )
      ),
      images: [],
      tags: [PhotoPostTag(id: 1, name: "사진")],
      attachments: [],
      previousPostID: nil,
      nextPostID: nil,
      shareURL: nil
    )
  }
}

private struct PreviewPhotoFeedService: PhotoFeedServing {
  func fetchPage(_ page: Int) async throws -> PhotoFeedPage {
    PhotoFeedPage(
      totalPostCount: 1,
      posts: [
        PhotoPost(
          id: 1,
          title: "사진으로 이어지는 커뮤니티",
          content: "",
          submitted: .now,
          viewCount: 24,
          coverURL: nil,
          commentCount: 3,
          reactions: ReactionState(counts: [.like: 12]),
          writer: PhotoPostWriter(
            id: 1,
            name: "SENSTA",
            profileURL: nil,
            badgeKeys: ["sensta-app"]
          )
        )
      ]
    )
  }
}
