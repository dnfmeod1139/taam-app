#!/usr/bin/env python3
# iOS 결제 내비게이션 회귀 — 2026-11-16 적대 리뷰 3차 S2-IOS-R2-1
#   iOS 1.04 에서 결제 페이지(카카오·카드사·토스 콜백)가 실패하면 Capacitor 가 무엇이든 error.html 로 바꾸고, 그 화면의
#   「이전 화면으로」(history.back)는 정책 결정 때 WKWebView.url 이 error.html 이라 「앱 화면」으로 보여 결제 페이지를 Safari
#   (로그인 안 됨)로 던졌다. 결제 앱으로 가는 3xx 를 플러그인이 취소하면 WebKit 이 102 로 알려 같은 일이 결제 앱을 열 때마다 났다.
#   여기엔 Swift 컴파일러가 없다(macOS 전용 · Codemagic IPA 확인이 실제 빌드를 본다). 그래서
#   ① 소스 모양 — 프록시 설치 · 위임 · 결제 흐름 표시 · 실패 다루기 · 웹 권한 · error.html 결제 안내
#   ② Swift 판단을 한 줄씩 옮긴 포트 + Capacitor 8.6.2 기본 정책 + WebKit 의 「JS 뒤로 = 정책 결정 때 WKWebView.url 은 아직
#      지금 화면」 모양으로 사슬을 돌린다 — Safari 로 빠지는 줄이 하나도 없어야 한다.
#   상수(토스·스토어·통과 스킴·결제 앱 스킴·권한 호스트)는 Swift 소스에서 읽는다 — 포트와 소스가 갈라지지 않게.
# 사용: python3 native/test/ios_nav_check.py <TaamPayNavPlugin.swift> <www/error.html>
import re
import sys
from urllib.parse import urlsplit

src = open(sys.argv[1], encoding='utf-8').read()
err = open(sys.argv[2], encoding='utf-8').read()
fails = 0


def ok(name, c):
    global fails
    print(('✅ ' if c else '❌ ') + name)
    if not c:
        fails += 1


def body(sig, text=None):
    text = src if text is None else text
    i = text.find(sig)
    if i < 0:
        return None
    j = text.find('{', i)
    depth = 0
    for k in range(j, len(text)):
        if text[k] == '{':
            depth += 1
        elif text[k] == '}':
            depth -= 1
            if depth == 0:
                return text[j + 1:k]
    return None


def nocomment(t):
    return '\n'.join(l.split('//')[0] for l in t.split('\n'))


# ── ① 소스 모양 ──
load = body('override public func load()') or ''
ok('load() 가 브리지 문지기와 WebView 프록시를 세운다', 'installBridgeGate()' in load and 'installWebViewProxy()' in load)
inst = body('private func installWebViewProxy()') or ''
ok('프록시 설치: Capacitor 핸들러일 때만(다른 델리게이트면 손대지 않음)', 'webView.navigationDelegate === handler, webView.uiDelegate === handler' in inst
   and 'handler = capBridge.webViewDelegationHandler' in inst)
ok('프록시 설치: navigationDelegate · uiDelegate 둘 다 · 플러그인이 강하게 쥔다(WebKit 은 weak)', 'webView.navigationDelegate = proxy' in inst
   and 'webView.uiDelegate = proxy' in inst and 'webViewProxy = proxy' in inst and re.search(r'private var webViewProxy: TaamWebViewProxy\?', src))
ok('프록시: NSObject · 대상·플러그인 weak', re.search(r'final class TaamWebViewProxy: NSObject \{', src)
   and 'private weak var target: WebViewDelegationHandler?' in src and 'private weak var plugin: TaamPayNavPlugin?' in src)
ok('프록시: 프로토콜 채택은 확장(메인 액터 추론이 NSObject 재정의와 어긋나지 않게)', 'extension TaamWebViewProxy: WKNavigationDelegate {' in src
   and 'extension TaamWebViewProxy: WKUIDelegate {' in src)
resp = body('override func responds(to aSelector: Selector!) -> Bool') or ''
fwd = body('override func forwardingTarget(for aSelector: Selector!) -> Any?') or ''
ok('프록시: 직접 안 하는 메서드는 전부 Capacitor 로(responds · forwardingTarget)', 'super.responds(to: aSelector)' in resp and 'target?.responds(to: aSelector)' in resp
   and 't.responds(to: aSelector) { return t }' in fwd)
px = src[src.find('extension TaamWebViewProxy: WKNavigationDelegate'):]
dc = body('func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!)', px) or ''
ok('didCommit: 결제 흐름 표시를 갱신하고 Capacitor 가 구현하면 그대로', 'plugin?.noteCommitted(webView.url)' in dc and 'd?.webView?(webView, didCommit: navigation)' in dc)
for name, sig, call in (('didFailProvisionalNavigation', 'func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error)',
                         'target?.webView(webView, didFailProvisionalNavigation: navigation, withError: error)'),
                        ('didFail', 'func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error)',
                         'target?.webView(webView, didFail: navigation, withError: error)')):
    b = body(sig, px) or ''
    i, j = b.find('plugin?.handleNavigationFailure(webView, error: error) == true { return }'), b.find(call)
    ok('%s: 플러그인이 먼저 — 다룬 것만 Capacitor(errorPath)를 건너뛴다' % name, 0 <= i < j)
med = body('requestMediaCapturePermissionFor origin: WKSecurityOrigin', px) or ''
ok('카메라·마이크: 앱 밖 출처 = .deny · 앱 출처 = Capacitor 그대로', 'p.trustsOrigin(scheme: origin.`protocol`, host: origin.host)' in med
   and 'decisionHandler(.deny)' in med and 't.webView(webView, requestMediaCapturePermissionFor: origin' in med)
ori = body('requestDeviceOrientationAndMotionPermissionFor origin: WKSecurityOrigin', px) or ''
ok('기기 방향·움직임: 앱 밖 출처 = .deny', 'decisionHandler(.deny)' in ori and 'p.trustsOrigin(' in ori)
sol = body('@objc override public func shouldOverrideLoad(_ navigationAction: WKNavigationAction) -> NSNumber?') or ''
ok('정책: 앱 주소(오류 화면 capacitor://localhost 포함)는 맨 먼저 기본 정책', 0 <= sol.find('if isAppURL(url) { return nil }') < sol.find('let currentURL'))
ok('정책: 결제 중 = 결제 페이지 · 또는 결제 흐름 표시 + 앱 화면 아님', 'let inPayment = isPaymentPage(currentURL) || (inPayFlow && !isAppPage(currentURL))' in sol)
ok('정책: 토스 · 결제 중 이동을 앱 안에 둘 때 결제 흐름 표시를 켠다', nocomment(sol).count('inPayFlow = true') == 2)
nc = body('func noteCommitted(_ url: URL?)') or ''
ok('정책: 앱 화면 iframe 의 결제 앱 스킴은 열지 않는다(결제 중이면 연다)', 0 <= sol.find('if !inPayment && storeURL == nil { return nil }')
   < sol.find('if !inPayment, let frame = navigationAction.targetFrame, !frame.isMainFrame { return nil }') < sol.find('UIApplication.shared.open'))
ok('결제 흐름 표시는 앱 화면(server.url 호스트) 커밋에서만 끈다', 'if isAppPage(url) { inPayFlow = false }' in nc)
iap = body('private func isAppPage(_ url: URL?) -> Bool') or ''
ok('앱 화면 = http(s) · server.url 호스트(오류 화면 localhost 는 아님)', 'bridge?.config.serverURL.host?.lowercased()' in iap and 'localURL' not in iap)
hf = body('func handleNavigationFailure(_ webView: WKWebView, error: Error) -> Bool') or ''
ok('실패: 취소(-999 · WebKit 102)는 오류 화면 없이 끝', 0 <= hf.find('isCancelLike(domain: ns.domain, code: ns.code)') < hf.find('failingURL(of: ns)'))
ok('실패: 결제 페이지면 error.html?pay=1 · 아니면 Capacitor 그대로', 'comps?.query = "pay=1"' in hf and 'guard payFailure, let errorURL = bridge?.config.errorPathURL else { return false }' in hf
   and 'webView.load(URLRequest(url: comps?.url ?? errorURL))' in hf and 'inPayFlow = true' in hf)
icl = body('static func isCancelLike(domain: String, code: Int) -> Bool') or ''
ok('취소 판정: NSURLErrorCancelled · WebKitErrorDomain 102', 'domain == NSURLErrorDomain && code == NSURLErrorCancelled' in icl and 'domain == "WebKitErrorDomain" && code == 102' in icl)
ok('error.html: ?pay=1 이면 「이전 화면으로 · 결제 계속」이 첫 버튼(ES5)', re.search(r"/\[\?&\]pay=1\(&\|\$\)/\.test\(location\.search", err)
   and 'rt.parentNode.insertBefore(bk, rt)' in err and "rt.className = 'g'" in err and '=>' not in err and 'let ' not in err.split('<script>')[1])


# ── ② 포트 ──
def arr(name):
    m = re.search(r'static let %s: \[String\] = \[([^\]]*)\]' % name, src)
    return re.findall(r'"([^"]+)"', m.group(1)) if m else []


PAY_START, STORE, PERM = arr('payStartHosts'), arr('storeHosts'), arr('permissionHosts')
PASS = re.findall(r'"([^"]+)"', re.search(r'static let passSchemes: Set<String> = \[([^\]]*)\]', src).group(1))
STORE_URLS = set(re.findall(r'"([a-z0-9.+-]+)": "https://apps\.apple\.com', src))
ok('포트 상수: 토스 · 스토어 · 통과 스킴 · 결제 앱 스킴 · 권한 호스트를 소스에서 읽었다', PAY_START and STORE and PASS and 'kakaotalk' in STORE_URLS and PERM == ['tosspayments.com'])
# 포트의 갈래 셋은 소스에 그 줄이 있을 때만 켠다 — 옛 판(2a90b83)에 돌리면 사슬이 Safari 로 빠지는 것을 그대로 보인다
HAS_APPURL = 'if isAppURL(url) { return nil }' in sol
HAS_FLOW = '(inPayFlow && !isAppPage(currentURL))' in sol
HAS_FAILURE = 'plugin?.handleNavigationFailure(webView, error: error) == true { return }' in src
HAS_FRAME = 'if !inPayment, let frame = navigationAction.targetFrame, !frame.isMainFrame { return nil }' in sol
SERVER, LOCAL = 'https://taam-app.vercel.app', 'capacitor://localhost'
ERROR = LOCAL + '/error.html'


def sh(u):
    p = urlsplit(u)
    return (p.scheme or '').lower(), (p.hostname or '').lower()


def host_in(h, suf):
    return any(h == s or h.endswith('.' + s) for s in suf)


class Plugin:
    def __init__(self):
        self.flow, self.last, self.opened = False, None, []

    def is_app_url(self, u):
        return sh(u) in (sh(SERVER), sh(LOCAL))

    def is_app_page(self, u):
        s, h = sh(u) if u else ('', '')
        return s in ('http', 'https') and h == sh(SERVER)[1]

    def is_app_host(self, h):
        return h in (sh(SERVER)[1], sh(LOCAL)[1])

    def is_payment_page(self, u):
        if not u:
            return False
        s, h = sh(u)
        return s in ('http', 'https') and bool(h) and not self.is_app_host(h)

    def should_override(self, url, current, main=True):
        s, h = sh(url)
        if HAS_APPURL and self.is_app_url(url):
            return None
        in_pay = self.is_payment_page(current) or (HAS_FLOW and self.flow and not self.is_app_page(current))
        if s in ('http', 'https'):
            if not main:
                return None
            if self.is_app_host(h) or host_in(h, STORE):
                return None
            if host_in(h, PAY_START):
                self.flow = True
                return False
            if in_pay:
                self.flow = True
                return False
            return None
        if s in PASS:
            return None
        if not in_pay and s not in STORE_URLS:
            return None
        if HAS_FRAME and not in_pay and not main:
            return None
        self.opened.append(url)
        return True

    def note_commit(self, u):
        self.last = u
        if self.is_app_page(u):
            self.flow = False

    def failure(self, domain, code, failing):
        if not HAS_FAILURE:
            return None   # 옛 판 — Capacitor 가 무엇이든 errorPath
        if (domain == 'NSURLErrorDomain' and code == -999) or (domain == 'WebKitErrorDomain' and code == 102):
            return 'SWALLOW'
        pay = self.is_payment_page(failing) if failing else (self.is_payment_page(self.last) or self.flow)
        if not pay:
            return None
        self.flow = True
        return ERROR + '?pay=1'

    def trusts(self, scheme, host):
        if not host:
            return False
        if (scheme.lower(), host.lower()) in (sh(SERVER), sh(LOCAL)):
            return True
        return scheme.lower() in ('https', 'http') and host_in(host.lower(), PERM)


def capacitor(url, current, plugin, main=True):
    """WebViewDelegationHandler.decidePolicyFor (8.6.2) — 플러그인 먼저, allowNavigation(*.tosspayments.com), 앱 주소, 그 밖 최상위 = Safari"""
    o = plugin.should_override(url, current, main)
    if o is True:
        return 'APP(open)+cancel'
    if o is False:
        return 'IN-APP'
    s, h = sh(url)
    if h and host_in(h, ['tosspayments.com']):
        return 'IN-APP'
    if (url.startswith(SERVER) or url.startswith(LOCAL)) or not main:
        return 'IN-APP'
    return 'SAFARI'


class Web:
    """WKWebView — 커밋된 주소 · JS 뒤로(정책 결정 때 WKWebView.url = 지금 화면 · 웹 프로세스 goToItem)"""
    def __init__(self, p):
        self.p, self.hist, self.cur, self.log = p, [], None, []

    def go(self, url, api=False):
        # webView.load(…)(API) 이면 정책 결정 때 WKWebView.url = 그 주소(pendingAPIRequest) · 페이지 이동이면 지금 화면
        d = capacitor(url, url if api else self.cur, self.p)
        self.log.append((url, d))
        if d == 'IN-APP':
            self.commit(url)
        return d

    def commit(self, url):
        self.hist.append(url)
        self.cur = url
        self.p.note_commit(url)

    def fail(self, domain, code, failing):
        r = self.p.failure(domain, code, failing)
        if r is None:
            return self.go(ERROR, api=True)   # Capacitor: webView.load(errorPathURL)
        if r == 'SWALLOW':
            return 'STAY'
        return self.go(r, api=True)

    def back(self):
        tgt = self.hist[-2]
        d = capacitor(tgt, self.cur, self.p)   # 정책 결정 때 WKWebView.url 은 아직 지금 화면(오류 화면)
        if d == 'IN-APP':
            self.hist.pop()
            self.cur = tgt
            self.p.note_commit(tgt)
        return d


APP = SERVER + '/'
TOSS = 'https://pay.tosspayments.com/v2/checkout?x=1'
KAKAO = 'https://online-pay.kakao.com/mockup/v1/T123/mInfo'
CB = 'https://api.tosspayments.com/v1/kakaopay/return?x=1'
CARD = 'https://mpi.hyundaicard.com/x'
OK = SERVER + '/?toss_pay=success&paymentKey=k&orderId=taamtkt_1&amount=100'
MAPS = 'https://www.google.com/maps/search/?api=1&query=x'

# 사슬 1 — 카카오페이: 카카오톡에서 돌아온 뒤 토스 콜백이 끊김(-1005) → 결제 안내 오류 화면 → 이전 화면으로
p = Plugin(); w = Web(p); w.commit(APP)
ok('사슬1 앱→토스 앱 안 · 토스→카카오 앱 안', w.go(TOSS) == 'IN-APP' and w.go(KAKAO) == 'IN-APP')
ok('사슬1 카카오→intent 대신 kakaotalk:// = 앱 실행', capacitor('kakaotalk://kakaopay/pg?x=1', w.cur, p) == 'APP(open)+cancel')
r = w.fail('NSURLErrorDomain', -1005, CB)
ok('사슬1 토스 콜백 -1005 → error.html?pay=1(앱 안 · Safari 아님)', r == 'IN-APP' and w.cur == ERROR + '?pay=1')
ok('사슬1 오류 화면에서 「이전 화면으로」 → 카카오 페이지 앱 안(종전: SAFARI)', w.back() == 'IN-APP' and w.cur == KAKAO)
ok('사슬1 카카오→토스 콜백 → successUrl 앱 안 · 앱 화면 커밋에서 결제 흐름 끝', w.go(CB) == 'IN-APP' and w.go(OK) == 'IN-APP' and not p.flow)
ok('사슬1 돌아온 앱 화면의 외부 링크(지도) = 종전대로 Safari', w.go(MAPS) == 'SAFARI')

# 사슬 2 — 카드사: 3xx → ispmobile:// 를 플러그인이 열고 취소 → WebKit 102 → 오류 화면 없음
p = Plugin(); w = Web(p); w.commit(APP); w.go(TOSS); w.go(CARD)
ok('사슬2 카드사 3xx → ispmobile:// = 앱 실행 + 취소', capacitor('ispmobile://TID=1', w.cur, p) == 'APP(open)+cancel')
ok('사슬2 그 취소(WebKit 102) = 오류 화면 안 띄움 · 카드사 페이지 그대로', w.fail('WebKitErrorDomain', 102, 'https://mpi.hyundaicard.com/redirect') == 'STAY' and w.cur == CARD)
ok('사슬2 다른 이동이 앞선 취소(-999) = 오류 화면 안 띄움', w.fail('NSURLErrorDomain', -999, CARD) == 'STAY')
r = w.fail('NSURLErrorDomain', -1001, None)   # 실패 주소 모름 — 마지막 커밋이 결제 페이지
ok('사슬2 주소 모르는 실패 · 결제 페이지 위 → error.html?pay=1 → 뒤로 카드사 앱 안', r == 'IN-APP' and w.back() == 'IN-APP' and w.cur == CARD)

# 사슬 3 — successUrl(앱) 자체가 끊김 → Capacitor 의 error.html(결제 안내 아님) → 뒤로도 결제 흐름 표시 덕에 앱 안
p = Plugin(); w = Web(p); w.commit(APP); w.go(TOSS); w.go(KAKAO)
r = w.fail('NSURLErrorDomain', -1005, OK)
ok('사슬3 successUrl(앱 주소) 실패 = Capacitor 그대로 error.html', r == 'IN-APP' and w.cur == ERROR)
ok('사슬3 그 화면에서 뒤로 → 카카오 앱 안(종전: SAFARI)', w.back() == 'IN-APP')

# 사슬 4 — 앱 화면의 실패는 종전 그대로
p = Plugin(); w = Web(p); w.commit(APP)
ok('사슬4 앱 화면 실패 = Capacitor error.html · 결제 흐름 표시 없음', w.fail('NSURLErrorDomain', -1009, SERVER + '/x') == 'IN-APP' and w.cur == ERROR and not p.flow)
w.commit(APP)
ok('사슬4 앱 화면의 -999(겹친 이동) = 오류 화면 안 띄움', w.fail('NSURLErrorDomain', -999, SERVER + '/y') == 'STAY')

# 결제 흐름 표시가 남아도 앱 화면 링크는 갇히지 않는다(커밋을 못 본 경우)
p = Plugin(); p.flow = True
ok('표시 잔존 · 앱 화면의 지도 = Safari · tel: = 기본', capacitor(MAPS, APP, p) == 'SAFARI' and p.should_override('tel:0212345678', APP) is None)
ok('표시 잔존 · 오류 화면 로드 = 앱 주소(밖으로 열지 않는다)', capacitor(ERROR + '?pay=1', KAKAO, p) == 'IN-APP' and p.opened == [])
p = Plugin()
ok('앱 화면(표시 없음)의 외부 링크 = Safari · 결제 앱 스킴 = 앱', capacitor(MAPS, APP, p) == 'SAFARI' and capacitor('kakaotalk://x', APP, p) == 'APP(open)+cancel')
ok('앱 화면 iframe(유튜브·지도)의 결제 앱 스킴 = 열지 않음(1.03 과 같다) · 결제 페이지 iframe = 연다', p.should_override('kakaotalk://x', APP, main=False) is None
   and p.should_override('ispmobile://TID=1', KAKAO, main=False) is True)

# 웹 권한
p = Plugin()
ok('권한: 앱 출처 · 오류 화면 · 토스 = Capacitor 그대로', p.trusts('https', 'taam-app.vercel.app') and p.trusts('capacitor', 'localhost') and p.trusts('https', 'pay.tosspayments.com'))
ok('권한: 카카오 · 카드사 · 아무 사이트 · 흉내 · 빈 호스트 = 거절', not p.trusts('https', 'online-pay.kakao.com') and not p.trusts('https', 'promo.example')
   and not p.trusts('https', 'taam-app.vercel.app.evil') and not p.trusts('https', '') and not p.trusts('http', 'localhost'))
print('──────── 실패 %d' % fails)
sys.exit(1 if fails else 0)
