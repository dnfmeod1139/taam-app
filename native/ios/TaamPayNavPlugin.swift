// ═══════════════════════════════════════════════════════════════
// TAAM 결제 내비게이션 (iOS) — 안드로이드 TaamPayNavPlugin.java 와 같은 규칙
//
// 왜 필요한가
//   Capacitor iOS 는 allowNavigation 밖의 주소로 가는 최상위 이동을 Safari 로 던진다
//   (WebViewDelegationHandler: UIApplication.shared.open + .cancel). 토스 결제창은
//   *.tosspayments.com 이라 앱 안에서 뜨지만, 거기서 카카오페이를 고르면 카카오 결제
//   페이지가 Safari 로 빠지고 successUrl 도 Safari(로그인 안 됨)에서 열린다 —
//   안드로이드에서 크롬으로 새던 것과 같은 모양이다.
//
// 무엇을 하나 (CAPPlugin.shouldOverrideLoad — 기본 정책보다 먼저 불린다)
//   · http(s) 최상위 이동
//       앱 자신 → 기본(앱 안) · App Store → 기본(스토어) · 토스(tosspayments.com · toss.im) → 앱 안
//       지금 화면이 앱이 아닌 페이지(= 결제 진행 중) → 앱 안 · 그 밖(앱 화면의 외부 링크) → 기본(Safari)
//   · 앱 스킴(kakaotalk:// · ispmobile:// · 카드사 앱카드 …)
//       결제 중이거나 알려진 결제 앱 스킴이면 UIApplication.open, 앱이 없으면 App Store.
//       (Capacitor 기본도 open 은 하지만 앱이 없을 때 아무 일도 일어나지 않았다)
//   · 새 창(targetFrame nil)·iframe·about/data/blob → 손대지 않는다(기본 정책)
//   · 네이티브 브리지 문지기(TaamBridgeGate) — Capacitor 의 "bridge" 메시지 핸들러 앞에 선다.
//       앱 출처(server.url = https://taam-app.vercel.app · capacitor://localhost 오류 화면)의 메인 프레임에서
//       온 호출만 Capacitor 로 넘기고, 결제 중 앱 안에 뜨는 다른 사이트(토스·카카오·카드사, 거기서 이어진
//       아무 페이지)의 호출은 버린다.
//       ⚠ 2026-11-16 적대 리뷰(S2-IOS-1): Capacitor iOS 8.6.2 는 플러그인 JS 를 모든 메인 프레임 문서에
//         넣고(WKUserScript forMainFrameOnly · 출처 거름 없음) 메시지 핸들러도 frameInfo·securityOrigin 을
//         보지 않는다(WebViewDelegationHandler.userContentController(_:didReceive:)). 결제 흐름을 앱 안에
//         붙잡게 되면서 결제 페이지에서 이어진 아무 사이트나 TAAM 의 네이티브 플러그인(소셜 로그인 토큰 ·
//         쿠키 · 받은 푸시 …)을 부를 수 있었다. 안드로이드는 Capacitor 가 이미 출처를 거른다
//         (addWebMessageListener · allowedOriginRules = 앱 + allowNavigation).
//       메시지마다 WebKit 이 붙여 주는 출처를 보므로 페이지가 바뀌는 순간과 경주하지 않는다.
//       ⚠ 남는 것: 네이티브가 결과·이벤트를 돌려줄 때(evaluateJavaScript)는 그 순간 메인 프레임에 떠 있는
//         문서로 간다 — 앱 화면이 결제로 떠난 뒤 늦게 도착한 결과·푸시 이벤트는 결제 페이지가 받을 수 있다
//         (Capacitor 구조 · 안드로이드도 같다). 호출은 못 하므로 새로 가져갈 수는 없다.
//   · 결제 흐름 표시(inPayFlow) — 앱 안에서 결제 페이지(토스 · 결제 중 이어진 페이지)로 보내면 켜고, 앱 화면(server.url 호스트)이
//       다시 커밋되면 끈다. 그동안 앱 화면이 아닌 곳(오류 화면 capacitor://localhost 포함)에서 출발한 이동은 「결제 중」이다.
//       ⚠ 2026-11-16 적대 리뷰 3차(S2-IOS-R2-1): 「결제 중」을 WKWebView.url 하나로 정했다. 결제 페이지가 실패해 Capacitor 가
//         error.html 로 바꾼 뒤 그 화면의 「이전 화면으로」(history.back)를 누르면 WebKit 이 정책을 물을 때 WKWebView.url 이
//         아직 error.html 이라 「앱 화면」으로 보였고, 카카오·카드사 페이지가 Safari(로그인 안 됨)로 빠졌다 — 처음 신고 그대로.
//   · 이동 실패 다루기(TaamWebViewProxy — Capacitor 의 navigationDelegate 앞에 선다)
//       취소된 이동(NSURLErrorCancelled -999 · 정책 변경 WebKitErrorDomain 102)은 오류 화면을 띄우지 않는다 — 실패가 아니다.
//         결제 페이지의 3xx 가 앱 스킴(kakaotalk:// · ispmobile:// · itms-appss://)으로 가면 이 플러그인이 앱을 열고 이동을 취소하는데,
//         WebKit 은 그것을 102 로 알리고 Capacitor 는 무엇이든 error.html 로 바꿨다(결제 앱을 열 때마다 오류 화면).
//       결제 페이지(앱이 아닌 http(s))의 실패는 error.html?pay=1 — 「이전 화면으로 · 결제 계속」을 첫 버튼으로 둔 같은 화면.
//         그 화면에서 뒤로는 결제 흐름 표시 덕에 앱 안에 머문다. 앱 화면의 실패는 종전대로(Capacitor 의 error.html).
//       결제 복귀 주소(앱 주소 + ?toss_pay= · ?toss_billing=) 자체가 실패하면 error.html?pay=1&ret=<그 주소> — 오류 화면의 첫 버튼
//         「결제 확인 다시 시도」가 그 주소를 다시 연다(결제키를 버리지 않는다).
//         ⚠ 2026-11-20 적대 리뷰 4차(S2R3-IOS-1): 성공 복귀 주소는 앱 호스트라 결제 실패로 보지 않고 Capacitor 의 error.html 로 갔고,
//           그 화면의 첫 버튼 「다시 시도」(앱 첫 화면 /?r=…)가 paymentKey·orderId·amount 를 버려 승인 요청이 영영 안 나갔다 — 카카오톡에서
//           돌아온 직후 연결이 한 번 끊기면 처음 신고의 증상이 말없이 돌아왔다. 문서가 커밋된 뒤 끊긴 것(index.html 이 주소에서 결제키를
//           지운 뒤 · didFail)도 같은 주소로 — 실패 주소를 모르면 막 앱 안으로 보낸 복귀 주소(10분 · 다른 앱 이동을 보면 잊는다)를 쓴다.
//   · CapacitorCookies 프롬프트 거름 — prompt('{"type":"CapacitorCookies.get|set",…}') 는 Capacitor 가 대화상자 없이 쿠키를 읽고 쓰는
//       통로다(WebViewDelegationHandler.runJavaScriptTextInputPanelWithPrompt — 프레임·출처·켜짐을 보지 않고 아무 도메인에 HttpOnly 까지 ·
//       action 이 없으면 as! String 으로 앱이 죽는다). TAAM 은 CapacitorCookies 를 켜지 않으므로 어느 출처든 버린다(브리지 문지기와 같은
//       구멍 · 2026-11-20 적대 리뷰 4차 S2R3-IOS-2). 평범한 prompt() 대화상자는 Capacitor 그대로.
//   · 웹 권한 — 카메라·마이크(getUserMedia) · 기기 방향·움직임은 앱 출처와 토스(tosspayments.com — 1.03 에도 앱 안)만
//       Capacitor 그대로(허용), 그 밖의 출처는 거절한다. Capacitor 는 출처를 보지 않고 .grant 한다
//       (WebViewDelegationHandler requestMediaCapturePermissionFor) — 안드로이드 S2R2-AND-B1 과 같은 구멍.
//
// 등록: ios/App/App/capacitor.config.json 의 packageClassList 에 "TaamPayNavPlugin" 을
//   더한다 — npm 플러그인과 같은 길(CapacitorBridge.registerPlugins → NSClassFromString).
//   그래서 클래스 이름을 @objc(TaamPayNavPlugin) 으로 고정한다. scripts/ios_paynav.py 가
//   이 파일을 App 타깃에 넣고 목록을 고친다 (ios/ 는 빌드마다 새로 생긴다).
//
// ⚠ nil 을 돌려주면 언제나 종전 동작이다. 판단이 애매하면 nil 쪽으로 기운다.
// ═══════════════════════════════════════════════════════════════
import Foundation
import UIKit
import WebKit
import Capacitor

@objc(TaamPayNavPlugin)
public class TaamPayNavPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "TaamPayNavPlugin"
    public let jsName = "TaamPayNav"
    public let pluginMethods: [CAPPluginMethod] = []

    /// 결제를 「시작」하는 호스트 — 앱 화면에서 가도 앱 안에서 연다 (하위 도메인 깊이 무관)
    private static let payStartHosts: [String] = ["tosspayments.com", "toss.im"]

    /// 결제 중이어도 스토어로 보낸다(기본 정책 = 외부)
    private static let storeHosts: [String] = ["apps.apple.com", "itunes.apple.com"]

    /// WebView 가 스스로 처리하는 스킴
    private static let passSchemes: Set<String> = ["about", "data", "blob", "javascript", "file"]

    /// 결제 앱 스킴 → App Store (앱이 없을 때) — 토스페이먼츠 React Native SDK 의 목록
    private static let appStoreURLs: [String: String] = [
        "kakaotalk": "https://apps.apple.com/app/id362057947",
        "supertoss": "https://apps.apple.com/app/id839333328",
        "ispmobile": "https://apps.apple.com/app/id369125087",
        "kb-acp": "https://apps.apple.com/app/id695436326",
        "newliiv": "https://apps.apple.com/app/id1573528126",
        "kbbank": "https://apps.apple.com/app/id373742138",
        "mpocket.online.ansimclick": "https://apps.apple.com/app/id535125356",
        "lottesmartpay": "https://apps.apple.com/app/id668497947",
        "lotteappcard": "https://apps.apple.com/app/id688047200",
        "lpayapp": "https://apps.apple.com/app/id1036098908",
        "lmslpay": "https://apps.apple.com/app/id473250588",
        "cloudpay": "https://apps.apple.com/app/id847268987",
        "hanawalletmembers": "https://apps.apple.com/app/id1038288833",
        "hdcardappcardansimclick": "https://apps.apple.com/app/id702653088",
        "shinhan-sr-ansimclick": "https://apps.apple.com/app/id572462317",
        "wooripay": "https://apps.apple.com/app/id1201113419",
        "com.wooricard.wcard": "https://apps.apple.com/app/id1499598869",
        "newsmartpib": "https://apps.apple.com/app/id1470181651",
        "nhallonepayansimclick": "https://apps.apple.com/app/id1177889176",
        "citimobileapp": "https://apps.apple.com/app/id1179759666",
        "shinsegaeeasypayment": "https://apps.apple.com/app/id666237916",
        "naversearchthirdlogin": "https://apps.apple.com/app/id393499958",
        "payco": "https://apps.apple.com/app/id924292102",
        "kftc-bankpay": "https://apps.apple.com/app/id398456030"
    ]

    /// 웹 권한(카메라·마이크 · 기기 방향)을 Capacitor 그대로 맡기는 바깥 호스트 — capacitor.config.json allowNavigation 과 같다
    private static let permissionHosts: [String] = ["tosspayments.com"]

    /// Capacitor iOS 의 메시지 핸들러 이름 — WebViewDelegationHandler 의 handlerName("bridge", private) 과 같은 글자
    static let bridgeHandlerName = "bridge"

    /// 결제 흐름 표시 — 결제 페이지로 보냈다(머리말). 앱 화면이 커밋되면 끈다.
    private var inPayFlow = false
    /// 마지막으로 커밋된 메인 프레임 주소(TaamWebViewProxy.didCommit) — 실패한 주소를 모를 때 결제 중이었나를 본다
    private var lastCommittedURL: URL?
    /// WKWebView 의 navigationDelegate · uiDelegate 는 weak — 플러그인이 쥔다
    private var webViewProxy: TaamWebViewProxy?
    /// 막 앱 안으로 보낸 결제 복귀 주소(앱 주소 + ?toss_pay= · ?toss_billing=)와 그 시각 — 실패 주소를 모를 때 오류 화면에 싣는다(머리말)
    private var lastReturnURL: URL?
    private var lastReturnAt: Date?
    /// 그 복귀 주소를 쓸 수 있는 시간 — 토스 결제키 승인 창(약 10분)
    static let returnKeepSeconds: TimeInterval = 600

    override public func load() {
        installBridgeGate()
        installWebViewProxy()
    }

    /// Capacitor 의 WebViewDelegationHandler 앞에 프록시를 세운다 — CAPBridgeViewController.prepareWebView 가 델리게이트를 단 뒤
    /// 브리지를 만들므로(registerPlugins → load) 여기서는 이미 달려 있다. 다른 것이 달려 있으면(다른 플러그인) 손대지 않는다.
    private func installWebViewProxy() {
        guard let capBridge = bridge as? CapacitorBridge, let webView = capBridge.webView else {
            CAPLog.print("⚡️  TaamPayNav: WebView 를 찾지 못해 이동 실패 다루기 · 웹 권한 거름을 세우지 못함")
            return
        }
        let handler = capBridge.webViewDelegationHandler
        guard webView.navigationDelegate === handler, webView.uiDelegate === handler else {
            CAPLog.print("⚡️  TaamPayNav: 다른 WebView 델리게이트가 있어 이동 실패 다루기 · 웹 권한 거름은 종전대로")
            return
        }
        let proxy = TaamWebViewProxy(target: handler, plugin: self)
        webViewProxy = proxy
        webView.navigationDelegate = proxy
        webView.uiDelegate = proxy
        CAPLog.print("⚡️  TaamPayNav: WebView 델리게이트 프록시 — 취소 오류 무시 · 결제 페이지 오류 화면 · 웹 권한 거름")
    }

    /// Capacitor 의 "bridge" 핸들러를 문지기로 바꿔 단다 — 브리지가 만들어지는 중(CapacitorBridge.init →
    /// registerPlugins → load)이라 첫 페이지가 뜨기 전이다. 핸들러 이름이 하나뿐이라 지우고 단다(add 는 같은
    /// 이름이 있으면 예외). 실패하면(브리지를 못 찾음) 종전 그대로 둔다 — 앱 화면의 네이티브 기능은 살아 있어야 한다.
    private func installBridgeGate() {
        guard let capBridge = bridge as? CapacitorBridge else {
            CAPLog.print("⚡️  TaamPayNav: CapacitorBridge 를 찾지 못해 브리지 문지기를 세우지 못함")
            return
        }
        let handler = capBridge.webViewDelegationHandler
        let gate = TaamBridgeGate(target: handler, config: capBridge.config)
        let controller = handler.contentController
        controller.removeScriptMessageHandler(forName: TaamPayNavPlugin.bridgeHandlerName)
        controller.add(gate, name: TaamPayNavPlugin.bridgeHandlerName)
        CAPLog.print("⚡️  TaamPayNav: 브리지 문지기 — 허용 출처", gate.allowedDescription)
    }

    // 시그니처는 CAPPlugin.h 의 - (NSNumber*)shouldOverrideLoad:(WKNavigationAction*) 그대로
    // (Capacitor iOS 플러그인 가이드 「Override navigation」 과 같은 선언)
    @objc override public func shouldOverrideLoad(_ navigationAction: WKNavigationAction) -> NSNumber? {
        guard let url = navigationAction.request.url,
              let scheme = url.scheme?.lowercased() else { return nil }
        // 앱 화면 · 앱 오류 화면(capacitor://localhost/error.html) — 언제나 기본 정책(앱 안). 결제 흐름 표시가 켜져 있어도
        // 오류 화면을 앱 스킴처럼 밖으로 열지 않는다. 결제 복귀 주소는 기억해 둔다(실패하면 오류 화면에 싣는다 · 머리말) — 메인 프레임 이동만.
        if navigationAction.targetFrame?.isMainFrame == true { noteAppNavigation(url) }
        if isAppURL(url) { return nil }
        let currentURL: URL? = bridge?.webView?.url
        // 결제 중 = 지금 화면이 결제 페이지 · 또는 결제 흐름 표시가 켜져 있고 지금 화면이 앱 화면이 아님(오류 화면 위의 뒤로 — 머리말)
        let inPayment = isPaymentPage(currentURL) || (inPayFlow && !isAppPage(currentURL))

        if scheme == "http" || scheme == "https" {
            // 새 창·iframe 은 기본 정책에 맡긴다 (iframe 은 원래 허용된다)
            guard let frame = navigationAction.targetFrame, frame.isMainFrame else { return nil }
            guard let host = url.host?.lowercased() else { return nil }
            if isAppHost(host) { return nil }                                     // successUrl 포함 — 기본 정책이 앱 안에서 연다
            if TaamPayNavPlugin.hostIn(host, TaamPayNavPlugin.storeHosts) { return nil }
            if TaamPayNavPlugin.hostIn(host, TaamPayNavPlugin.payStartHosts) {    // 토스 결제창
                inPayFlow = true
                return NSNumber(value: false)
            }
            if inPayment {                                                        // 카카오페이·카드사 등 — 앱 안
                inPayFlow = true
                return NSNumber(value: false)
            }
            return nil                                                            // 앱 화면의 외부 링크 — 종전대로 Safari
        }
        if TaamPayNavPlugin.passSchemes.contains(scheme) { return nil }

        let storeURL = TaamPayNavPlugin.appStoreURLs[scheme]
        if !inPayment && storeURL == nil { return nil }                           // 앱 화면의 tel: · mailto: 등 — 기본 정책
        // 앱 화면의 iframe(유튜브 광고 · 지도 embed)이 결제 앱 스킴으로 가도 앱을 열지 않는다 — 기본 정책(iframe 은 허용 →
        // 앱 스킴은 못 읽어 끝난다 · 1.03 과 같다). 결제 페이지 안의 iframe 은 그대로 연다(국내 PG·카드사가 숨은 iframe 으로
        // 앱을 띄운다). 안드로이드 머리말 9(S2R2-AND-B2 · 크롬 shouldBlockSubframeAppLaunches)와 같은 선 — iOS 는 사용자 동작을 못 본다.
        if !inPayment, let frame = navigationAction.targetFrame, !frame.isMainFrame { return nil }

        var target: URL = url
        if scheme == "itmss", let https = URL(string: "https" + String(url.absoluteString.dropFirst(5))) {
            target = https                                                         // 옛 App Store 스킴
        }
        let opening: URL = target
        // 정책 결정이 끝난 뒤 메인 스레드에서 연다 (Capacitor 기본도 UIApplication.open 을 쓴다)
        DispatchQueue.main.async {
            UIApplication.shared.open(opening, options: [:]) { opened in
                guard !opened, let s = storeURL, let store = URL(string: s) else { return }
                UIApplication.shared.open(store, options: [:], completionHandler: nil)  // 앱이 없다 — App Store
            }
        }
        return NSNumber(value: true)
    }

    /// 앱 자신의 주소인가 — 스킴·호스트가 server.url(https://taam-app.vercel.app) 또는 localURL(capacitor://localhost)과 같다
    private func isAppURL(_ url: URL) -> Bool {
        guard let config = bridge?.config, let s = url.scheme?.lowercased(), let h = url.host?.lowercased() else { return false }
        for base in [config.serverURL, config.localURL] where base.scheme?.lowercased() == s && base.host?.lowercased() == h {
            return true
        }
        return false
    }

    /// 지금 화면이 앱 화면(http(s) · server.url 호스트)인가 — 결제 흐름 표시를 끄는 곳. 오류 화면(capacitor://localhost)은 아니다.
    private func isAppPage(_ url: URL?) -> Bool {
        guard let u = url, let s = u.scheme?.lowercased(), s == "http" || s == "https",
              let h = u.host?.lowercased(), let sh = bridge?.config.serverURL.host?.lowercased() else { return false }
        return h == sh
    }

    // ═══ TaamWebViewProxy 가 부른다 ═══

    /// 앱 주소로 가는 이동 — 결제 복귀 주소면 기억하고, 다른 앱 화면 이동이면 잊는다. 오류 화면(capacitor://localhost) 이동은 그대로 둔다
    /// (실패한 복귀 주소를 오류 화면에 실어 가는 중이다).
    private func noteAppNavigation(_ url: URL) {
        guard isAppURL(url) else { return }
        if let ret = TaamPayNavPlugin.cleanReturnURL(url, serverHost: bridge?.config.serverURL.host) {
            lastReturnURL = ret
            lastReturnAt = Date()
        } else if isAppPage(url) {
            lastReturnURL = nil
            lastReturnAt = nil
        }
    }

    /// 오류 화면에 실을 결제 복귀 주소 — 실패한 주소가 복귀 주소면 그것, 실패 주소를 모르거나 앱 주소인데 결제키가 지워진 모양이면
    /// 막 보낸 복귀 주소(10분 안). 그 밖(결제 페이지 · 다른 앱 화면)은 nil.
    func returnURLToKeep(_ failing: URL?) -> URL? {
        let serverHost = bridge?.config.serverURL.host
        if let f = failing {
            if let r = TaamPayNavPlugin.cleanReturnURL(f, serverHost: serverHost) { return r }
            if !isAppPage(f) { return nil }
        }
        guard let r = lastReturnURL, let at = lastReturnAt, Date().timeIntervalSince(at) < TaamPayNavPlugin.returnKeepSeconds else { return nil }
        return r
    }

    /// 결제 복귀 주소의 깨끗한 꼴 — https · server.url 호스트 · 경로 「/」 · 쿼리에 toss_pay= 또는 toss_billing= · URL 쿼리 글자만 · 조각(#…) 버림.
    /// error.html 도 같은 모양만 다시 연다.
    static func cleanReturnURL(_ url: URL, serverHost: String?) -> URL? {
        guard url.scheme?.lowercased() == "https", let h = url.host?.lowercased(), let sh = serverHost?.lowercased(), h == sh else { return nil }
        let path = url.path
        guard path.isEmpty || path == "/" else { return nil }
        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false), let q = comps.percentEncodedQuery, !q.isEmpty else { return nil }
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_.~%&=+-")
        guard q.unicodeScalars.allSatisfy({ safe.contains($0) }) else { return nil }
        guard q.hasPrefix("toss_pay=") || q.hasPrefix("toss_billing=") || q.contains("&toss_pay=") || q.contains("&toss_billing=") else { return nil }
        comps.fragment = nil
        comps.path = "/"
        return comps.url
    }

    /// 메인 프레임이 커밋됐다 — 앱 화면이면 결제 흐름이 끝났다(successUrl · failUrl · 뒤로)
    func noteCommitted(_ url: URL?) {
        lastCommittedURL = url
        if isAppPage(url) { inPayFlow = false }
        // 결제 페이지가 새로 커밋됐다 — 앞서 기억한 복귀 주소는 지난 결제의 것이다(새 결제의 실패에 싣지 않는다)
        if isPaymentPage(url) {
            lastReturnURL = nil
            lastReturnAt = nil
        }
    }

    /// 메인 프레임 이동 실패 — true 면 여기서 끝냈다(Capacitor 의 errorPath 를 부르지 않는다). 머리말 「이동 실패 다루기」.
    func handleNavigationFailure(_ webView: WKWebView, error: Error) -> Bool {
        let ns = error as NSError
        if TaamPayNavPlugin.isCancelLike(domain: ns.domain, code: ns.code) {
            CAPLog.print("⚡️  TaamPayNav: 취소된 이동 — 오류 화면을 띄우지 않음", ns.domain, String(ns.code))
            return true
        }
        let failing = TaamPayNavPlugin.failingURL(of: ns)
        // 결제 복귀 주소(successUrl · failUrl · 카드 등록 복귀)가 실패했다 — 결제키를 실어 「결제 확인 다시 시도」로 (머리말)
        if let ret = returnURLToKeep(failing), let errorURL = bridge?.config.errorPathURL {
            var comps = URLComponents(url: errorURL, resolvingAgainstBaseURL: false)
            let enc = ret.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            comps?.percentEncodedQuery = "pay=1&ret=" + enc
            webView.load(URLRequest(url: comps?.url ?? errorURL))
            CAPLog.print("⚡️  TaamPayNav: 결제 복귀 주소 연결 실패 — 결제 확인 다시 시도 화면", ns.domain, String(ns.code))
            return true
        }
        let payFailure: Bool
        if let f = failing {
            payFailure = isPaymentPage(f)
        } else {
            payFailure = isPaymentPage(lastCommittedURL) || inPayFlow
        }
        guard payFailure, let errorURL = bridge?.config.errorPathURL else { return false }
        inPayFlow = true
        var comps = URLComponents(url: errorURL, resolvingAgainstBaseURL: false)
        comps?.query = "pay=1"
        webView.load(URLRequest(url: comps?.url ?? errorURL))
        CAPLog.print("⚡️  TaamPayNav: 결제 페이지 연결 실패 — 결제 안내 오류 화면", ns.domain, String(ns.code))
        return true
    }

    /// 웹 권한을 Capacitor 그대로 맡길 출처인가 — 앱 출처(server.url · localURL) 또는 http(s) tosspayments.com
    func trustsOrigin(scheme: String, host: String) -> Bool {
        guard let config = bridge?.config else { return false }
        let s = scheme.lowercased()
        let h = host.lowercased()
        if h.isEmpty { return false }
        for base in [config.serverURL, config.localURL] where base.scheme?.lowercased() == s && base.host?.lowercased() == h {
            return true
        }
        return (s == "https" || s == "http") && TaamPayNavPlugin.hostIn(h, TaamPayNavPlugin.permissionHosts)
    }

    /// Capacitor 가 대화상자 없이 쿠키 통로로 쓰는 프롬프트인가 — JSON 객체 + type 이 "CapacitorCookies." 로 시작(Capacitor 와 같은 해석)
    static func isCookieBridgePrompt(_ prompt: String) -> Bool {
        guard let data = prompt.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) as? [String: Any],
              let type = obj["type"] as? String else { return false }
        return type.hasPrefix("CapacitorCookies.")
    }

    /// 실패가 아니라 취소다 — 다른 이동이 앞섰다(-999) · 정책이 막았다(102: 앱 스킴으로 가는 3xx · 다운로드)
    static func isCancelLike(domain: String, code: Int) -> Bool {
        if domain == NSURLErrorDomain && code == NSURLErrorCancelled { return true }
        if domain == "WebKitErrorDomain" && code == 102 { return true }
        return false
    }

    /// 실패한 주소 — NSURLErrorFailingURLErrorKey(URL) 또는 …StringErrorKey(문자열)
    static func failingURL(of error: NSError) -> URL? {
        if let u = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL { return u }
        if let str = error.userInfo[NSURLErrorFailingURLStringErrorKey] as? String { return URL(string: str) }
        return nil
    }

    private func isAppHost(_ host: String) -> Bool {
        guard let config = bridge?.config else { return false }
        if let h = config.serverURL.host?.lowercased(), h == host { return true }
        if let h = config.localURL.host?.lowercased(), h == host { return true }
        return false
    }

    /// 지금 화면이 앱이 아닌 http(s) 페이지인가 = 결제(토스) 흐름 안에 있다
    private func isPaymentPage(_ current: URL?) -> Bool {
        guard let cur = current, let s = cur.scheme?.lowercased(), s == "http" || s == "https",
              let h = cur.host?.lowercased() else { return false }
        return !isAppHost(h)
    }

    private static func hostIn(_ host: String, _ suffixes: [String]) -> Bool {
        for s in suffixes where host == s || host.hasSuffix("." + s) {
            return true
        }
        return false
    }
}

// ═══════════════════════════════════════════════════════════════
// 네이티브 브리지 문지기 (2026-11-16 적대 리뷰 S2-IOS-1 — 위 머리말)
//   Capacitor 의 WebViewDelegationHandler 대신 "bridge" 메시지 핸들러로 달린다. 메시지를 보낸 프레임이
//   메인 프레임이고 그 출처(securityOrigin 의 스킴·호스트)가 앱 출처일 때만 Capacitor 로 넘긴다.
//   앱 출처 = InstanceConfiguration 의 serverURL(https://taam-app.vercel.app) · localURL(capacitor://localhost —
//   errorPath 화면). Capacitor 플러그인 JS 는 메인 프레임에만 들어가므로(forMainFrameOnly) 앱의 정상 호출은
//   언제나 메인 프레임이다.
//   target 은 weak — Capacitor 원래 핸들러(WebViewDelegationHandler)는 CapacitorBridge 가 쥐고 있고,
//   브리지가 사라질 때 cleanUp() 이 이 문지기도 떼어 낸다.
// ═══════════════════════════════════════════════════════════════
final class TaamBridgeGate: NSObject, WKScriptMessageHandler {
    private weak var target: WebViewDelegationHandler?
    private let allowedOrigins: [(scheme: String, host: String)]

    init(target: WebViewDelegationHandler, config: InstanceConfiguration) {
        self.target = target
        var origins: [(scheme: String, host: String)] = []
        for url in [config.serverURL, config.localURL] {
            if let s = url.scheme?.lowercased(), let h = url.host?.lowercased(), !h.isEmpty {
                origins.append((scheme: s, host: h))
            }
        }
        self.allowedOrigins = origins
        super.init()
    }

    var allowedDescription: String {
        return allowedOrigins.map { $0.scheme + "://" + $0.host }.joined(separator: " · ")
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        let frame = message.frameInfo
        let origin = frame.securityOrigin
        guard TaamBridgeGate.allows(isMainFrame: frame.isMainFrame, scheme: origin.`protocol`, host: origin.host, allowed: allowedOrigins) else {
            CAPLog.print("⚡️  TaamPayNav: 앱 밖 출처의 브리지 호출을 버림 —", origin.`protocol` + "://" + origin.host)
            return
        }
        target?.userContentController(userContentController, didReceive: message)
    }

    /// 순수 판정 — 메인 프레임 + 앱 출처(스킴·호스트, 대소문자 무시)일 때만
    static func allows(isMainFrame: Bool, scheme: String, host: String, allowed: [(scheme: String, host: String)]) -> Bool {
        guard isMainFrame else { return false }
        let s = scheme.lowercased()
        let h = host.lowercased()
        return allowed.contains { $0.scheme == s && $0.host == h }
    }
}

// ═══════════════════════════════════════════════════════════════
// WebView 델리게이트 프록시 (2026-11-16 적대 리뷰 3차 S2-IOS-R2-1 — 위 머리말)
//   Capacitor 의 WebViewDelegationHandler 대신 navigationDelegate · uiDelegate 로 달린다. 직접 다루는 것은 여섯뿐:
//     · didCommit — 결제 흐름 표시를 끈다(앱 화면) · Capacitor 가 구현하면 그대로 부른다
//     · didFailProvisionalNavigation · didFail — 취소 오류 무시 · 결제 페이지 오류 화면(error.html?pay=1) · 나머지는 Capacitor 그대로
//     · requestMediaCapturePermissionFor · requestDeviceOrientationAndMotionPermissionFor — 앱 밖 출처는 거절 · 나머지는 Capacitor 그대로
//     · runJavaScriptTextInputPanelWithPrompt — CapacitorCookies 프롬프트는 버림 · 나머지(평범한 prompt 대화상자)는 Capacitor 그대로
//   그 밖의 델리게이트 메서드(정책 결정 · 시작 · 완료 · 인증 · 프로세스 종료 · 알림창 · 확인창 …)는 전부 forwardingTarget 으로
//   Capacitor 핸들러에 그대로 간다. WebKit 은 델리게이트를 달 때 responds(to:) 로 무엇을 부를지 정하므로, Capacitor 핸들러가 하는
//   것은 이 프록시도 한다고 답한다. 시그니처는 Capacitor 8.6.2 WebViewDelegationHandler 와 같은 글자다.
//   target · plugin 은 weak — 핸들러는 CapacitorBridge 가, 프록시는 플러그인이 쥔다.
//   프로토콜 채택은 확장(extension)에 둔다 — WebKit 델리게이트 프로토콜은 @MainActor 라 클래스 선언에서 채택하면 클래스 전체가
//   메인 액터로 추론되고(SE-0316), NSObject 의 responds(to:) · forwardingTarget(for:) 재정의와 격리가 어긋난다.
// ═══════════════════════════════════════════════════════════════
final class TaamWebViewProxy: NSObject {
    private weak var target: WebViewDelegationHandler?
    private weak var plugin: TaamPayNavPlugin?

    init(target: WebViewDelegationHandler, plugin: TaamPayNavPlugin) {
        self.target = target
        self.plugin = plugin
        super.init()
    }

    override func responds(to aSelector: Selector!) -> Bool {
        if super.responds(to: aSelector) { return true }
        return target?.responds(to: aSelector) ?? false
    }

    override func forwardingTarget(for aSelector: Selector!) -> Any? {
        if let t = target, t.responds(to: aSelector) { return t }
        return super.forwardingTarget(for: aSelector)
    }
}

// MARK: - WKNavigationDelegate — 셋만 직접 · 나머지는 forwardingTarget

extension TaamWebViewProxy: WKNavigationDelegate {

    // The force unwrap is part of the protocol declaration, so we should keep it.
    // swiftlint:disable:next implicitly_unwrapped_optional
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        plugin?.noteCommitted(webView.url)
        let d: WKNavigationDelegate? = target
        d?.webView?(webView, didCommit: navigation)
    }

    // swiftlint:disable:next implicitly_unwrapped_optional
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if plugin?.handleNavigationFailure(webView, error: error) == true { return }
        target?.webView(webView, didFailProvisionalNavigation: navigation, withError: error)
    }

    // swiftlint:disable:next implicitly_unwrapped_optional
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if plugin?.handleNavigationFailure(webView, error: error) == true { return }
        target?.webView(webView, didFail: navigation, withError: error)
    }
}

// MARK: - WKUIDelegate — 권한 둘 · CapacitorCookies 프롬프트만 직접 · 알림창 등은 forwardingTarget

extension TaamWebViewProxy: WKUIDelegate {

    /// CapacitorCookies.get · set 프롬프트는 어느 출처든 버린다(머리말 · S2R3-IOS-2) — 평범한 prompt() 는 Capacitor 그대로(대화상자)
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        if TaamPayNavPlugin.isCookieBridgePrompt(prompt) {
            CAPLog.print("⚡️  TaamPayNav: CapacitorCookies 프롬프트를 버림 —", frame.securityOrigin.`protocol` + "://" + frame.securityOrigin.host)
            completionHandler(nil)
            return
        }
        guard let t = target else {
            completionHandler(nil)
            return
        }
        t.webView(webView, runJavaScriptTextInputPanelWithPrompt: prompt, defaultText: defaultText, initiatedByFrame: frame, completionHandler: completionHandler)
    }

    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        guard let p = plugin, p.trustsOrigin(scheme: origin.`protocol`, host: origin.host), let t = target else {
            CAPLog.print("⚡️  TaamPayNav: 앱 밖 출처의 카메라·마이크 요청을 거절 —", origin.`protocol` + "://" + origin.host)
            decisionHandler(.deny)
            return
        }
        t.webView(webView, requestMediaCapturePermissionFor: origin, initiatedByFrame: frame, type: type, decisionHandler: decisionHandler)
    }

    func webView(_ webView: WKWebView,
                 requestDeviceOrientationAndMotionPermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        guard let p = plugin, p.trustsOrigin(scheme: origin.`protocol`, host: origin.host), let t = target else {
            decisionHandler(.deny)
            return
        }
        t.webView(webView, requestDeviceOrientationAndMotionPermissionFor: origin, initiatedByFrame: frame, decisionHandler: decisionHandler)
    }
}
