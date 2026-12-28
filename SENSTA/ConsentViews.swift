import SwiftUI

/// 가입, 첫 로그인, 업로드에서 함께 쓰는 동의 항목. 방침은 동의가 아니라 안내이므로 링크만 둔다.
struct ConsentFields: View {
  @Binding var answers: ConsentAnswers
  let asksAge: Bool
  let newsletterIntro: String
  let baseURL: URL?

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      check("이용약관에 동의합니다 (필수)", isOn: $answers.terms, identifier: "consent-terms")
      if asksAge {
        check("만 14세 이상입니다 (필수)", isOn: $answers.age14, identifier: "consent-age14")
      }
      if !newsletterIntro.isEmpty {
        check(
          "\(newsletterIntro) (선택)", detail: ConsentText.newsletterDetail,
          isOn: $answers.newsletter, identifier: "consent-newsletter")
      }
      Text("개인정보를 어떻게 다루는지는 개인정보처리방침에 적어 두었어요.")
        .font(.footnote)
        .foregroundStyle(SenstaTheme.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 4)
      PolicyLinks(baseURL: baseURL, terms: .current, privacy: .current)
    }
  }

  private func check(
    _ text: String, detail: String? = nil, isOn: Binding<Bool>, identifier: String
  ) -> some View {
    Button {
      isOn.wrappedValue.toggle()
    } label: {
      HStack(alignment: .firstTextBaseline, spacing: 10) {
        Image(systemName: isOn.wrappedValue ? "checkmark.circle.fill" : "circle")
        VStack(alignment: .leading, spacing: 4) {
          Text(text)
          if let detail {
            Text(detail).font(.footnote).foregroundStyle(SenstaTheme.secondary)
          }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
      }
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityValue(isOn.wrappedValue ? "선택함" : "선택 안 함")
    .accessibilityIdentifier(identifier)
  }
}

/// 문서 링크. 바뀌는 문서를 안내할 때는 그 날짜의 문서를 연다.
private struct PolicyLinks: View {
  enum Target {
    case current
    case version(String)

    var version: String? {
      if case .version(let value) = self { value } else { nil }
    }
  }

  let baseURL: URL?
  let terms: Target?
  let privacy: Target?

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 18) { links }
      VStack(alignment: .leading, spacing: 0) { links }
    }
    .font(.subheadline)
    .buttonStyle(.borderless)
  }

  @ViewBuilder private var links: some View {
    if let baseURL {
      if let terms,
        let url = ConsentEndpoint.document("terms", version: terms.version, baseURL: baseURL)
      {
        Link("이용약관 보기", destination: url).underline().frame(minHeight: 44)
      }
      if let privacy,
        let url = ConsentEndpoint.document("privacy", version: privacy.version, baseURL: baseURL)
      {
        Link("개인정보처리방침 보기", destination: url).underline().frame(minHeight: 44)
      }
    }
  }
}

/// 약관 변경 안내. 사진 감상을 가리지 않게 화면 위에 겹치지 않고 목록 위에 자리를 차지한다.
struct PolicyNoticeCard: View {
  let account: AccountSession?

  var body: some View {
    if let account, let notice = account.consent.policyNotice(for: account) {
      VStack(alignment: .leading, spacing: 8) {
        Text(notice.title).font(.headline).accessibilityAddTraits(.isHeader)
        Text(notice.schedule).font(.subheadline)
        ForEach(notice.documents.compactMap { $0.notice?.ko }.filter { !$0.isEmpty }, id: \.self) {
          Text($0).font(.subheadline).foregroundStyle(SenstaTheme.secondary)
        }
        PolicyLinks(
          baseURL: account.apiBaseURL, terms: notice.terms.map { .version($0.version) },
          privacy: notice.privacy.map { .version($0.version) })
        Button("확인했어요") {
          Task { await account.consent.acknowledge(notice, using: account) }
        }
        .buttonStyle(.senstaProminent)
        .disabled(account.consent.isSaving)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityIdentifier("policy-notice-acknowledge")
      }
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(16)
      .background(
        SenstaTheme.surface, in: RoundedRectangle(cornerRadius: SenstaTheme.cornerRadius)
      )
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("policy-notice")
    }
  }
}

/// 소셜 로그인으로 막 가입한 회원에게 한 번 묻는다. 미뤄도 사진을 볼 수 있다.
private struct WelcomeConsentCard: View {
  let account: AccountSession
  @State private var answers = ConsentAnswers()
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  var body: some View {
    GeometryReader { geometry in
      ScrollView {
        card
          .padding(24)
          .frame(maxWidth: .infinity, minHeight: geometry.size.height)
          .background {
            // 창 밖을 눌러 닫는 것도 "나중에"로 본다.
            Color.clear.contentShape(Rectangle()).onTapGesture { postpone() }
              .accessibilityHidden(true)
          }
      }
      .scrollBounceBehavior(.basedOnSize)
    }
    .background(Color.black.opacity(reduceTransparency ? 0.72 : 0.52).ignoresSafeArea())
    .accessibilityElement(children: .contain)
    .accessibilityAddTraits(.isModal)
    .accessibilityAction(.escape) { postpone() }
  }

  private var card: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("SENSTA에 오신 걸 환영해요")
        .font(SenstaTheme.display(22, relativeTo: .title2))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("welcome-consent-title")
      Text("시작하기 전에 두 가지만 확인할게요.")
        .font(.subheadline).foregroundStyle(SenstaTheme.secondary)
      ConsentFields(
        answers: $answers, asksAge: true, newsletterIntro: account.consent.newsletterQuestion,
        baseURL: account.apiBaseURL)
      Button {
        Task { await account.consent.agreeWelcome(answers, using: account) }
      } label: {
        Group {
          if account.consent.isSaving {
            ProgressView().tint(SenstaTheme.onPrimary)
          } else {
            Text("동의하고 시작하기")
          }
        }
        .frame(maxWidth: .infinity)
      }
      .buttonStyle(.senstaProminent)
      .disabled(account.consent.isSaving || !answers.isComplete(asksAge: true))
      .accessibilityIdentifier("welcome-consent-agree")
      Button("나중에") { postpone() }
        .frame(maxWidth: .infinity, minHeight: 44)
        .disabled(account.consent.isSaving)
        .accessibilityIdentifier("welcome-consent-later")
    }
    .foregroundStyle(SenstaTheme.foreground)
    .padding(20)
    .frame(maxWidth: 440)
    .background(SenstaTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    // 카드의 빈 곳을 눌러도 닫히지 않게 한다.
    .contentShape(Rectangle())
    .onTapGesture {}
  }

  private func postpone() {
    guard !account.consent.isSaving else { return }
    account.consent.postponeWelcome()
  }
}

private struct ConsentPrompts: ViewModifier {
  let account: AccountSession?

  func body(content: Content) -> some View {
    content
      .overlay {
        if let account, account.consent.showsWelcome {
          WelcomeConsentCard(account: account)
        }
      }
      .overlay(alignment: .bottom) {
        if let account, let message = account.consent.message {
          Text(message)
            .font(.footnote)
            .foregroundStyle(SenstaTheme.foreground)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(SenstaTheme.surface, in: RoundedRectangle(cornerRadius: 12))
            .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
            .padding(24)
            .accessibilityIdentifier("consent-message")
            .task(id: message) {
              do { try await Task.sleep(for: .seconds(4)) } catch { return }
              account.consent.clearMessage()
            }
        }
      }
  }
}

extension View {
  /// 환영 창과 동의 결과 안내. 업적 축하창보다 위에 놓는다.
  func consentPrompts(account: AccountSession?) -> some View {
    modifier(ConsentPrompts(account: account))
  }
}

/// 내 계정의 소식 받기, 연락받을 메일, 내 동의 기록. 서버 상태를 읽지 못하면 보여 주지 않는다.
struct AccountConsentSection: View {
  let account: AccountSession
  let onNavigate: @MainActor () -> Void

  var body: some View {
    let consent = account.consent
    if let state = consent.state {
      let showsNewsletter = !consent.newsletterIntro.isEmpty || state.isSubscribed
      let showsContact = consent.legal?.mailReady == true || !state.contactEmail.isEmpty
      if showsNewsletter || showsContact || !state.history.isEmpty {
        Section("소식과 동의") {
          if showsNewsletter {
            Toggle(
              isOn: Binding(
                get: { state.isSubscribed },
                set: { granted in Task { await consent.setNewsletter(granted, using: account) } })
            ) {
              VStack(alignment: .leading, spacing: 4) {
                Text("소식 받기")
                if !consent.newsletterIntro.isEmpty { supporting(consent.newsletterIntro) }
                supporting(ConsentText.newsletterDetail)
              }
            }
            .disabled(consent.isSaving)
            .accessibilityIdentifier("account-newsletter")
          }
          if showsContact {
            NavigationLink {
              ContactEmailView(account: account).onAppear(perform: onNavigate)
            } label: {
              VStack(alignment: .leading, spacing: 4) {
                Text("연락받을 메일")
                if !state.contactEmail.isEmpty { supporting(state.contactEmail) }
                if let blocked = ConsentText.blocked(state.blocked) { supporting(blocked) }
              }
            }
            .accessibilityIdentifier("account-contact-email")
          }
          if !state.history.isEmpty {
            NavigationLink {
              ConsentHistoryView(history: state.history).onAppear(perform: onNavigate)
            } label: {
              LabeledContent("내 동의 기록", value: "\(state.history.count)건")
            }
            .accessibilityIdentifier("account-consent-history")
          }
        }
      }
    }
  }

  private func supporting(_ text: String) -> some View {
    Text(text).font(.footnote).foregroundStyle(SenstaTheme.secondary)
      .fixedSize(horizontal: false, vertical: true)
  }
}

private struct ConsentHistoryView: View {
  let history: [ConsentRecord]

  var body: some View {
    List(Array(history.enumerated()), id: \.offset) { _, record in
      VStack(alignment: .leading, spacing: 4) {
        Text(ConsentText.title(of: record))
        Text(ConsentText.detail(of: record))
          .font(.footnote).foregroundStyle(SenstaTheme.secondary)
        if !record.wording.isEmpty {
          Text(record.wording).font(.footnote).foregroundStyle(SenstaTheme.secondary)
        }
      }
      .accessibilityElement(children: .combine)
    }
    .navigationTitle("내 동의 기록")
    .navigationBarTitleDisplayMode(.inline)
    .senstaScreenStyle()
  }
}

private struct ContactEmailView: View {
  let account: AccountSession
  @State private var email = ""
  @State private var code = ""

  var body: some View {
    let consent = account.consent
    Form {
      if let state = consent.state {
        if let blocked = ConsentText.blocked(state.blocked) {
          Section { Text(blocked).font(.subheadline) }
        }
        if !state.contactEmail.isEmpty {
          Section {
            Text(state.contactEmail)
            Button("삭제", role: .destructive) {
              Task { await consent.removeContact(using: account) }
            }
            .accessibilityIdentifier("contact-remove")
          } footer: {
            footer("알림과 소식을 이 주소로 보내요. 지우면 로그인 메일로 돌아가요.")
          }
        } else if let pending = consent.pendingContact {
          Section {
            TextField(
              "확인 코드",
              text: Binding(
                get: { code }, set: { code = String($0.filter(\.isNumber).prefix(6)) })
            )
            .textContentType(.oneTimeCode)
            .keyboardType(.numberPad)
            .accessibilityIdentifier("contact-code")
            Button("확인") {
              Task { await consent.verifyContact(code, using: account) }
            }
            .disabled(code.count != 6)
            .accessibilityIdentifier("contact-verify")
            Button("다른 주소 적기") {
              code = ""
              consent.restartContact()
            }
          } footer: {
            footer("\(pending) 주소로 6자리 코드를 보냈어요. 10분 안에 입력해 주세요.")
          }
        } else if consent.legal?.mailReady == true {
          Section {
            TextField("이메일 주소", text: $email)
              .textContentType(.emailAddress)
              .keyboardType(.emailAddress)
              .textInputAutocapitalization(.never)
              .autocorrectionDisabled()
              .accessibilityIdentifier("contact-email")
            Button("확인 메일 받기") {
              code = ""
              Task { await consent.requestContact(email, using: account) }
            }
            .disabled(!EmailSignupValidator.emailIsValid(email))
            .accessibilityIdentifier("contact-request")
          } footer: {
            footer("알림과 소식을 로그인 메일이 아닌 다른 주소로 받고 싶을 때 적어 주세요. 로그인에는 쓰지 않아요.")
          }
        }
        if let error = consent.contactError {
          Section {
            Text(error).font(.subheadline).foregroundStyle(SenstaTheme.error)
              .accessibilityIdentifier("contact-error")
          }
        }
      }
    }
    .disabled(consent.isSaving)
    .navigationTitle("연락받을 메일")
    .navigationBarTitleDisplayMode(.inline)
    .senstaScreenStyle()
  }

  private func footer(_ text: String) -> some View {
    Text(text).foregroundStyle(SenstaTheme.secondary)
  }
}
