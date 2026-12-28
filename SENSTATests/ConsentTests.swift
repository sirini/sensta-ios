import Foundation
import Testing

@testable import SENSTA

private let baseURL = URL(string: "https://sensta.me/goapi/")!

private func legalJSON(
  reagree: String = "", announcement: Bool = true, mailReady: Bool = false, intro: String = ""
) -> Data {
  let notice =
    announcement
    ? #"{"version":"2026-12-28","effective":"2027-01-06","started":false,"change":"minor","notice":{"ko":"안내","en":"notice"}}"#
    : "null"
  return Data(
    """
    {"terms":{"current":"2026-12-25","reagree":"\(reagree)","announcement":\(notice)},
     "privacy":{"current":"2026-12-24","announcement":null},
     "mailReady":\(mailReady),"newsletterIntro":"\(intro)"}
    """.utf8)
}

private func stateJSON(newMember: Bool, latest: String = "{}", blocked: String = "") -> Data {
  Data(
    """
    {"success":true,"error":"","code":0,"result":{"latest":\(latest),"newMember":\(newMember),
     "loginEmail":"a@example.com","contactEmail":"","blocked":"\(blocked)","history":null}}
    """.utf8)
}

private func record(_ kind: String, _ version: String = "", granted: Bool = true) -> String {
  """
  "\(kind)":{"kind":"\(kind)","version":"\(version)","granted":\(granted),"source":"signup","wording":"","created":1798400000000}
  """
}

@MainActor private final class ConsentTokenStore: AccountTokenStoring {
  var tokens: AccountTokens?
  init(_ tokens: AccountTokens?) { self.tokens = tokens }
  func read() throws -> AccountTokens? { tokens }
  func save(_ tokens: AccountTokens) throws { self.tokens = tokens }
  func clear() throws { tokens = nil }
}

private actor ConsentServiceStub: AccountServing {
  let legal: Data?
  let state: Data?
  let saved: Data?
  let pausesState: Bool
  var contactResponse = Data(#"{"success":true,"error":"","code":0,"result":null}"#.utf8)
  private(set) var requests: [URLRequest] = []
  private var continuation: CheckedContinuation<Void, Never>?

  init(legal: Data?, state: Data?, saved: Data? = nil, pausesState: Bool = false) {
    self.legal = legal
    self.state = state
    self.saved = saved
    self.pausesState = pausesState
  }

  func resume() {
    continuation?.resume()
    continuation = nil
  }
  func setContactResponse(_ value: String) { contactResponse = Data(value.utf8) }

  func data(for request: URLRequest) async throws -> Data {
    requests.append(request)
    let response: Data?
    switch (request.httpMethod, request.url?.path) {
    case (_, "/api/legal/versions"): response = legal
    case ("GET", "/goapi/auth/user/consent"):
      if pausesState { await withCheckedContinuation { continuation = $0 } }
      response = state
    case ("POST", "/goapi/auth/user/consent"): response = saved
    case ("POST", "/goapi/auth/user/contact"): response = contactResponse
    default: response = nil
    }
    guard let response else { throw NuboAPIError.httpStatus(503) }
    return response
  }

  func savedData() -> Data? {
    requests.last {
      $0.httpMethod == "POST" && $0.url?.path == "/goapi/auth/user/consent"
    }?.httpBody
  }

  func signin(email: String, password: String) async throws -> (AccountUser, AccountTokens) {
    throw NuboAPIError.httpStatus(401)
  }
  func load(token: String) async throws -> AccountUser {
    AccountUser(uid: 7, name: "사진가", id: "a@example.com", blocked: false)
  }
  func refresh(_ refresh: String) async throws -> AccountTokens {
    throw NuboAPIError.httpStatus(401)
  }
  func logout(token: String) async throws {}
}

struct ConsentContractTests {
  @Test func legalVersionsComeFromTheWebAndNotFromGoapi() throws {
    let request = try ConsentEndpoint.legalVersions(baseURL: baseURL)
    #expect(request.url?.absoluteString == "https://sensta.me/api/legal/versions")
    #expect(request.httpMethod == "GET")
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)

    let legal = try JSONDecoder().decode(LegalVersions.self, from: legalJSON())
    #expect(legal.terms.current == "2026-12-25")
    #expect(legal.terms.announcement?.effective == "2027-01-06")
    #expect(legal.terms.announcement?.notice?.ko == "안내")
    #expect(legal.privacy.current == "2026-12-24")
    #expect(legal.privacy.announcement == nil)
    let quiet = try JSONDecoder().decode(LegalVersions.self, from: legalJSON(announcement: false))
    #expect(quiet.terms.announcement == nil)
  }

  @Test func policyLinksOpenTheAnnouncedVersion() {
    #expect(
      ConsentEndpoint.document("terms", baseURL: baseURL)?.absoluteString
        == "https://sensta.me/terms")
    #expect(
      ConsentEndpoint.document("terms", version: "2026-12-28", baseURL: baseURL)?.absoluteString
        == "https://sensta.me/terms?version=2026-12-28")
  }

  @Test func stateReadsNullHistoryAndDistinguishesRefusal() throws {
    let empty = try JSONDecoder().decode(
      AccountEnvelope<ConsentState>.self, from: stateJSON(newMember: true)
    ).checked()
    #expect(empty.newMember)
    #expect(empty.needsWelcome)
    #expect(empty.history.isEmpty)
    #expect(!empty.isSubscribed)

    let latest = "{\(record("terms", "2026-12-25")),\(record("newsletter", granted: false))}"
    let answered = try JSONDecoder().decode(
      AccountEnvelope<ConsentState>.self,
      from: stateJSON(newMember: true, latest: latest, blocked: "relay")
    ).checked()
    #expect(answered.agreedTerms == "2026-12-25")
    #expect(!answered.needsWelcome)
    #expect(!answered.isSubscribed)
    #expect(ConsentText.blocked(answered.blocked)?.contains("애플") == true)
    #expect(ConsentText.blocked("something-new") != nil)
    #expect(ConsentText.blocked("") == nil)
  }

  @Test func recordOmitsVersionWhenThereIsNone() throws {
    let request = try ConsentEndpoint.record(
      baseURL: baseURL,
      items: [
        ConsentItem(kind: ConsentKind.terms, version: "2026-12-25", granted: true),
        ConsentItem(kind: ConsentKind.newsletter, granted: false),
      ], source: .profile)
    #expect(request.url?.path == "/goapi/auth/user/consent")
    #expect(request.httpMethod == "POST")
    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
    let body = try #require(
      JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any])
    let items = try #require(body["items"] as? [[String: Any]])
    #expect(body["source"] as? String == "profile")
    #expect(items[0]["version"] as? String == "2026-12-25")
    #expect(Set(items[1].keys) == ["kind", "granted"])
    #expect(items[1]["granted"] as? Bool == false)
  }

  @Test func contactRequestsMatchTheContract() throws {
    let request = try ConsentEndpoint.requestContact(baseURL: baseURL, email: "b@example.com")
    #expect(request.url?.path == "/goapi/auth/user/contact")
    #expect(
      try JSONDecoder().decode([String: String].self, from: request.httpBody!)
        == ["email": "b@example.com"])
    let verify = try ConsentEndpoint.verifyContact(baseURL: baseURL, code: "123456")
    #expect(verify.url?.path == "/goapi/auth/user/contact/verify")
    #expect(
      try JSONDecoder().decode([String: String].self, from: verify.httpBody!) == ["code": "123456"])
    let remove = try ConsentEndpoint.removeContact(baseURL: baseURL)
    #expect(remove.httpMethod == "DELETE")
    #expect(remove.url?.path == "/goapi/auth/user/contact")
  }

  @Test func datesReadNaturally() throws {
    #expect(ConsentText.monthDay("2027-01-06") == "1월 6일")
    // 2026-12-27 15:30 UTC는 한국 시간으로 12월 28일이다.
    let date = try #require(ISO8601DateFormatter().date(from: "2026-12-27T15:30:00Z"))
    #expect(
      ConsentText.newsletterChanged(granted: true, on: date) == "12월 28일, 소식 받기를 시작했어요")
  }
}

@MainActor struct ConsentCenterTests {
  private func setup(
    _ service: ConsentServiceStub, signedIn: Bool = true, acceptedOnDevice: Bool = false
  ) async -> AccountSession {
    let defaults = UserDefaults(suiteName: "consent-\(UUID().uuidString)")!
    if acceptedOnDevice {
      defaults.set(ConsentCenter.devicePolicyVersion, forKey: ConsentCenter.devicePolicyKey)
    }
    let account = AccountSession(
      service: service,
      store: ConsentTokenStore(signedIn ? AccountTokens(token: "a", refresh: "r") : nil),
      apiBaseURL: baseURL, defaults: defaults)
    await account.restore()
    return account
  }

  private func savedBody(_ service: ConsentServiceStub) async throws -> [String: Any]? {
    guard let data = await service.savedData() else { return nil }
    return try JSONSerialization.jsonObject(with: data) as? [String: Any]
  }

  @Test func newSocialMemberIsAskedOnceAndAgreementIsRecorded() async throws {
    let service = ConsentServiceStub(
      legal: legalJSON(), state: stateJSON(newMember: true),
      saved: stateJSON(newMember: true, latest: "{\(record("terms", "2026-12-25"))}"))
    let account = await setup(service)
    let consent = account.consent
    await consent.load(using: account)
    #expect(consent.showsWelcome)
    #expect(consent.policyNotice(for: account) == nil)

    await consent.agreeWelcome(ConsentAnswers(terms: true), using: account)
    #expect(await service.savedData() == nil)
    await consent.agreeWelcome(ConsentAnswers(terms: true, age14: true), using: account)
    let body = try #require(try await savedBody(service))
    let items = try #require(body["items"] as? [[String: Any]])
    #expect(body["source"] as? String == "welcome")
    #expect(items.map { $0["kind"] as? String } == ["terms", "privacy", "age14"])
    #expect(items[0]["version"] as? String == "2026-12-25")
    #expect(items[1]["version"] as? String == "2026-12-24")
    #expect(!consent.showsWelcome)
    #expect(!consent.uploadNeedsConsent)
    #expect(consent.message == ConsentText.saved)
    #expect(consent.policyNotice(for: account)?.terms?.version == "2026-12-28")
    // 약관 조회에는 토큰을 붙이지 않는다.
    let legal = await service.requests.first { $0.url?.path == "/api/legal/versions" }
    #expect(legal?.value(forHTTPHeaderField: "Authorization") == nil)
  }

  @Test func postponedWelcomeAsksAgainWhenUploadingEvenIfSavingFails() async throws {
    let service = ConsentServiceStub(
      legal: legalJSON(mailReady: true, intro: "소식을 받아 볼게요"), state: stateJSON(newMember: true))
    let account = await setup(service, acceptedOnDevice: true)
    let consent = account.consent
    await consent.load(using: account)
    consent.postponeWelcome()
    #expect(!consent.showsWelcome)
    #expect(consent.uploadNeedsConsent)
    #expect(consent.asksAge)

    await consent.agreeToUpload(ConsentAnswers(terms: true, age14: true), using: account)
    let body = try #require(try await savedBody(service))
    let items = try #require(body["items"] as? [[String: Any]])
    #expect(body["source"] as? String == "write")
    #expect(items.map { $0["kind"] as? String } == ["terms", "privacy", "age14", "newsletter"])
    #expect(items[3]["granted"] as? Bool == false)
    #expect(!consent.isSaving)
    #expect(consent.uploadNeedsConsent)
  }

  @Test func existingMemberIsAskedOnlyWithoutDeviceAgreementOrAfterMajorChange() async {
    let state = stateJSON(newMember: false)
    let fresh = await setup(ConsentServiceStub(legal: legalJSON(), state: state))
    await fresh.consent.load(using: fresh)
    #expect(!fresh.consent.showsWelcome)
    #expect(fresh.consent.uploadNeedsConsent)
    #expect(!fresh.consent.asksAge)

    let known = await setup(
      ConsentServiceStub(legal: legalJSON(), state: state), acceptedOnDevice: true)
    await known.consent.load(using: known)
    #expect(!known.consent.uploadNeedsConsent)

    let agreed = stateJSON(newMember: false, latest: "{\(record("terms", "2026-12-25"))}")
    let recorded = await setup(ConsentServiceStub(legal: legalJSON(), state: agreed))
    await recorded.consent.load(using: recorded)
    #expect(!recorded.consent.uploadNeedsConsent)

    let major = await setup(
      ConsentServiceStub(legal: legalJSON(reagree: "2027-03-01"), state: agreed),
      acceptedOnDevice: true)
    await major.consent.load(using: major)
    #expect(major.consent.uploadNeedsConsent)
  }

  @Test func unavailableLegalVersionsSkipOnlyTheServerRecord() async throws {
    let service = ConsentServiceStub(legal: nil, state: stateJSON(newMember: true))
    let account = await setup(service)
    let consent = account.consent
    await consent.load(using: account)
    #expect(!consent.showsWelcome)
    #expect(consent.signupConsent(ConsentAnswers(terms: true, age14: true)) == nil)
    #expect(consent.uploadNeedsConsent)
    await consent.agreeToUpload(ConsentAnswers(terms: true, age14: true), using: account)
    #expect(!consent.uploadNeedsConsent)
    #expect(await service.savedData() == nil)
  }

  @Test func signupAsksNewsletterOnlyWhenMailIsReady() async {
    let answers = ConsentAnswers(terms: true, age14: true)
    let closed = await setup(
      ConsentServiceStub(legal: legalJSON(intro: "소식"), state: nil), signedIn: false)
    await closed.consent.loadLegal(using: closed)
    #expect(closed.consent.signupConsent(answers)?.newsletter == nil)
    let open = await setup(
      ConsentServiceStub(legal: legalJSON(mailReady: true, intro: "소식"), state: nil),
      signedIn: false)
    await open.consent.loadLegal(using: open)
    #expect(open.consent.signupConsent(answers)?.newsletter == false)
  }

  @Test func guestRemembersAcknowledgedNoticeOnDevice() async throws {
    let service = ConsentServiceStub(legal: legalJSON(), state: nil)
    let account = await setup(service, signedIn: false)
    await account.consent.load(using: account)
    let notice = try #require(account.consent.policyNotice(for: account))
    #expect(notice.title == "이용약관: 바뀐 내용이 있어요")
    #expect(notice.schedule == "1월 6일부터 적용해요.")
    await account.consent.acknowledge(notice, using: account)
    #expect(account.consent.policyNotice(for: account) == nil)
    #expect(await service.requests.count == 1)
  }

  @Test func memberNoticeWaitsForStateAndIsRecordedAsSeen() async throws {
    let seen = "{\(record("terms", "2026-12-25")),\(record("terms_seen", "2026-12-28"))}"
    let service = ConsentServiceStub(
      legal: legalJSON(), state: stateJSON(newMember: false),
      saved: stateJSON(newMember: false, latest: seen))
    let account = await setup(service)
    await account.consent.loadLegal(using: account)
    #expect(account.consent.policyNotice(for: account) == nil)
    await account.consent.refresh(using: account)
    let notice = try #require(account.consent.policyNotice(for: account))
    await account.consent.acknowledge(notice, using: account)
    let body = try #require(try await savedBody(service))
    #expect(body["source"] as? String == "notice")
    #expect(
      (body["items"] as? [[String: Any]])?.map { $0["kind"] as? String } == ["terms_seen"])
    #expect(account.consent.policyNotice(for: account) == nil)
  }

  @Test func lateResponseAfterLogoutIsDiscarded() async {
    let service = ConsentServiceStub(
      legal: legalJSON(), state: stateJSON(newMember: true), pausesState: true)
    let account = await setup(service)
    let pending = Task { await account.consent.refresh(using: account) }
    while await service.requests.isEmpty { await Task.yield() }
    await account.logout()
    await service.resume()
    await pending.value
    #expect(account.consent.state == nil)
  }

  @Test func contactLimitAndInvalidAddressAreExplained() async {
    let service = ConsentServiceStub(legal: legalJSON(), state: stateJSON(newMember: false))
    let account = await setup(service)
    await service.setContactResponse(#"{"success":false,"error":"","code":10,"result":null}"#)
    await account.consent.requestContact("b@example.com", using: account)
    #expect(account.consent.contactError?.contains("내일") == true)
    #expect(account.consent.pendingContact == nil)
    await service.setContactResponse(#"{"success":false,"error":"","code":3,"result":null}"#)
    await account.consent.requestContact("b@example.com", using: account)
    #expect(account.consent.contactError?.contains("다른 주소") == true)
    await service.setContactResponse(#"{"success":true,"error":"","code":0,"result":null}"#)
    await account.consent.requestContact(" b@example.com ", using: account)
    #expect(account.consent.pendingContact == "b@example.com")
    #expect(account.consent.contactError == nil)
  }
}
