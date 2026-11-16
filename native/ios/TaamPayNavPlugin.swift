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
