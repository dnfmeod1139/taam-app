#!/usr/bin/env python3
# iOS 네이티브 브리지 문지기(TaamBridgeGate) 회귀 — 2026-11-16 적대 리뷰 S2-IOS-1
#   여기엔 Swift 컴파일러가 없다(macOS 전용 · Codemagic 의 IPA 확인이 실제 빌드를 본다). 그래서
#   ① 소스 모양: load() 가 문지기를 세우고 · "bridge" 핸들러를 지운 뒤 문지기를 달고 · 문지기는 판정을 통과한
#      메시지만 Capacitor(WebViewDelegationHandler)로 넘기는지
#   ② 판정 규칙: allows() 를 그대로 옮긴 판정을 실제 출처 모양에 돌린다(메인 프레임 + 앱 출처만)
#   Swift 구문 자체는 tree-sitter-swift 로 따로 본다(스크래치 — 저장소엔 npm 의존성을 두지 않는다).
# 사용: python3 native/test/ios_gate_check.py <TaamPayNavPlugin.swift>
import re
import sys

src = open(sys.argv[1], encoding='utf-8').read()
fails = 0


def ok(name, c):
    global fails
    print(('✅ ' if c else '❌ ') + name)
    if not c:
        fails += 1


def body(sig):
    """sig 로 시작하는 선언의 { … } 본문 (중괄호 짝 맞춤 · 문자열 안 중괄호는 이 파일에 없다)"""
    i = src.find(sig)
    if i < 0:
        return None
    j = src.find('{', i)
    depth = 0
    for k in range(j, len(src)):
        if src[k] == '{':
            depth += 1
        elif src[k] == '}':
            depth -= 1
            if depth == 0:
                return src[j + 1:k]
    return None


load = body('override public func load()')
ok('load() 가 문지기를 세운다', load is not None and 'installBridgeGate()' in load)
ok('핸들러 이름 = "bridge" (Capacitor WebViewDelegationHandler.handlerName)', re.search(r'static let bridgeHandlerName\s*=\s*"bridge"', src) is not None)
inst = body('private func installBridgeGate()') or ''
i_rm = inst.find('removeScriptMessageHandler(forName: TaamPayNavPlugin.bridgeHandlerName)')
i_add = inst.find('controller.add(gate, name: TaamPayNavPlugin.bridgeHandlerName)')
ok('Capacitor 핸들러를 지운 뒤 문지기를 단다(같은 이름 add 는 예외)', 0 <= i_rm < i_add)
ok('문지기의 대상 = CapacitorBridge.webViewDelegationHandler · 같은 contentController',
   'capBridge.webViewDelegationHandler' in inst and 'handler.contentController' in inst and 'TaamBridgeGate(target: handler, config: capBridge.config)' in inst)
ok('브리지를 못 찾으면 아무것도 바꾸지 않는다(앱 화면 네이티브 기능 유지)', re.search(r'guard let capBridge = bridge as\? CapacitorBridge else \{[^}]*return\s*\}', inst) is not None)
ok('문지기 = NSObject + WKScriptMessageHandler', re.search(r'final class TaamBridgeGate:\s*NSObject,\s*WKScriptMessageHandler', src) is not None)
init = body('init(target: WebViewDelegationHandler, config: InstanceConfiguration)') or ''
ok('앱 출처 = serverURL · localURL 의 스킴+호스트', 'config.serverURL, config.localURL' in init and 'url.scheme?.lowercased()' in init and 'url.host?.lowercased()' in init)
ok('대상은 weak(Capacitor 가 쥔 핸들러 · 순환 참조 없음)', 'private weak var target: WebViewDelegationHandler?' in src)
recv = body('func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage)') or ''
g = recv.find('guard TaamBridgeGate.allows(isMainFrame: frame.isMainFrame, scheme: origin.`protocol`, host: origin.host, allowed: allowedOrigins) else {')
t = recv.find('target?.userContentController(userContentController, didReceive: message)')
ok('메시지마다 판정을 먼저 — 통과한 것만 Capacitor 로', 0 <= g < t and recv.count('target?.userContentController(') == 1 and 'frame = message.frameInfo' in recv and 'origin = frame.securityOrigin' in recv)
allows = body('static func allows(isMainFrame: Bool, scheme: String, host: String, allowed: [(scheme: String, host: String)]) -> Bool') or ''
ok('판정: 메인 프레임이 아니면 거절 · 스킴·호스트 소문자 비교', 'guard isMainFrame else { return false }' in allows and 'allowed.contains { $0.scheme == s && $0.host == h }' in allows
   and 'scheme.lowercased()' in allows and 'host.lowercased()' in allows)
ok('Swift 키워드 protocol 은 백틱(`protocol`)으로', '.protocol' not in src.replace('.`protocol`', ''))
# 2026-11-20 적대 리뷰 4차 S2R3-IOS-2 — 문지기는 "bridge" 메시지 핸들러만 막는다. Capacitor 의 두 번째 통로 prompt()(CapacitorCookies.get · set —
#   대화상자 없이 앱 호스트 쿠키를 읽고 아무 도메인에 HttpOnly 쿠키까지 쓰고, action 이 없으면 as! String 으로 앱이 죽는다)는 uiDelegate 가 받는다.
ui = src[src.find('extension TaamWebViewProxy: WKUIDelegate'):]
pr = ''
i = ui.find('runJavaScriptTextInputPanelWithPrompt prompt: String')
if i >= 0:
    j = ui.find('{', i); d = 0
    for k in range(j, len(ui)):
        d += (ui[k] == '{') - (ui[k] == '}')
        if d == 0:
            pr = ui[j + 1:k]; break
ok('두 번째 통로(prompt): 프록시가 CapacitorCookies 프롬프트를 어느 출처든 버린다(completionHandler(nil)) · 평범한 prompt 는 Capacitor 로',
   0 <= pr.find('TaamPayNavPlugin.isCookieBridgePrompt(prompt)') < pr.find('completionHandler(nil)') < pr.find('t.webView(webView, runJavaScriptTextInputPanelWithPrompt: prompt'))
icb = body('static func isCookieBridgePrompt(_ prompt: String) -> Bool') or ''
ok('두 번째 통로(prompt): 판정 = JSON 객체 · type 문자열 · "CapacitorCookies." 로 시작', 'type.hasPrefix("CapacitorCookies.")' in icb and 'as? [String: Any]' in icb)


# ② 판정 규칙 — allows() 와 같은 식을 실제 출처 모양에 (server.url · iosScheme https → capacitor://localhost)
def py_allows(main, scheme, host, allowed):
    if not main:
        return False
    return (scheme.lower(), host.lower()) in allowed


A = {('https', 'taam-app.vercel.app'), ('capacitor', 'localhost')}
cases = [
    ('앱 화면(메인 프레임)', True, 'https', 'taam-app.vercel.app', True),
    ('대문자 호스트', True, 'HTTPS', 'TAAM-APP.VERCEL.APP', True),
    ('오류 화면 capacitor://localhost', True, 'capacitor', 'localhost', True),
    ('카카오 결제 페이지', True, 'https', 'online-pay.kakao.com', False),
    ('토스 결제창', True, 'https', 'pay.tosspayments.com', False),
    ('결제 페이지에서 이어진 아무 사이트', True, 'https', 'attacker.example', False),
    ('앱 화면 안 iframe', False, 'https', 'taam-app.vercel.app', False),
    ('http 앱 호스트(스킴 다름)', True, 'http', 'taam-app.vercel.app', False),
    ('https://localhost(스킴 다름)', True, 'https', 'localhost', False),
    ('앱 호스트 흉내(taam-app.vercel.app.evil)', True, 'https', 'taam-app.vercel.app.evil', False),
]
for name, main, s, h, want in cases:
    ok('판정 %s → %s' % (name, '넘김' if want else '버림'), py_allows(main, s, h, A) == want)
print('──────── 실패 %d' % fails)
sys.exit(1 if fails else 0)
