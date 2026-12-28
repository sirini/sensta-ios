import Foundation
import Observation
import SwiftUI

struct PhotoNotification: Identifiable, Equatable, Sendable {
  let id: Int
  let senderID: Int
  let senderName: String
  let senderProfileURL: URL?
  let type: Int
  let postID: Int
  var isRead: Bool
  let submitted: Date
  var isNews = false

  /// 화면에 보여 주는 문장. 회원이 한 일이 아니면 이름을 붙이지 않는다.
  var text: String { namesSender ? "\(senderName)님이 \(message)" : message }

  private var namesSender: Bool { (0...10).contains(type) || type == 13 }

  var message: String {
    switch type {
    case 0: "내 게시글에 리액션을 남겼습니다"
    case 1: "내 댓글에 리액션을 남겼습니다"
    case 2: "내 게시글에 댓글을 남겼습니다"
    case 3: "내 댓글에 답글을 남겼습니다"
    case 4: "나에게 메시지를 보냈습니다"
    case 5: "찜한 상품의 가격을 내렸습니다"
    case 6: "찜한 상품의 거래 상태를 바꿨습니다"
    case 7: "거래 완료 확인을 요청했습니다"
    case 8: "거래 완료를 확인했습니다"
    case 9: "거래 후기를 남겼습니다"
    case 10: "내 구매 정보가 끝난 것 같다고 알려 주었습니다"
    case 11: "여러 회원이 알려 주어 내 구매 글을 종료로 바꿨습니다"
    case 12: "내 구매 정보가 추천을 받아 포인트를 받았습니다"
    case 13: "관심 키워드가 들어간 글을 올렸습니다"
    case 14: "레벨이 올랐습니다"
    case 15: "다시 보기로 한 글을 볼 시간입니다"
    case 16: "내 글이 첫 화면에 다시 소개됐습니다"
    case 17: "올린 이모티콘의 검토가 끝났습니다"
    default: "새 알림이 있습니다"
    }
  }

  var systemImage: String {
    switch type {
    case 0: "heart.fill"
    case 1: "heart"
    case 2: "text.bubble"
    case 3: "arrowshape.turn.up.left"
    case 4: "message"
    default: "bell"
    }
  }
}

struct PhotoNotificationResponseDTO: Decodable, Sendable {
  let success: Bool
  let error: String
  let code: Int
  let result: [PhotoNotificationDTO]?

  func makeNotifications(apiBaseURL: URL) throws -> [PhotoNotification] {
    guard success, code == 0 else { throw NuboAPIError.server(code: code, message: error) }
    return (result ?? []).map { $0.makeNotification(apiBaseURL: apiBaseURL) }
  }
}

struct PhotoNotificationDTO: Decodable, Sendable {
  let uid: Int
  let fromUser: PhotoNotificationWriterDTO
  let type: Int
  let id: String?
  let postUid: Int
  let checked: Bool
  let timestamp: Int64

  func makeNotification(apiBaseURL: URL) -> PhotoNotification {
    PhotoNotification(
      id: uid,
      senderID: fromUser.uid,
      senderName: fromUser.name,
      senderProfileURL: MediaURLResolver.url(for: fromUser.profile, apiBaseURL: apiBaseURL),
      type: type,
      postID: postUid,
      isRead: checked,
      submitted: Date(timeIntervalSince1970: Double(timestamp) / 1_000),
      isNews: id == NuboBoard.news.rawValue
    )
  }
}

struct PhotoNotificationWriterDTO: Decodable, Sendable {
  let uid: Int
  let name: String
  let profile: String
}

private struct PhotoNotificationAcknowledgementDTO: Decodable {
  let success: Bool
  let error: String?
  let code: Int

  func checked() throws {
    guard success, code == 0 else { throw NuboAPIError.server(code: code, message: error ?? "") }
  }
}

enum PhotoNotificationEndpoint {
  static func list(baseURL: URL, limit: Int = 20) throws -> URLRequest {
    guard (1...100).contains(limit),
      var components = URLComponents(
        url: baseURL.appending(path: "home/noti/load"), resolvingAgainstBaseURL: false)
    else { throw NuboAPIError.invalidRequest }
    components.queryItems = [URLQueryItem(name: "limit", value: String(limit))]
    guard let url = components.url else { throw NuboAPIError.invalidRequest }
    var request = URLRequest(url: url)
    request.httpMethod = "GET"
    request.timeoutInterval = 20
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    return request
  }

  static func markRead(baseURL: URL, notificationID: Int) throws -> URLRequest {
    guard notificationID > 0 else { throw NuboAPIError.invalidRequest }
    var request = URLRequest(
      url: baseURL.appending(path: "home/noti/checked/\(notificationID)"))
    request.httpMethod = "PATCH"
    request.timeoutInterval = 20
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    return request
  }

  static func markAllRead(baseURL: URL) -> URLRequest {
    var request = URLRequest(url: baseURL.appending(path: "home/noti/checked"))
    request.httpMethod = "PATCH"
    request.timeoutInterval = 20
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    return request
  }
}

@MainActor @Observable
final class PhotoNotificationCenter {
  private(set) var notifications: [PhotoNotification] = []
  private(set) var isLoading = false
  private(set) var error: String?
  private var loadedIdentity: UUID?

  var hasUnread: Bool { notifications.contains { !$0.isRead } }

  func reset() {
    notifications = []
    error = nil
    isLoading = false
    loadedIdentity = nil
  }

  func load(using account: AccountSession, force: Bool = false) async {
    guard account.user != nil, let baseURL = account.apiBaseURL else {
      reset()
      return
    }
    let identity = account.sessionIdentity
    guard force || loadedIdentity != identity else { return }
    guard !isLoading else { return }
    isLoading = true
    error = nil
    defer { isLoading = false }
    do {
      let data = try await account.sendAuthenticated(
        PhotoNotificationEndpoint.list(baseURL: baseURL))
      let decoded = try JSONDecoder().decode(PhotoNotificationResponseDTO.self, from: data)
        .makeNotifications(apiBaseURL: baseURL)
      guard identity == account.sessionIdentity else { return }
      notifications = decoded
      loadedIdentity = identity
    } catch is CancellationError {
    } catch {
      guard identity == account.sessionIdentity else { return }
      self.error = "알림을 불러오지 못했어요. 잠시 뒤 다시 시도해 주세요."
    }
  }

  func markRead(_ notification: PhotoNotification, using account: AccountSession) async {
    guard !notification.isRead, let baseURL = account.apiBaseURL else { return }
    let identity = account.sessionIdentity
    do {
      let data = try await account.sendAuthenticated(
        PhotoNotificationEndpoint.markRead(baseURL: baseURL, notificationID: notification.id))
      try JSONDecoder().decode(PhotoNotificationAcknowledgementDTO.self, from: data).checked()
      guard identity == account.sessionIdentity else { return }
      notifications = notifications.map { item in
        guard item.id == notification.id else { return item }
        var item = item
        item.isRead = true
        return item
      }
    } catch is CancellationError {
    } catch {
      guard identity == account.sessionIdentity else { return }
      self.error = "알림을 읽음으로 바꾸지 못했어요."
    }
  }

  func markAllRead(using account: AccountSession) async {
    guard hasUnread, let baseURL = account.apiBaseURL else { return }
    let identity = account.sessionIdentity
    do {
      let data = try await account.sendAuthenticated(
        PhotoNotificationEndpoint.markAllRead(baseURL: baseURL))
      try JSONDecoder().decode(PhotoNotificationAcknowledgementDTO.self, from: data).checked()
      guard identity == account.sessionIdentity else { return }
      notifications = notifications.map { item in
        var item = item
        item.isRead = true
        return item
      }
    } catch is CancellationError {
    } catch {
      guard identity == account.sessionIdentity else { return }
      self.error = "알림을 모두 읽음으로 바꾸지 못했어요."
    }
  }
}

struct PhotoNotificationBell: View {
  let hasUnread: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var vibration = 0

  var body: some View {
    Image(systemName: hasUnread ? "bell.fill" : "bell")
      .font(.body.weight(.medium))
      .foregroundStyle(.white)
      .phaseAnimator(reduceMotion ? [0.0] : [0.0, -10, 10, -7, 7, 0], trigger: vibration) {
        content, angle in
        content.rotationEffect(.degrees(angle))
      } animation: { _ in
        .easeInOut(duration: 0.1)
      }
      .frame(width: 44, height: 44)
      .background(.black.opacity(0.25), in: Circle())
      .overlay(alignment: .topTrailing) {
        if hasUnread {
          Circle()
            .fill(SenstaTheme.dot)
            .frame(width: 9, height: 9)
            .overlay(Circle().stroke(.white.opacity(0.9), lineWidth: 1.5))
            .padding(5)
            .accessibilityHidden(true)
        }
      }
      .onAppear { animateIfNeeded() }
      .onChange(of: hasUnread) { _, _ in animateIfNeeded() }
  }

  private func animateIfNeeded() {
    guard hasUnread, !reduceMotion else { return }
    vibration += 1
  }
}

struct PhotoNotificationsView: View {
  let center: PhotoNotificationCenter
  let account: AccountSession
  let detailService: any PhotoPostDetailServing
  let feedService: (any PhotoFeedServing)?
  let pushNotifications: PushNotificationManager

  init(
    center: PhotoNotificationCenter, account: AccountSession,
    detailService: any PhotoPostDetailServing, feedService: (any PhotoFeedServing)? = nil,
    pushNotifications: PushNotificationManager = .shared
  ) {
    self.center = center
    self.account = account
    self.detailService = detailService
    self.feedService = feedService
    self.pushNotifications = pushNotifications
  }

  var body: some View {
    VStack(spacing: 0) {
      pushPermissionCallout
      PolicyNoticeCard(account: account)
        .padding(.horizontal, 16)
        .padding(.top, 12)
      Group {
        if center.isLoading && center.notifications.isEmpty {
          ProgressView("알림을 불러오는 중…")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if center.notifications.isEmpty {
          ContentUnavailableView(
            "확인할 알림이 없어요",
            systemImage: "bell.slash",
            description: Text("새로운 활동이 생기면 이곳에서 알려드릴게요."))
        } else {
          List(center.notifications) { notification in
            if notification.type == 4 {
              NavigationLink {
                DirectMessageView(
                  partner: DirectMessagePartner(
                    id: notification.senderID, name: notification.senderName,
                    profileURL: notification.senderProfileURL),
                  account: account, feedService: feedService, detailService: detailService
                )
                .task { await center.markRead(notification, using: account) }
              } label: {
                notificationRow(notification)
              }
            } else if notification.postID <= 0 {
              Button {
                Task { await center.markRead(notification, using: account) }
              } label: {
                notificationRow(notification)
              }
              .buttonStyle(.plain)
            } else if notification.isNews {
              NavigationLink {
                NewsArticleView(postID: notification.postID, detailService: detailService)
                  .task { await center.markRead(notification, using: account) }
              } label: {
                notificationRow(notification)
              }
            } else {
              NavigationLink {
                PhotoPostDetailView(postID: notification.postID, service: detailService)
                  .task { await center.markRead(notification, using: account) }
              } label: {
                notificationRow(notification)
              }
            }
          }
          .listStyle(.plain)
          .refreshable { await center.load(using: account, force: true) }
        }
      }
    }
    .navigationTitle("알림")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      if center.hasUnread {
        ToolbarItem(placement: .topBarTrailing) {
          Button("모두 읽음") { Task { await center.markAllRead(using: account) } }
            .accessibilityIdentifier("notification-mark-all-read")
        }
      }
    }
    .overlay(alignment: .bottom) {
      if let error = center.error {
        Text(error)
          .font(.footnote)
          .padding(.horizontal, 14)
          .padding(.vertical, 10)
          .background(.regularMaterial, in: Capsule())
          .padding()
          .accessibilityIdentifier("notification-error")
      }
    }
    .task {
      await pushNotifications.synchronize(with: account)
      await center.load(using: account, force: true)
    }
    .senstaScreenStyle()
  }

  @ViewBuilder
  private var pushPermissionCallout: some View {
    switch pushNotifications.authorizationState {
    case .notDetermined:
      permissionCallout(
        message: "좋아요·댓글·1:1 메시지를 놓치지 않도록 푸시 알림을 받을 수 있어요.",
        actionTitle: "알림 켜기"
      ) {
        Task { await pushNotifications.requestAuthorization() }
      }
    case .denied:
      permissionCallout(
        message: "푸시 알림이 꺼져 있어요. iPhone 설정에서 다시 켤 수 있어요.",
        actionTitle: "설정 열기",
        action: pushNotifications.openSystemSettings)
    case .authorized where pushNotifications.registrationError != nil:
      permissionCallout(
        message: pushNotifications.registrationError ?? "푸시 알림을 연결하지 못했어요.",
        actionTitle: "다시 시도"
      ) {
        Task { await pushNotifications.retryRegistration() }
      }
    case .unavailable, .unknown, .authorized:
      EmptyView()
    }
  }

  private func permissionCallout(
    message: String, actionTitle: String, action: @escaping @MainActor () -> Void
  ) -> some View {
    HStack(alignment: .center, spacing: 12) {
      Image(systemName: "bell.badge")
        .font(.title3)
        .foregroundStyle(SenstaTheme.primary)
        .accessibilityHidden(true)
      Text(message)
        .font(.footnote)
        .foregroundStyle(SenstaTheme.secondary)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 4)
      Button(actionTitle, action: action)
        .buttonStyle(.senstaProminent)
        .controlSize(.small)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 12)
    .background(SenstaTheme.container)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("notification-push-permission")
  }

  private func notificationRow(_ notification: PhotoNotification) -> some View {
    HStack(spacing: 12) {
      Image(systemName: notification.systemImage)
        .foregroundStyle(notification.isRead ? SenstaTheme.secondary : SenstaTheme.primary)
        .frame(width: 28)
      VStack(alignment: .leading, spacing: 4) {
        Text(notification.text)
          .fontWeight(notification.isRead ? .regular : .semibold)
        Text(notification.submitted, format: .relative(presentation: .named))
          .font(.caption)
          .foregroundStyle(SenstaTheme.secondary)
      }
      Spacer(minLength: 8)
      if !notification.isRead {
        Circle().fill(SenstaTheme.dot).frame(width: 8, height: 8).accessibilityHidden(true)
      }
    }
    .padding(.vertical, 6)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("notification-\(notification.id)")
  }
}
