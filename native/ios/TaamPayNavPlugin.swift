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

    /// Capacitor iOS 의 메시지 핸들러 이름 — WebViewDelegationHandler 의 handlerName("bridge", private) 과 같은 글자
    static let bridgeHandlerName = "bridge"

    override public func load() {
        installBridgeGate()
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
        let currentURL: URL? = bridge?.webView?.url
        let inPayment = isPaymentPage(currentURL)

        if scheme == "http" || scheme == "https" {
            // 새 창·iframe 은 기본 정책에 맡긴다 (iframe 은 원래 허용된다)
            guard let frame = navigationAction.targetFrame, frame.isMainFrame else { return nil }
            guard let host = url.host?.lowercased() else { return nil }
            if isAppHost(host) { return nil }                                     // successUrl 포함 — 기본 정책이 앱 안에서 연다
            if TaamPayNavPlugin.hostIn(host, TaamPayNavPlugin.storeHosts) { return nil }
            if TaamPayNavPlugin.hostIn(host, TaamPayNavPlugin.payStartHosts) { return NSNumber(value: false) }   // 토스 결제창
            if inPayment { return NSNumber(value: false) }                        // 카카오페이·카드사 등 — 앱 안
            return nil                                                            // 앱 화면의 외부 링크 — 종전대로 Safari
        }
        if TaamPayNavPlugin.passSchemes.contains(scheme) { return nil }

        let storeURL = TaamPayNavPlugin.appStoreURLs[scheme]
        if !inPayment && storeURL == nil { return nil }                           // 앱 화면의 tel: · mailto: 등 — 기본 정책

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
