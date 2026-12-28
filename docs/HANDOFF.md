# 1.1 다음 버전 이어하기: 동의·소식 받기와 웹 새 기능

2026-12-28 기준 인수인계 문서다. 규칙, API, 단계, 확인 목록은 두 앱이 같으므로 형제 저장소의
**`../sensta.git/docs/HANDOFF.md`를 먼저 읽는다.** 여기에는 iOS에만 해당하는 내용을 적는다. 작업을 마치면
[프로젝트 상태](PROJECT_STATUS.md)로 옮기고 이 파일은 지운다.

> 새 세션을 시작할 때: **docs/HANDOFF.md와 ../sensta.git/docs/HANDOFF.md를 읽고 이어서 하자.**

## 시작하기 전에

- `1.1 (3)`의 심사 결과를 먼저 확인한다(2026-12-25 제출). 심사 중인 빌드는 바꾸지 않고 다음 버전 `1.2 (4)`에 담는 것을 권한다.
- 새 이용약관과 개인정보처리방침(`2026-12-28`)은 `sensta.me`에서 2027-01-06에 시행한다. 지금 앱은 고치지 않아도
  가입과 로그인이 된다.
- 웹에 약관 정보 조회(공통 문서 1단계)가 생긴 뒤 시작한다. 이 작업은 Mac이 없어도 할 수 있다.

## iOS에서 바꿀 곳

| 할 일 | 파일 |
| --- | --- |
| `signup`, `verifySignup`을 폼 대신 JSON으로 보내고 `consent` 추가 | `SENSTA/AccountSession.swift` |
| 가입 체크 나누기 | `SENSTA/EmailSignupView.swift` |
| Apple·Google 첫 로그인 뒤 환영 창 | `SENSTA/AccountSession.swift`, `SENSTA/AccountView.swift` |
| 기기에만 저장하던 동의(`policyVersion`, `2026-08-21` 고정)를 서버 기록으로 | `SENSTA/PhotoUpload.swift` |
| 소식 받기, 연락받을 메일, 내 동의 기록 | `SENSTA/AccountView.swift` |
| 알림 type 5~17 문구. 지금은 `default`가 모두 메시지로 적는다 | `SENSTA/PhotoNotifications.swift` |
| 댓글 속 이모티콘. 지금은 태그를 모두 지워 빈 댓글이 된다(코드로만 확인) | `SENSTA/PhotoPostDetailView.swift` |

- **가입 문구가 웹과 다르다.** 지금은 "이용약관과 개인정보 처리방침에 동의합니다" 하나다. 방침은 동의가 아니라 안내이므로
  "이용약관에 동의합니다", "만 14세 이상입니다"로 나누고 방침은 링크로 둔다.
- **폼으로 보내면 동의한 문서의 날짜가 오류 없이 사라진다.** 반드시 `application/json`으로 보내고 본문을 계약 테스트로 고정한다.
- 묻지 않은 소식 받기는 키를 빼야 한다. 자동으로 만든 `Encodable`은 `nil`인 옵셔널의 키를 빼므로 `Bool?`을 그대로 쓰면 된다.
  리액션 취소(`null`을 꼭 보내야 함)와 반대다.
- **애플 가리기 메일**: 이 주소로는 지금 댓글 알림과 소식 메일을 보내지 않는다. `GET /auth/user/consent`의 `blocked`가 `relay`이면 연락받을 메일을
  권한다. 강요하지 않는다. Apple 로그인으로 가입할 때 다른 주소를 필수로 받으면 심사 지침에 어긋날 수 있다.
  Apple 개발자 계정에 발신 도메인을 등록하고 웹의 `/admin/mail`에서 켜면 이 제한이 풀린다.
- 환영 창과 안내 카드는 Dynamic Type, VoiceOver, 동작 줄이기, 밝은·어두운 화면에서 확인한다.
- App Store Connect의 앱 개인정보에서 이메일 주소의 용도에 마케팅을 더해야 하는지 제출 전에 확인한다.
