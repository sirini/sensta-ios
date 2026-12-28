import Foundation
import Observation
import SwiftUI

/// 동의 기록의 종류. termsSeen과 privacy는 동의가 아니라 안내를 확인했다는 뜻이다.
enum ConsentKind {
  static let terms = "terms"
  static let termsSeen = "terms_seen"
  static let privacy = "privacy"
  static let age14 = "age14"
  static let newsletter = "newsletter"
}

/// 동의를 고른 화면. 서버가 아는 값만 보낸다.
enum ConsentSource: String, Encodable, Sendable {
  case welcome, write, notice, profile
}

/// 가입 요청에 함께 싣는 동의. newsletter는 묻지 않았으면 nil이라 본문에서 빠지고, false는 거절로 남는다.
struct SignupConsent: Encodable, Equatable, Sendable {
  let termsVersion: String
  let privacyVersion: String
  let age14: Bool
  let newsletter: Bool?
}

struct ConsentItem: Encodable, Equatable, Sendable {
  let kind: String
  var version: String? = nil
  let granted: Bool
}

struct ConsentRecord: Decodable, Equatable, Sendable {
  let kind: String
  let version: String
  let granted: Bool
  let source: String
  let wording: String
  let created: Int64
}

struct ConsentState: Decodable, Equatable, Sendable {
  let latest: [String: ConsentRecord]
  let newMember: Bool
  let loginEmail: String
  let contactEmail: String
  let blocked: String
  let history: [ConsentRecord]

  private enum CodingKeys: String, CodingKey {
    case latest, newMember, loginEmail, contactEmail, blocked, history
  }

  init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    // Go는 빈 목록을 null로 보낼 수 있다.
    latest = try values.decodeIfPresent([String: ConsentRecord].self, forKey: .latest) ?? [:]
    newMember = try values.decode(Bool.self, forKey: .newMember)
    loginEmail = try values.decode(String.self, forKey: .loginEmail)
    contactEmail = try values.decode(String.self, forKey: .contactEmail)
    blocked = try values.decode(String.self, forKey: .blocked)
    history = try values.decodeIfPresent([ConsentRecord].self, forKey: .history) ?? []
  }

  var isSubscribed: Bool { latest[ConsentKind.newsletter]?.granted == true }

  /// 마지막으로 동의한 약관의 날짜. 없으면 빈 값이다. 날짜는 YYYY-MM-DD라 글자 순서로 비교한다.
  var agreedTerms: String {
    guard let record = latest[ConsentKind.terms], record.granted else { return "" }
    return record.version
  }

  /// 소셜 로그인으로 막 가입해 아직 약관에 답하지 않은 회원인지. 기존 회원에게는 묻지 않는다.
  var needsWelcome: Bool { newMember && agreedTerms.isEmpty }

  var seenPolicies: SeenPolicies {
    SeenPolicies(
      terms: max(agreedTerms, latest[ConsentKind.termsSeen]?.version ?? ""),
      privacy: latest[ConsentKind.privacy]?.version ?? "")
  }
}

/// 이미 확인한 문서의 날짜. 비회원은 기기에, 회원은 서버에 남는다.
struct SeenPolicies: Equatable, Sendable {
  var terms = ""
  var privacy = ""
}

/// 웹이 알려 주는 시행 중인 문서와 예정된 변경.
struct LegalVersions: Decodable, Equatable, Sendable {
  struct Document: Decodable, Equatable, Sendable {
    let current: String
    let reagree: String?
    let announcement: Announcement?
  }

  struct Announcement: Decodable, Equatable, Sendable {
    struct Notice: Decodable, Equatable, Sendable { let ko: String? }
    let version: String
    let effective: String
    let started: Bool
    let notice: Notice?
  }

  let terms: Document
  let privacy: Document
  let mailReady: Bool
  let newsletterIntro: String

  func notice(for seen: SeenPolicies) -> PolicyNotice? {
    let notice = PolicyNotice(
      terms: terms.announcement.flatMap { $0.version > seen.terms ? $0 : nil },
      privacy: privacy.announcement.flatMap { $0.version > seen.privacy ? $0 : nil })
    return notice.documents.isEmpty ? nil : notice
  }
}

struct PolicyNotice: Equatable, Sendable {
  let terms: LegalVersions.Announcement?
  let privacy: LegalVersions.Announcement?

  var documents: [LegalVersions.Announcement] { [terms, privacy].compactMap { $0 } }

  private var earliest: LegalVersions.Announcement? {
    documents.min { $0.effective < $1.effective }
  }

  var title: String {
    if documents.count > 1 {
      return earliest?.started == true
        ? "약관과 개인정보처리방침이 조금 바뀌었어요" : "약관과 개인정보처리방침이 조금 바뀌어요"
    }
    return terms != nil ? "이용약관: 바뀐 내용이 있어요" : "개인정보처리방침: 바뀐 내용이 있어요"
  }

  var schedule: String {
    guard let earliest else { return "" }
    let date = ConsentText.monthDay(earliest.effective)
    return earliest.started ? "\(date)부터 적용하고 있어요." : "\(date)부터 적용해요."
  }
}

struct ConsentAnswers: Equatable, Sendable {
  var terms = false
  var age14 = false
  var newsletter = false

  func isComplete(asksAge: Bool) -> Bool { terms && (!asksAge || age14) }
}

enum ConsentText {
  static let requiredMissing = "이용약관 동의와 만 14세 이상 확인이 필요해요"
  static let newsletterDetail =
    "새 소식, 행사, 이벤트를 이메일로 보내 드려요. 광고가 담길 수 있고, 언제든 그만 받을 수 있어요."
  static let saved = "확인했어요. 기록은 내 계정에서 볼 수 있어요."
  static let saveFailed = "저장하지 못했어요. 잠시 후 다시 시도해 주세요."

  /// "2027-01-06"을 "1월 6일"로 바꾼다. 모르는 형식이면 그대로 보여 준다.
  static func monthDay(_ date: String) -> String {
    let parts = date.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3 else { return date }
    return "\(parts[1])월 \(parts[2])일"
  }

  static func newsletterChanged(granted: Bool, on date: Date) -> String {
    let today = format(date, "M월 d일")
    return granted ? "\(today), 소식 받기를 시작했어요" : "\(today), 소식을 보내지 않기로 했어요"
  }

  /// 메일이 닿지 않는 까닭. 되돌아온 주소의 이유는 종류가 정해져 있지 않다.
  static func blocked(_ reason: String) -> String? {
    switch reason {
    case "": nil
    case "relay": "애플의 가리기 메일 주소로는 알림이 닿지 않아요. 다른 주소를 적어 주세요."
    case "none": "메일을 받을 수 있는 주소가 없어요. 알림을 받으려면 주소를 적어 주세요."
    default: "이 주소로 보낸 메일이 되돌아와서 더 보내지 않고 있어요. 다른 주소를 적어 주세요."
    }
  }

  static func title(of record: ConsentRecord) -> String {
    switch record.kind {
    case ConsentKind.terms: "이용약관 동의"
    case ConsentKind.termsSeen: "이용약관 변경 안내 확인"
    case ConsentKind.privacy: "개인정보처리방침 확인"
    case ConsentKind.age14: "만 14세 이상 확인"
    case ConsentKind.newsletter: record.granted ? "소식 받기 동의" : "소식 받지 않음"
    default: record.kind
    }
  }

  static func detail(of record: ConsentRecord) -> String {
    let time = format(
      Date(timeIntervalSince1970: Double(record.created) / 1_000), "yyyy.MM.dd HH:mm")
    let place =
      switch record.source {
      case "signup": "회원가입"
      case "welcome": "첫 로그인"
      case "notice": "변경 안내"
      case "card": "소식 받기 안내"
      case "profile": "프로필"
      case "write": "글쓰기"
      case "mail": "메일 속 링크"
      default: record.source
      }
    return [time, place, record.version.isEmpty ? "" : "\(record.version) 문서"]
      .filter { !$0.isEmpty }.joined(separator: " · ")
  }

  private static func format(_ date: Date, _ pattern: String) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "ko_KR")
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = TimeZone(identifier: "Asia/Seoul")
    formatter.dateFormat = pattern
    return formatter.string(from: date)
  }
}

enum ConsentEndpoint {
  private struct RecordBody: Encodable {
    let items: [ConsentItem]
    let source: ConsentSource
  }

  /// 약관 정보는 웹이 준다. GOAPI 주소(/goapi/) 아래가 아니라 같은 도메인의 /api 아래에 있다.
  static func legalVersions(baseURL: URL) throws -> URLRequest {
    var request = try AccountEndpoint.request(baseURL: baseURL, path: "")
    request.url = try siteURL("/api/legal/versions", baseURL: baseURL)
    request.timeoutInterval = 10
    return request
  }

  static func document(_ name: String, version: String? = nil, baseURL: URL) -> URL? {
    guard let url = try? siteURL("/\(name)", baseURL: baseURL) else { return nil }
    guard let version else { return url }
    return url.appending(queryItems: [URLQueryItem(name: "version", value: version)])
  }

  static func state(baseURL: URL) throws -> URLRequest {
    try AccountEndpoint.request(baseURL: baseURL, path: "auth/user/consent")
  }

  static func record(baseURL: URL, items: [ConsentItem], source: ConsentSource) throws
    -> URLRequest
  {
    guard (1...4).contains(items.count) else { throw NuboAPIError.invalidRequest }
    return try json(
      baseURL: baseURL, path: "auth/user/consent", body: RecordBody(items: items, source: source))
  }

  static func requestContact(baseURL: URL, email: String) throws -> URLRequest {
    try json(baseURL: baseURL, path: "auth/user/contact", body: ["email": email])
  }

  static func verifyContact(baseURL: URL, code: String) throws -> URLRequest {
    try json(baseURL: baseURL, path: "auth/user/contact/verify", body: ["code": code])
  }

  static func removeContact(baseURL: URL) throws -> URLRequest {
    try AccountEndpoint.request(baseURL: baseURL, path: "auth/user/contact", method: "DELETE")
  }

  private static func siteURL(_ path: String, baseURL: URL) throws -> URL {
    guard baseURL.scheme == "https", baseURL.host != nil,
      let url = URL(string: path, relativeTo: baseURL)?.absoluteURL
    else { throw NuboAPIError.configuration }
    return url
  }

  private static func json(baseURL: URL, path: String, body: some Encodable) throws -> URLRequest {
    var request = try AccountEndpoint.request(baseURL: baseURL, path: path, method: "POST")
    request.httpBody = try JSONEncoder().encode(body)
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    return request
  }
}

/// 약관 동의와 안내, 소식 받기, 연락받을 메일. 읽지 못해도 가입·로그인·업로드는 막지 않는다.
@MainActor @Observable
final class ConsentCenter {
  private struct Acknowledgement: Decodable {
    let success: Bool
    let code: Int
  }

  static let seenTermsKey = "sensta.policy-notice.seen-terms"
  static let seenPrivacyKey = "sensta.policy-notice.seen-privacy"
  /// 서버 기록이 생기기 전부터 쓰던 기기의 동의. 서버를 읽지 못할 때와 기록이 없는 기존 회원에게 쓴다.
  static let devicePolicyVersion = "2026-08-21"
  static let devicePolicyKey = "sensta.community-policy.accepted-version"
  private static let legalLifetime: TimeInterval = 60 * 60

  private(set) var legal: LegalVersions?
  private(set) var state: ConsentState?
  private(set) var isSaving = false
  private(set) var message: String?
  /// 연락받을 메일로 확인 코드를 보냈으면 그 주소.
  private(set) var pendingContact: String?
  private(set) var contactError: String?
  private(set) var isAcceptedOnDevice: Bool
  private var isWelcomePostponed = false
  private var seenOnDevice: SeenPolicies
  private let defaults: UserDefaults
  private var legalLoadedAt: Date?
  private var legalTask: Task<Void, Never>?
  /// 로그아웃하거나 회원이 바뀐 뒤 늦게 온 응답을 버리기 위한 표시.
  private var generation = UUID()
  /// 저장하는 동안 먼저 보낸 조회가 늦게 도착해 새 기록을 덮지 않게 한다.
  private var revision = 0

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    isAcceptedOnDevice = defaults.string(forKey: Self.devicePolicyKey) == Self.devicePolicyVersion
    seenOnDevice = SeenPolicies(
      terms: defaults.string(forKey: Self.seenTermsKey) ?? "",
      privacy: defaults.string(forKey: Self.seenPrivacyKey) ?? "")
  }

  func reset() {
    generation = UUID()
    state = nil
    isSaving = false
    message = nil
    pendingContact = nil
    contactError = nil
    isWelcomePostponed = false
  }

  // MARK: 판단

  /// 소식 메일을 켠 사이트에서만 값이 있다.
  var newsletterIntro: String {
    guard let legal, legal.mailReady else { return "" }
    return legal.newsletterIntro.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// 로그인한 회원에게 소식 받기를 물을 때 보여 줄 문구. 이미 답했으면 묻지 않는다.
  var newsletterQuestion: String {
    state?.latest[ConsentKind.newsletter] == nil ? newsletterIntro : ""
  }

  var asksAge: Bool { state?.needsWelcome == true }

  var showsWelcome: Bool { legal != nil && state?.needsWelcome == true && !isWelcomePostponed }

  /// 사진을 올리기 전에 약관을 물어야 하는지.
  var uploadNeedsConsent: Bool {
    guard let legal, let state else { return !isAcceptedOnDevice }
    if state.needsWelcome || state.agreedTerms < (legal.terms.reagree ?? "") { return true }
    return state.agreedTerms.isEmpty && !isAcceptedOnDevice
  }

  func policyNotice(for account: AccountSession) -> PolicyNotice? {
    // 회원의 기록을 읽기 전에는 이미 확인한 안내를 다시 띄울 수 있으므로 기다린다.
    if account.user != nil {
      guard let state, !state.needsWelcome else { return nil }
      return legal?.notice(for: state.seenPolicies)
    }
    return account.needsRestoration ? nil : legal?.notice(for: seenOnDevice)
  }

  /// 가입 요청에 실을 동의. 시행 중인 문서를 모르면 보내지 않고 다음 로그인 때 묻게 둔다.
  func signupConsent(_ answers: ConsentAnswers) -> SignupConsent? {
    legal.map {
      SignupConsent(
        termsVersion: $0.terms.current, privacyVersion: $0.privacy.current,
        age14: answers.age14, newsletter: newsletterIntro.isEmpty ? nil : answers.newsletter)
    }
  }

  // MARK: 조회

  func load(using account: AccountSession) async {
    async let legal: Void = loadLegal(using: account)
    async let state: Void = refresh(using: account)
    _ = await (legal, state)
  }

  /// 화면이 바뀌어 취소되어도 다른 화면이 이어 쓰도록 요청 하나를 함께 기다린다.
  func loadLegal(using account: AccountSession) async {
    if legal != nil, let legalLoadedAt, -legalLoadedAt.timeIntervalSinceNow < Self.legalLifetime {
      return
    }
    if let legalTask { return await legalTask.value }
    guard let baseURL = account.apiBaseURL else { return }
    let task = Task {
      defer { legalTask = nil }
      // 배포 전(404)이거나 시행일을 모르면(503) 동의 기록만 건너뛴다.
      guard let request = try? ConsentEndpoint.legalVersions(baseURL: baseURL),
        let data = try? await account.sendPublic(request),
        let decoded = try? JSONDecoder().decode(LegalVersions.self, from: data)
      else { return }
      legal = decoded
      legalLoadedAt = .now
    }
    legalTask = task
    await task.value
  }

  func refresh(using account: AccountSession) async {
    guard account.user != nil, let baseURL = account.apiBaseURL else { return }
    let current = (generation, revision)
    guard let request = try? ConsentEndpoint.state(baseURL: baseURL),
      let loaded = try? await send(request, using: account),
      current == (generation, revision)
    else { return }
    state = loaded
  }

  // MARK: 저장

  /// 미루면 앱을 켜 둔 동안 다시 띄우지 않고 사진을 올릴 때 다시 묻는다.
  func postponeWelcome() { isWelcomePostponed = true }

  func agreeWelcome(_ answers: ConsentAnswers, using account: AccountSession) async {
    guard answers.isComplete(asksAge: true), !isSaving else { return }
    let owner = generation
    let saved = await saveAgreement(answers, source: .welcome, using: account)
    guard owner == generation else { return }
    if saved { acceptOnDevice() }
    announce(saved ? ConsentText.saved : ConsentText.saveFailed)
  }

  /// 업로드 직전의 동의를 남긴다. 기록하지 못해도 업로드는 계속하고 다음에 다시 묻는다.
  func agreeToUpload(_ answers: ConsentAnswers, using account: AccountSession) async {
    let owner = generation
    if legal != nil, state != nil {
      _ = await saveAgreement(answers, source: .write, using: account)
    }
    if owner == generation { acceptOnDevice() }
  }

  func acknowledge(_ notice: PolicyNotice, using account: AccountSession) async {
    guard account.user != nil else {
      seenOnDevice = SeenPolicies(
        terms: notice.terms?.version ?? seenOnDevice.terms,
        privacy: notice.privacy?.version ?? seenOnDevice.privacy)
      defaults.set(seenOnDevice.terms, forKey: Self.seenTermsKey)
      defaults.set(seenOnDevice.privacy, forKey: Self.seenPrivacyKey)
      return
    }
    guard !isSaving else { return }
    let owner = generation
    let items = [
      notice.terms.map {
        ConsentItem(kind: ConsentKind.termsSeen, version: $0.version, granted: true)
      },
      notice.privacy.map {
        ConsentItem(kind: ConsentKind.privacy, version: $0.version, granted: true)
      },
    ].compactMap { $0 }
    let saved = await save(items, source: .notice, using: account)
    if !saved, owner == generation { announce(ConsentText.saveFailed) }
  }

  func setNewsletter(_ granted: Bool, using account: AccountSession) async {
    guard !isSaving else { return }
    let owner = generation
    let saved = await save(
      [ConsentItem(kind: ConsentKind.newsletter, granted: granted)], source: .profile,
      using: account)
    guard owner == generation else { return }
    announce(
      saved ? ConsentText.newsletterChanged(granted: granted, on: .now) : ConsentText.saveFailed)
  }

  func clearMessage() { message = nil }

  // MARK: 연락받을 메일

  func requestContact(_ email: String, using account: AccountSession) async {
    let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !email.isEmpty, let baseURL = account.apiBaseURL, let owner = beginSaving() else {
      return
    }
    defer { endSaving(owner) }
    contactError = nil
    do {
      let data = try await account.sendAuthenticated(
        ConsentEndpoint.requestContact(baseURL: baseURL, email: email))
      let response = try JSONDecoder().decode(Acknowledgement.self, from: data)
      guard owner == generation else { return }
      switch (response.success, response.code) {
      case (true, _): pendingContact = email
      case (false, 10): contactError = "오늘은 확인 메일을 더 보낼 수 없어요. 내일 다시 시도해 주세요."
      case (false, 3): contactError = "이 주소로는 메일을 보낼 수 없어요. 다른 주소를 적어 주세요."
      default: contactError = "확인 메일을 보내지 못했어요. 잠시 후 다시 시도해 주세요."
      }
    } catch {
      guard owner == generation else { return }
      contactError = "확인 메일을 보내지 못했어요. 잠시 후 다시 시도해 주세요."
    }
  }

  func verifyContact(_ code: String, using account: AccountSession) async {
    guard let baseURL = account.apiBaseURL, let owner = beginSaving() else { return }
    defer { endSaving(owner) }
    contactError = nil
    do {
      let updated = try await send(
        ConsentEndpoint.verifyContact(baseURL: baseURL, code: code), using: account)
      guard owner == generation else { return }
      state = updated
      announce("이제 \(updated.contactEmail) 주소로 보내 드려요")
      pendingContact = nil
    } catch {
      guard owner == generation else { return }
      if case NuboAPIError.server = error {
        contactError = "코드가 다르거나 시간이 지났어요. 다시 확인해 주세요."
      } else {
        contactError = "코드를 확인하지 못했어요. 연결을 확인한 뒤 다시 시도해 주세요."
      }
    }
  }

  func restartContact() {
    pendingContact = nil
    contactError = nil
  }

  func removeContact(using account: AccountSession) async {
    guard let baseURL = account.apiBaseURL, let owner = beginSaving() else { return }
    defer { endSaving(owner) }
    let updated = try? await send(
      ConsentEndpoint.removeContact(baseURL: baseURL), using: account)
    guard owner == generation else { return }
    if let updated { state = updated }
    announce(updated == nil ? ConsentText.saveFailed : "연락받을 메일을 지웠어요")
  }

  // MARK: 내부

  private func saveAgreement(
    _ answers: ConsentAnswers, source: ConsentSource, using account: AccountSession
  ) async -> Bool {
    guard let legal else { return false }
    var items = [
      ConsentItem(kind: ConsentKind.terms, version: legal.terms.current, granted: true),
      ConsentItem(kind: ConsentKind.privacy, version: legal.privacy.current, granted: true),
    ]
    if asksAge { items.append(ConsentItem(kind: ConsentKind.age14, granted: true)) }
    if !newsletterQuestion.isEmpty {
      items.append(ConsentItem(kind: ConsentKind.newsletter, granted: answers.newsletter))
    }
    return await save(items, source: source, using: account)
  }

  private func save(
    _ items: [ConsentItem], source: ConsentSource, using account: AccountSession
  ) async -> Bool {
    guard account.user != nil, let baseURL = account.apiBaseURL, let owner = beginSaving() else {
      return false
    }
    defer { endSaving(owner) }
    guard
      let request = try? ConsentEndpoint.record(baseURL: baseURL, items: items, source: source),
      let updated = try? await send(request, using: account), owner == generation
    else { return false }
    state = updated
    return true
  }

  private func beginSaving() -> UUID? {
    guard !isSaving else { return nil }
    isSaving = true
    revision += 1
    return generation
  }

  private func endSaving(_ owner: UUID) {
    guard owner == generation else { return }
    isSaving = false
    revision += 1
  }

  // 동의 관련 요청은 모두 바뀐 뒤의 전체 상태를 돌려준다.
  private func send(_ request: URLRequest, using account: AccountSession) async throws
    -> ConsentState
  {
    let data = try await account.sendAuthenticated(request)
    return try JSONDecoder().decode(AccountEnvelope<ConsentState>.self, from: data).checked()
  }

  private func acceptOnDevice() {
    isAcceptedOnDevice = true
    defaults.set(Self.devicePolicyVersion, forKey: Self.devicePolicyKey)
  }

  private func announce(_ text: String) {
    message = text
    AccessibilityNotification.Announcement(text).post()
  }
}
