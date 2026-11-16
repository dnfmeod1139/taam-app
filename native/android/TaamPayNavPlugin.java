package com.playtaam.app;

// ═══════════════════════════════════════════════════════════════
// TAAM 결제 내비게이션 (Android) — 결제가 처음부터 끝까지 앱 안에서 돈다
//
// 무슨 일이 있었나 (2026-11-16 운영 보고)
//   예치금이 모자라 카드로 넘어가면 토스 결제창은 앱 안(WebView)에서 뜬다
//   (capacitor.config.json allowNavigation = *.tosspayments.com).
//   그런데 거기서 카카오페이를 누르면 카카오 결제 페이지(kakao.com)는
//   allowNavigation 밖이라 Capacitor 가 **크롬으로 던진다**(Bridge.launchIntent →
//   ACTION_VIEW). 결제는 크롬에서 이어지고 카카오톡 → 크롬 → successUrl 로 끝난다.
//     ① 대부분 회원은 카카오톡 뒤 「우리 앱」으로 돌아온다 → 앱은 토스 페이지에
//        멈춰 있고 결제는 크롬에 있다 → 승인이 안 되고 좌석 홀드만 풀린다.
//     ② 크롬으로 돌아가면 successUrl 이 크롬에서 열린다 → 크롬은 로그인이 안 돼
//        승인이 「로그인이 필요합니다」로 막힌다(크롬에서 로그인하면 단일 기기
//        규칙 때문에 앱이 쫓겨난다).
//
// 무엇을 하나 (Capacitor 의 Plugin.shouldOverrideLoad — launchIntent 가 기본 정책보다 먼저 묻는다)
//   1) http(s)
//      · 앱 자신(taam-app.vercel.app · 오류 화면 localhost) → 기본 정책(앱 안)
//      · 토스 결제창(…tosspayments.com · …toss.im) → 앱 안
//      · 지금 화면이 「앱이 아닌 페이지」(= 결제 진행 중: 토스·카카오페이·카드사…) → 앱 안
//        카카오페이·네이버페이·페이코·카드사 도메인을 목록으로 쫓지 않는다 —
//        토스 결제창에서 출발한 이동은 전부 앱 안에 머문다.
//      · Play 스토어 주소 → 기본 정책(스토어 앱)
//      · 그 밖(앱 화면에서 누른 외부 링크) → 기본 정책 그대로(크롬) — 종전과 같다
//   2) intent:// — Intent.parseUri 로 풀어 결제 앱을 직접 띄운다. 크롬(ExternalNavigationHandler
//      .sanitizeQueryIntentActivitiesIntent)과 똑같이 정리한다: 실행 플래그는 크롬 허용 목록만 ·
//      BROWSABLE 추가 · component 비움 · **selector 없앰**(crbug.com/1254422). 데이터가 content: ·
//      file: · javascript: · 브라우저 내부 스킴이면 띄우지 않는다(크롬과 같다).
//      앱이 없으면 browser_fallback_url(결제 중이면 앱 안 · 앱 화면에서 온 것은 크롬 — 머리말 9) → 없으면 Play 스토어(package=).
//      ⚠ Capacitor 기본은 intent:// 를 ACTION_VIEW 로 던져 ActivityNotFound 로 끝났다.
//      ⚠ 2026-11-16 적대 리뷰(S2-AND-R1): 첫 판은 selector 를 남기고 위험한 실행 플래그도 남겼다 —
//        selector 가 있으면 안드로이드는 대상을 selector 로만 고르고 본 인텐트(action·data·extras)는
//        대상의 intent-filter 와 대조하지 않는다. 결제 페이지(또는 거기서 이어진 페이지)의 스크립트가
//        TAAM 을 통해 다른 앱의 BROWSABLE 화면에 그 앱이 받지 않을 데이터를 보낼 수 있었다.
//   3) 그 밖의 앱 스킴(kakaotalk:// · ispmobile:// · market:// …)
//      결제 중이거나 알려진 결제 앱 스킴이면 ACTION_VIEW(intent:// 와 같은 정리 — 머리말 9), 앱이 없으면 Play 스토어.
//      앱 화면에서 누른 tel: · mailto: 등은 기본 정책 그대로.
//   4) 뒤로 버튼 — 결제 페이지에서만 WebView 뒤로가기(결제창 → 앱 화면).
//      앱 화면에서는 종전 그대로(시스템 기본). @capacitor/app 의 뒤로 처리는
//      capacitor.config.json plugins.App.disableBackButtonHandler=true 로 꺼 둔다.
//   5) 서드파티 쿠키 허용 — 일부 카드사·간편결제 인증 화면이 iframe 쿠키를 쓴다
//      (토스 웹뷰 연동 가이드 권장).
//   6) 결제 페이지의 오류 화면 — 결제 페이지(앱이 아닌 http(s) 메인 프레임)가 네트워크 오류·HTTP 4xx/5xx 를
//      내면 Capacitor 의 errorPath(https://localhost/error.html 「TAAM 에 연결할 수 없습니다」 → 앱 홈)로
//      갈아 끼우지 않고 WebView 자기 오류 화면(또는 그 서버의 오류 페이지)을 그대로 둔다 — 크롬과 같다.
//      그 화면은 「결제 페이지」라 뒤로 버튼이 결제 페이지로 돌아가 다시 시도할 수 있다(BridgeWebViewClient 를
//      이어받은 PayWebViewClient · 앱 화면의 오류는 종전대로 error.html).
//      ⚠ 2026-11-16 적대 리뷰(S2-AND-R2): 첫 판은 카카오에서 돌아온 뒤 토스 콜백이 한 번 실패하면 error.html 로
//        바뀌고, 플러그인은 localhost 를 「앱 화면」으로 봐 뒤로가 앱을 나갔다 — 승인이 안 되고 홀드만 풀렸다.
//   7) 다시 만들어진 앱이 처음 연 링크를 또 받지 않게 — MainActivity.onCreate 가 resetStaleLaunchIntent 를
//      부른다(프로세스 복원 · 최근 앱에서 다시 엶). @capacitor/app 이 그 링크(결제 복귀 App Link 등)를
//      appUrlOpen 으로 또 쏘아 옛 결제 확인이 엉뚱하게 다시 돌던 것(2026-11-16 적대 리뷰 S2-BUILD-2).
//   8) 웹 권한(위치·카메라·마이크 …) — 앱 출처(taam-app.vercel.app · localhost)와 토스(tosspayments.com — 1.03 에서도
//      앱 안이던 곳)만 Capacitor 그대로, 그 밖의 출처는 거절한다(PayChromeClient).
//      ⚠ 2026-11-16 적대 리뷰 3차(S2R2-AND-B1): Capacitor 의 BridgeWebChromeClient 는 출처를 보지 않고 앱이 가진 권한으로
//        허용한다(위치 callback.invoke(origin, true, false) · 카메라 request.grant). 결제 흐름을 앱 안에 붙잡으면서
//        카카오·카드사 페이지와 거기서 이어진 아무 사이트가 TAAM 의 위치(지도 「내 위치」)·카메라 권한을 묻지도 않고 받았다.
//        1.03 에서는 그 페이지들이 크롬에서 돌아 출처마다 따로 물었다.
//   9) 앱 화면에서 온 앱 실행은 크롬과 같은 선으로 —
//      · intent:// 의 browser_fallback_url 은 결제 중일 때만 앱 안에 연다. 앱 화면에서 온 것은 크롬으로(머리말 1 의 「앱 화면의
//        외부 링크 = 크롬」과 같다). 종전엔 앱 화면의 iframe(유튜브·지도 embed)이 제스처 없이 intent://…;S.browser_fallback_url=…
//        하나로 아무 사이트를 앱 최상위 화면(주소창 없음)에 띄우고, 그 사이트는 「결제 페이지」 대접(뒤로 · 앱 안 · 앱 스킴)을 받았다
//        (S2R2-AND-B2).
//      · 결제 중이 아닌 화면의 하위 프레임이 사용자 동작 없이 앱 스킴(intent:// 포함)으로 가는 것은 막는다 — 크롬
//        (shouldBlockSubframeAppLaunches)과 같다. 결제 페이지 안의 iframe 은 그대로 둔다(국내 PG·카드사가 숨은 iframe 으로
//        앱을 띄운다).
//      · 앱 스킴 실행 인텐트도 intent:// 와 똑같이 정리한다(BROWSABLE · component · selector · 플래그) — 웹에서 부를 수 없게
//        BROWSABLE 을 뺀 다른 앱의 화면에 닿지 않게(S2R2-AND-B3 · 크롬은 외부 프로토콜에 언제나 BROWSABLE 을 붙인다).
//
// 결과: 카카오톡에서 결제를 마치고 앱으로 돌아오면 WebView 는 카카오 결제 페이지에
//   그대로 있고, 그 페이지가 토스 → successUrl(앱 주소)로 이어 간다. 승인은 로그인된
//   앱 세션에서 index.html 의 _tossHandleReturn 이 한다.
//
// ⚠ WebViewListener 는 load() 가 아니라 handleOnStart() 에서 단다 (2026-11-16 적대 리뷰).
//   load() 는 Bridge 생성자 안(registerAllPlugins → PluginHandle → load)에서 돌고, 바로 뒤
//   Bridge.Builder.create() 가 bridge.setWebViewListeners(빌더의 빈 목록) 으로 목록을 통째로
//   갈아 끼운다(8.3.3 · 8.6.2 같음) — load() 에서 단 리스너는 버려져 한 번도 불리지 않았다
//   (뒤로 버튼이 안 켜지고, 토스로 보낸 표시가 앱 화면으로 돌아와도 안 지워졌다).
//   Capacitor 의 SystemBars 플러그인도 같은 이유로 handleOnStart 에서 단다.
//
// 등록: MainActivity.onCreate 에서 super.onCreate 전에 registerPlugin(TaamPayNavPlugin.class).
//   android/ 는 빌드마다 cap add 로 새로 생기므로 scripts/android_paynav.py 가 매번
//   이 파일을 복사하고 MainActivity 를 고친다 (codemagic.yaml).
//
// ⚠ 이 클래스는 예외를 밖으로 내지 않는다 — 무엇이든 실패하면 null(= Capacitor 기본 정책,
//   종전 동작)로 물러난다. 결제 화면이 이 코드 때문에 멈추는 일은 없어야 한다.
// ═══════════════════════════════════════════════════════════════

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.os.Looper;
import android.os.SystemClock;
import android.webkit.CookieManager;
import android.webkit.GeolocationPermissions;
import android.webkit.PermissionRequest;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebChromeClient;
import android.webkit.WebView;
import androidx.activity.OnBackPressedCallback;
import com.getcapacitor.Bridge;
import com.getcapacitor.BridgeWebChromeClient;
import com.getcapacitor.BridgeWebViewClient;
import com.getcapacitor.Logger;
import com.getcapacitor.Plugin;
import com.getcapacitor.WebViewListener;
import com.getcapacitor.annotation.CapacitorPlugin;
import java.lang.reflect.Method;
import java.net.URISyntaxException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;

@CapacitorPlugin(name = "TaamPayNav")
public class TaamPayNavPlugin extends Plugin {

    private static final String TAG = "TaamPayNav";

    // ── decide() 의 결과 ──
    static final int DEFAULT = 0; //       null  — Capacitor 기본 정책(종전 동작)
    static final int IN_WEBVIEW = 1; //    false — 앱 안 WebView 에서 계속 연다
    static final int LAUNCH_INTENT = 2; // true  — intent:// 를 풀어 앱 실행
    static final int LAUNCH_SCHEME = 3; // true  — 앱 스킴을 ACTION_VIEW 로 실행

    /** 결제를 「시작」하는 호스트 — 앱 화면에서 가도 앱 안에서 연다 (하위 도메인 깊이 무관). */
    static final String[] PAY_START_HOSTS = { "tosspayments.com", "toss.im" };

    /**
     * 웹 권한(위치·카메라·마이크 …)을 Capacitor 그대로 맡기는 바깥 호스트 — capacitor.config.json allowNavigation(*.tosspayments.com)
     * 과 같다. 1.03 에서도 앱 안에서 돌던 곳이라 종전 동작을 지킨다. 앱 자신의 호스트는 appHosts 가 따로 본다(머리말 8).
     */
    static final String[] PERMISSION_HOSTS = { "tosspayments.com" };

    /** 결제 중이어도 스토어 앱으로 보낸다(기본 정책 = 외부). */
    static final String[] STORE_HOSTS = { "play.google.com", "market.android.com" };

    /** WebView 가 스스로 처리하는 스킴 — 손대지 않는다. */
    static final Set<String> PASS_SCHEMES = new HashSet<String>();

    /** 결제 앱 스킴 → 패키지 (앱이 없을 때 Play 스토어로). intent:// 는 package= 가 먼저다. */
    static final Map<String, String> SCHEME_PACKAGES = new HashMap<String, String>();

    /**
     * intent:// 정리 때 남기는 실행 플래그 — 크롬 ExternalNavigationHandler.ALLOWED_INTENT_FLAGS 와 같다.
     * 그 밖(CLEAR_TASK · FORWARD_RESULT · EXCLUDE_FROM_RECENTS · NO_HISTORY · URI 권한 …)은 지운다.
     */
    static final int ALLOWED_INTENT_FLAGS = Intent.FLAG_EXCLUDE_STOPPED_PACKAGES
        | Intent.FLAG_ACTIVITY_CLEAR_TOP
        | Intent.FLAG_ACTIVITY_SINGLE_TOP
        | Intent.FLAG_ACTIVITY_MATCH_EXTERNAL
        | Intent.FLAG_ACTIVITY_NEW_TASK
        | Intent.FLAG_ACTIVITY_MULTIPLE_TASK
        | Intent.FLAG_ACTIVITY_NEW_DOCUMENT
        | Intent.FLAG_ACTIVITY_RETAIN_IN_RECENTS
        | Intent.FLAG_ACTIVITY_LAUNCH_ADJACENT;

    /** intent:// 의 데이터로 다른 앱에 넘기지 않는 스킴 — 크롬과 같다(브라우저 내부 · content · file · fido) + javascript. */
    static final Set<String> BLOCKED_INTENT_SCHEMES = new HashSet<String>();

    static {
        String[] pass = { "about", "data", "blob", "javascript", "file", "content", "filesystem", "chrome" };
        for (String s : pass) PASS_SCHEMES.add(s);
        String[] blocked = { "about", "chrome", "chrome-native", "devtools", "content", "file", "fido", "javascript" };
        for (String s : blocked) BLOCKED_INTENT_SCHEMES.add(s);

        SCHEME_PACKAGES.put("kakaotalk", "com.kakao.talk"); //             카카오페이
        SCHEME_PACKAGES.put("supertoss", "viva.republica.toss"); //        토스페이
        SCHEME_PACKAGES.put("ispmobile", "kvp.jjy.MispAndroid320"); //     ISP/페이북
        SCHEME_PACKAGES.put("payco", "com.nhnent.payapp"); //              페이코
        SCHEME_PACKAGES.put("naversearchthirdlogin", "com.nhn.android.search"); // 네이버페이
        SCHEME_PACKAGES.put("naversearchapp", "com.nhn.android.search");
        SCHEME_PACKAGES.put("kftc-bankpay", "com.kftc.bankpay.android"); // 뱅크페이(계좌이체)
        SCHEME_PACKAGES.put("shinhan-sr-ansimclick", "com.shcard.smartpay"); // 신한
        SCHEME_PACKAGES.put("hdcardappcardansimclick", "com.hyundaicard.appcard"); // 현대
        SCHEME_PACKAGES.put("kb-acp", "com.kbcard.cxh.appcard"); //        KB국민
        SCHEME_PACKAGES.put("mpocket.online.ansimclick", "kr.co.samsungcard.mpocket"); // 삼성
        SCHEME_PACKAGES.put("lotteappcard", "com.lcacApp"); //             롯데
        SCHEME_PACKAGES.put("nhallonepayansimclick", "nh.smart.nhallonepay"); // NH
        SCHEME_PACKAGES.put("citimobileapp", "kr.co.citibank.citimobile"); // 씨티
    }

    /** 토스로 막 들어갔다 — 리다이렉트 사슬(토스 → 302 → 카카오)은 아직 앱 화면이 「현재」로 보인다 */
    static final long PAY_START_WINDOW_MS = 30000;

    private final Set<String> appHosts = new HashSet<String>();
    private OnBackPressedCallback backCallback;
    // handleOnStart 에서 한 번만 단다 — onStart 는 앱으로 돌아올 때마다 다시 불린다
    private WebViewListener pageListener;
    // WebView.getUrl() 은 「커밋된」 주소다 — 앱 화면에서 토스로 가는 이동이 리다이렉트만으로 카카오에
    // 닿으면 그동안 getUrl() 은 여전히 앱 화면이다. 그래서 토스로 보낸 시각을 기억해 둔다.
    // 지우는 곳 셋: 앱 화면이 다시 커밋될 때(리스너) · 앱 주소로 가는 이동을 볼 때(successUrl ·
    // failUrl — 리스너와 무관하게) · 앱을 떠난 지 30초. 결제 페이지 안의 토스 이동(카카오 → 토스)은
    // 시각을 새로 찍지 않는다 — 찍으면 돌아온 앱 화면에서 30초 동안 외부 링크가 앱 안에 갇혔다.
    private volatile long payStartAt = 0;
    // 웹 권한 거름(머리말 8) — load() 에서 만들고(BridgeWebChromeClient 생성자가 registerForActivityResult 를 부른다 —
    // 액티비티가 STARTED 가 되기 전이어야 한다) 첫 handleOnStart 에서 WebView 에 단다(Bridge.loadWebView 가 기본
    // 클라이언트를 단 뒤다).
    private PayChromeClient chromeClient;
    private boolean chromeInstalled = false;

    @Override
    public void load() {
        try {
            addHostOf(appHosts, bridge.getAppUrl());
            addHostOf(appHosts, bridge.getServerUrl());
            String internal = bridge.getHost(); // server.hostname (기본 localhost) — errorPath 화면
            if (internal != null && internal.length() > 0) appHosts.add(internal.toLowerCase(Locale.ROOT));
        } catch (Exception e) {
            Logger.warn(TAG, "앱 호스트를 읽지 못함: " + e.getMessage());
        }

        // 결제 페이지의 오류 화면 — errorPath(앱 오류 화면)로 갈아 끼우지 않는 WebViewClient (머리말 6)
        //   Bridge 생성자 안(registerAllPlugins → load)이라 바로 뒤 loadWebView() 가 이 클라이언트를 WebView 에 단다.
        //   다른 플러그인이 이미 자기 클라이언트로 바꿔 놓았으면 건드리지 않는다(종전 동작).
        try {
            BridgeWebViewClient cur = bridge.getWebViewClient();
            if (cur == null || cur.getClass() == BridgeWebViewClient.class) {
                bridge.setWebViewClient(new PayWebViewClient(bridge, this));
            } else {
                Logger.warn(TAG, "다른 WebViewClient 가 있어 결제 페이지 오류 화면은 종전대로 — " + cur.getClass().getName());
            }
        } catch (Exception e) {
            Logger.warn(TAG, "WebViewClient 교체 실패 — 결제 페이지 오류 화면은 종전대로: " + e.getMessage());
        }

        // 웹 권한 거름 — 여기서 만들기만 한다(registerForActivityResult 는 STARTED 전) · 다는 것은 handleOnStart (머리말 8)
        try {
            chromeClient = new PayChromeClient(bridge, this);
        } catch (Exception e) {
            chromeClient = null;
            Logger.warn(TAG, "권한 거름 클라이언트를 만들지 못함 — 웹 권한은 종전대로: " + e.getMessage());
        }

        // 서드파티 쿠키 — 카드사·간편결제 인증 iframe (토스 웹뷰 가이드)
        try {
            WebView wv = bridge.getWebView();
            if (wv != null) {
                CookieManager cm = CookieManager.getInstance();
                cm.setAcceptCookie(true);
                cm.setAcceptThirdPartyCookies(wv, true);
            }
        } catch (Exception e) {
            Logger.warn(TAG, "서드파티 쿠키 설정 실패: " + e.getMessage());
        }

        // 뒤로 버튼 — 결제 페이지에서만 켠다(앱 화면에서는 꺼져 있어 시스템 기본 동작 그대로).
        // 켜고 끄는 것은 handleOnStart 에서 다는 WebViewListener 가 한다.
        try {
            backCallback = new OnBackPressedCallback(false) {
                @Override
                public void handleOnBackPressed() {
                    onBack();
                }
            };
            getActivity().getOnBackPressedDispatcher().addCallback(getActivity(), backCallback);
        } catch (Exception e) {
            backCallback = null;
            Logger.warn(TAG, "뒤로 버튼 연결 실패: " + e.getMessage());
        }

        Logger.debug(TAG, "로드됨 — 앱 호스트 " + appHosts);
    }

    /**
     * 페이지 이벤트 리스너는 여기서 단다 — load() 에서 달면 Bridge.Builder.create() 가 목록을
     * 갈아 끼워 버려진다(위 머리말). onStart 는 다른 앱(카카오톡 등)에서 돌아올 때마다 불리므로 한 번만.
     */
    @Override
    protected void handleOnStart() {
        super.handleOnStart();
        if (pageListener == null) {
            try {
                WebViewListener l = new WebViewListener() {
                    @Override
                    public void onPageStarted(WebView webView) {
                        syncBack(webView);
                    }

                    @Override
                    public void onPageCommitVisible(WebView view, String url) {
                        clearPayStartIfApp(url);
                        syncBack(view);
                    }

                    @Override
                    public void onPageLoaded(WebView webView) {
                        if (webView != null) clearPayStartIfApp(webView.getUrl());
                        syncBack(webView);
                    }
                };
                bridge.addWebViewListener(l);
                pageListener = l;
            } catch (Exception e) {
                Logger.warn(TAG, "페이지 리스너 연결 실패 — 다음 시작 때 다시: " + e.getMessage());
            }
        }
        if (!chromeInstalled) installChromeClient();
        try {
            syncBack(bridge.getWebView()); // 이미 떠 있는 페이지 기준으로 뒤로 버튼을 맞춘다
        } catch (Exception e) {
            // 무시 — 다음 페이지 이벤트가 맞춘다
        }
    }

    /**
     * 웹 권한 거름 클라이언트를 WebView 에 단다 — 한 번만. Capacitor 기본(BridgeWebChromeClient 그대로)일 때만 바꾼다:
     * 다른 플러그인이 자기 클라이언트로 바꿔 놓았으면 건드리지 않는다(종전 동작). getWebChromeClient 는 API 26+ —
     * 그 아래면 모른 채 단다(Capacitor 가 단 기본이 유일한 길이다).
     */
    private void installChromeClient() {
        if (chromeClient == null) {
            chromeInstalled = true;
            return;
        }
        try {
            WebView wv = bridge.getWebView();
            if (wv == null) return; // 다음 시작 때 다시
            WebChromeClient cur = null;
            try {
                cur = wv.getWebChromeClient();
            } catch (Throwable t) {
                cur = null; // API 24·25 — 메서드 없음
            }
            if (cur == null || cur.getClass() == BridgeWebChromeClient.class) {
                wv.setWebChromeClient(chromeClient);
                Logger.debug(TAG, "웹 권한 거름 — 앱 출처 · tosspayments.com 만 Capacitor 그대로");
            } else if (cur != chromeClient) {
                Logger.warn(TAG, "다른 WebChromeClient 가 있어 웹 권한 거름은 종전대로 — " + cur.getClass().getName());
            }
            chromeInstalled = true;
        } catch (Exception e) {
            chromeInstalled = true; // 한 번 실패하면 종전 동작 그대로 둔다(매 시작마다 다시 만지지 않는다)
            Logger.warn(TAG, "웹 권한 거름을 달지 못함 — 종전대로: " + e.getMessage());
        }
    }

    // ═══ 이동 가로채기 ═══

    @Override
    public Boolean shouldOverrideLoad(Uri url) {
        try {
            long started = payStartAt;
            boolean pending = started > 0 && (now() - started) < PAY_START_WINDOW_MS;
            String cur = currentUrl();
            boolean inPay = pending || isPaymentPage(cur, appHosts);
            int d = decide(url, cur, appHosts, pending);
            if (isAppUrl(url, appHosts)) payStartAt = 0; // successUrl · failUrl — 결제 흐름이 앱으로 돌아온다
            switch (d) {
                case IN_WEBVIEW: {
                    // 앱 화면(또는 모름)에서 토스로 떠날 때만 시각을 찍는다 — 결제 페이지 안의 이동은 이미 「결제 중」이다
                    if (marksPayStart(url, cur, appHosts)) payStartAt = now();
                    return Boolean.FALSE;
                }
                case LAUNCH_INTENT:
                    launchIntentUri(url.toString(), inPay);
                    return Boolean.TRUE;
                case LAUNCH_SCHEME:
                    launchScheme(url);
                    return Boolean.TRUE;
                default:
                    return null;
            }
        } catch (Exception e) {
            Logger.error(TAG, "이동 판단 실패 — 기본 정책으로", e);
            return null;
        }
    }

    static int decide(Uri url, String currentUrl, Set<String> appHosts) {
        return decide(url, currentUrl, appHosts, false);
    }

    /**
     * 순수 판단 — 안드로이드 화면 없이 테스트할 수 있게 static 이다.
     * @param url        이동하려는 주소
     * @param currentUrl 지금 WebView 에 떠 있는 주소(모르면 null)
     * @param appHosts   앱 자신의 호스트(소문자)
     * @param payPending 방금 토스로 보냈다(아직 앱 화면이 커밋된 채인 리다이렉트 사슬)
     */
    static int decide(Uri url, String currentUrl, Set<String> appHosts, boolean payPending) {
        if (url == null) return DEFAULT;
        String scheme = lower(url.getScheme());
        if (scheme == null) return DEFAULT;
        boolean inPayment = payPending || isPaymentPage(currentUrl, appHosts);

        if (scheme.equals("http") || scheme.equals("https")) {
            String host = lower(url.getHost());
            if (host == null || appHosts.contains(host)) return DEFAULT; // 앱 자신(successUrl 포함) — 기본 정책이 앱 안에서 연다
            if (hostIn(host, STORE_HOSTS)) return DEFAULT; //                 스토어 앱
            if (hostIn(host, PAY_START_HOSTS)) return IN_WEBVIEW; //           토스 결제창
            if (inPayment) return IN_WEBVIEW; //                                결제 진행 중 — 카카오페이·카드사 등
            return DEFAULT; //                                                  앱 화면의 외부 링크 — 종전대로 크롬
        }
        if (PASS_SCHEMES.contains(scheme)) return DEFAULT;
        if (scheme.equals("intent")) return LAUNCH_INTENT;
        if (inPayment || SCHEME_PACKAGES.containsKey(scheme)) return LAUNCH_SCHEME;
        return DEFAULT; // 앱 화면의 tel: · mailto: 등 — Capacitor 기본(ACTION_VIEW)
    }

    /** 앱 주소(http(s) · 앱 호스트)로 가는 이동인가 — successUrl · failUrl · 앱 화면 사이 이동. */
    static boolean isAppUrl(Uri url, Set<String> appHosts) {
        if (url == null) return false;
        String s = lower(url.getScheme());
        if (!"http".equals(s) && !"https".equals(s)) return false;
        String h = lower(url.getHost());
        return h != null && appHosts.contains(h);
    }

    /** 「토스로 보냈다」 시각을 찍을 이동인가 — 토스 호스트로, 지금 화면이 결제 페이지가 아닐 때(앱 화면·모름). */
    static boolean marksPayStart(Uri url, String currentUrl, Set<String> appHosts) {
        if (url == null) return false;
        String s = lower(url.getScheme());
        if (!"http".equals(s) && !"https".equals(s)) return false;
        String h = lower(url.getHost());
        return h != null && hostIn(h, PAY_START_HOSTS) && !isPaymentPage(currentUrl, appHosts);
    }

    /** 앱 화면이 다시 커밋됐다 — 결제 흐름이 끝났다(successUrl · failUrl · 뒤로가기). */
    private void clearPayStartIfApp(String url) {
        if (url == null) return;
        try {
            String h = lower(Uri.parse(url).getHost());
            if (h != null && appHosts.contains(h)) payStartAt = 0;
        } catch (Exception e) {
            // 무시 — 30초가 지나면 저절로 풀린다
        }
    }

    /** 지금 화면이 앱이 아닌 http(s) 페이지인가 = 결제(토스) 흐름 안에 있다. */
    static boolean isPaymentPage(String currentUrl, Set<String> appHosts) {
        if (currentUrl == null || currentUrl.length() == 0) return false;
        Uri cur;
        try {
            cur = Uri.parse(currentUrl);
        } catch (Exception e) {
            return false;
        }
        String s = lower(cur.getScheme());
        if (!"http".equals(s) && !"https".equals(s)) return false; // about:blank 등
        String h = lower(cur.getHost());
        return h != null && !appHosts.contains(h);
    }

    /**
     * 웹 권한을 Capacitor 그대로 맡길 출처인가 — http(s) 이고 앱 호스트이거나 PERMISSION_HOSTS(tosspayments.com) (머리말 8).
     * 모르는 모양(null · "null" 불투명 출처 · 다른 스킴)은 거절 쪽이다.
     */
    static boolean isTrustedOrigin(String origin, Set<String> appHosts) {
        if (origin == null || origin.length() == 0) return false;
        Uri o;
        try {
            o = Uri.parse(origin);
        } catch (Exception e) {
            return false;
        }
        String s = lower(o.getScheme());
        if (!"http".equals(s) && !"https".equals(s)) return false;
        String h = lower(o.getHost());
        if (h == null || h.length() == 0) return false;
        return appHosts.contains(h) || hostIn(h, PERMISSION_HOSTS);
    }

    /**
     * 막을 하위 프레임 이동인가 — 결제 중이 아닌 화면에서, 사용자 동작 없이, 하위 프레임이 앱 스킴(intent:// 포함)으로 간다
     * (머리말 9 · 크롬 shouldBlockSubframeAppLaunches). http(s) · WebView 스킴은 여기 오지 않거나 손대지 않는다.
     */
    static boolean blocksFrameAppLaunch(Uri url, boolean mainFrame, boolean gesture, boolean inPayment) {
        if (mainFrame || gesture || inPayment || url == null) return false;
        String s = lower(url.getScheme());
        if (s == null || s.equals("http") || s.equals("https")) return false;
        return !PASS_SCHEMES.contains(s);
    }

    boolean trustsOrigin(String origin) {
        try {
            return isTrustedOrigin(origin, appHosts);
        } catch (Exception e) {
            return false;
        }
    }

    /** WebViewClient 가 묻는다 — 지금 결제 중인가(머리말 9). UI 스레드에서 불린다. */
    boolean blocksFrameAppLaunch(WebResourceRequest request) {
        try {
            if (request == null) return false;
            long started = payStartAt;
            boolean pending = started > 0 && (now() - started) < PAY_START_WINDOW_MS;
            boolean inPay = pending || isPaymentPage(currentUrl(), appHosts);
            return blocksFrameAppLaunch(request.getUrl(), request.isForMainFrame(), request.hasGesture(), inPay);
        } catch (Exception e) {
            return false; // 모르면 종전 동작
        }
    }

    static boolean hostIn(String host, String[] suffixes) {
        for (String s : suffixes) {
            if (host.equals(s) || host.endsWith("." + s)) return true;
        }
        return false;
    }

    static String lower(String s) {
        return s == null ? null : s.toLowerCase(Locale.ROOT);
    }

    static void addHostOf(Set<String> out, String url) {
        if (url == null || url.length() == 0) return;
        try {
            String h = Uri.parse(url).getHost();
            if (h != null && h.length() > 0) out.add(h.toLowerCase(Locale.ROOT));
        } catch (Exception e) {
            // 무시 — 못 읽으면 그 호스트만 빠진다
        }
    }

    /** 패키지 이름으로 쓸 수 있는 글자만 (스토어 주소에 그대로 붙인다). */
    static boolean isPackageName(String p) {
        return p != null && p.matches("[A-Za-z0-9_]+(\\.[A-Za-z0-9_]+)+");
    }

    /**
     * intent:// 를 크롬과 **똑같이** 정리한다 (ExternalNavigationHandler.sanitizeQueryIntentActivitiesIntent) —
     * 웹 페이지가 공개되지 않은 화면(컴포넌트)을 직접 열거나, 우리 앱의 파일(FileProvider) 권한을 넘기거나,
     * selector 로 대상의 intent-filter 를 비켜 가지 못하게.
     *   · 실행 플래그 — 크롬 허용 목록(ALLOWED_INTENT_FLAGS)만 남긴다(URI 권한 플래그도 여기서 빠진다)
     *   · BROWSABLE 추가 · component 비움
     *   · selector 없앰 — selector 가 있으면 안드로이드는 대상을 selector 로만 고르고 본 인텐트(action·data·
     *     extras)는 대상 필터와 대조하지 않는다(crbug.com/1254422). 국내 결제 intent(카카오톡 · ISP · 카드사)는
     *     SEL; 을 쓰지 않는다 — 크롬에서 그대로 도는 모양이다.
     * ⚠ selector 의 package(스토어 대체 경로)가 필요하면 이 함수 **전에** selectorPackage() 로 읽어 둔다.
     */
    static Intent sanitize(Intent intent) {
        intent.setFlags(intent.getFlags() & ALLOWED_INTENT_FLAGS);
        intent.addCategory(Intent.CATEGORY_BROWSABLE);
        intent.setComponent(null);
        intent.setSelector(null);
        return intent;
    }

    /** selector 의 package — sanitize() 가 selector 를 없애기 전에 읽는다(앱이 없을 때 Play 스토어로). */
    static String selectorPackage(Intent intent) {
        Intent sel = intent == null ? null : intent.getSelector();
        return sel == null ? null : sel.getPackage();
    }

    /** 다른 앱에 넘기지 않는 데이터인가 — content: · file: · javascript: · 브라우저 내부 스킴 (크롬과 같다). */
    static boolean isBlockedIntent(Intent intent) {
        if (intent == null) return true;
        String s = lower(intent.getScheme());
        return s != null && BLOCKED_INTENT_SCHEMES.contains(s);
    }

    // ═══ 실행 ═══

    private void launchIntentUri(String url, boolean inPayment) {
        Intent intent;
        try {
            intent = Intent.parseUri(url, Intent.URI_INTENT_SCHEME);
        } catch (URISyntaxException e) {
            Logger.warn(TAG, "intent 주소를 해석하지 못함");
            return;
        }
        String selPkg = selectorPackage(intent); // 정리하면 selector 가 없어진다 — 스토어 대체 경로용으로 먼저 읽는다
        sanitize(intent);
        if (isBlockedIntent(intent)) {
            Logger.warn(TAG, "띄우지 않는 intent 데이터 — " + intent.getScheme());
            return;
        }
        if (tryStart(intent)) {
            Logger.debug(TAG, "앱 실행 — intent " + intent.getScheme() + " / " + intent.getPackage());
            return;
        }

        // 앱이 없다 — 페이지가 준 대체 주소가 있으면 그쪽, 없으면 스토어
        //   대체 주소는 결제 중일 때만 앱 안에 연다. 앱 화면에서 온 것은 크롬으로 — 앱 최상위 화면을 남의 사이트로
        //   갈아 끼우지 않는다(머리말 9 · S2R2-AND-B2). loadUrl 은 shouldOverrideUrlLoading 을 지나지 않는다.
        String fallback = intent.getStringExtra("browser_fallback_url");
        if (fallback != null) {
            Uri fb = Uri.parse(fallback);
            String fs = lower(fb.getScheme());
            if ("http".equals(fs) || "https".equals(fs)) {
                String fh = lower(fb.getHost());
                if (fh != null && hostIn(fh, STORE_HOSTS)) {
                    tryStart(new Intent(Intent.ACTION_VIEW, fb));
                } else if (inPayment) {
                    loadInWebView(fallback);
                } else {
                    openOutside(fb);
                }
                return;
            }
        }
        String pkg = intent.getPackage();
        if (pkg == null) pkg = selPkg;
        if (pkg == null) pkg = SCHEME_PACKAGES.get(lower(intent.getScheme()));
        if (pkg != null) openStore(pkg);
        else Logger.warn(TAG, "실행할 앱이 없고 대체 경로도 없음 — " + intent.getScheme());
    }

    private void launchScheme(Uri url) {
        // 크롬이 외부 프로토콜에 만드는 것과 같은 인텐트 — VIEW + 데이터 + intent:// 와 같은 정리(BROWSABLE 등)
        //   BROWSABLE 이 없으면 웹에서 부르지 못하게 BROWSABLE 을 뺀 다른 앱의 화면에도 닿는다(S2R2-AND-B3).
        //   결제 앱(카카오톡 · ISP · 카드사)·market: · tel: 등은 크롬에서 열리므로 이미 BROWSABLE 을 선언한다.
        Intent intent = new Intent(Intent.ACTION_VIEW);
        intent.setData(url);
        sanitize(intent);
        if (isBlockedIntent(intent)) {
            Logger.warn(TAG, "띄우지 않는 스킴 — " + url.getScheme());
            return;
        }
        if (tryStart(intent)) {
            Logger.debug(TAG, "앱 실행 — " + url.getScheme());
            return;
        }
        String scheme = lower(url.getScheme());
        if ("market".equals(scheme)) {
            // 스토어 앱이 없는 기기 — 웹 스토어로
            String q = url.getEncodedQuery();
            tryStart(new Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details" + (q != null ? "?" + q : ""))));
            return;
        }
        String pkg = SCHEME_PACKAGES.get(scheme);
        if (pkg != null) openStore(pkg);
        else Logger.warn(TAG, "실행할 앱이 없음 — " + scheme);
    }

    /** 앱 밖(크롬 등 그 주소를 받는 앱)으로 연다 — Capacitor 기본 정책과 같은 ACTION_VIEW + 크롬과 같은 정리. */
    private void openOutside(Uri url) {
        Intent i = new Intent(Intent.ACTION_VIEW);
        i.setData(url);
        sanitize(i);
        if (!tryStart(i)) Logger.warn(TAG, "대체 주소를 열 앱이 없음 — " + url.getHost());
    }

    private void openStore(String pkg) {
        if (!isPackageName(pkg)) return;
        if (tryStart(new Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=" + pkg)))) return;
        tryStart(new Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=" + pkg)));
    }

    private boolean tryStart(Intent intent) {
        try {
            getActivity().startActivity(intent);
            return true;
        } catch (ActivityNotFoundException e) {
            return false;
        } catch (SecurityException e) {
            Logger.warn(TAG, "실행 권한 없음 — " + e.getMessage());
            return false;
        }
    }

    private void loadInWebView(final String url) {
        final WebView wv = bridge.getWebView();
        if (wv == null) return;
        wv.post(
            new Runnable() {
                @Override
                public void run() {
                    wv.loadUrl(url);
                }
            }
        );
    }

    /** 시계 — 결제 출발 30초 창. 테스트(native/test/LifecycleTest.java)가 바꿔 끼운다. */
    long now() {
        return SystemClock.uptimeMillis();
    }

    /** WebView 는 UI 스레드에서만 읽는다 — 다른 스레드면 「모름」(= 결제 중 아님)으로 본다. */
    private String currentUrl() {
        if (Looper.myLooper() != Looper.getMainLooper()) return null;
        WebView wv = bridge.getWebView();
        return wv == null ? null : wv.getUrl();
    }

    // ═══ 뒤로 버튼 ═══

    private void syncBack(WebView webView) {
        if (backCallback == null || webView == null) return;
        try {
            backCallback.setEnabled(isPaymentPage(webView.getUrl(), appHosts));
        } catch (Exception e) {
            // 무시 — onBack 이 매번 다시 확인한다
        }
    }

    private void onBack() {
        WebView wv = bridge.getWebView();
        if (wv != null && isPaymentPage(wv.getUrl(), appHosts) && wv.canGoBack()) {
            wv.goBack(); // 결제 페이지 → 이전 페이지(결국 앱 화면)
            return;
        }
        // 결제 페이지가 아니거나 더 돌아갈 곳이 없다 — 종전 그대로 시스템에 넘긴다
        if (backCallback == null) return;
        backCallback.setEnabled(false);
        try {
            getActivity().getOnBackPressedDispatcher().onBackPressed();
        } finally {
            syncBack(wv);
        }
    }

    // ═══ 결제 페이지의 오류 화면 (머리말 6) ═══

    /**
     * 이 오류는 WebView 자기 화면으로 둘 것인가 — 결제 페이지(앱이 아닌 http(s))의 메인 프레임 오류.
     * 앱 화면(앱 호스트 · localhost)·하위 프레임·그 밖의 스킴은 false = Capacitor 그대로(메인 프레임이면 error.html).
     */
    static boolean keepsOwnErrorPage(Uri url, boolean mainFrame, Set<String> appHosts) {
        if (!mainFrame || url == null) return false;
        String s = lower(url.getScheme());
        if (!"http".equals(s) && !"https".equals(s)) return false;
        String h = lower(url.getHost());
        return h != null && !appHosts.contains(h);
    }

    boolean keepsOwnErrorPage(WebResourceRequest request) {
        try {
            return request != null && keepsOwnErrorPage(request.getUrl(), request.isForMainFrame(), appHosts);
        } catch (Exception e) {
            return false; // 모르면 종전 동작
        }
    }

    /**
     * Capacitor 의 BridgeWebViewClient 를 그대로 이어받는다 — 바꾸는 것은 결제 페이지 메인 프레임 오류 하나:
     * errorPath(앱 오류 화면)로 갈아 끼우지 않고 WebView 가 보여 주는 오류 화면(또는 서버의 오류 페이지)을 둔다.
     * 페이지 리스너(onReceivedError · onReceivedHttpError)는 종전처럼 부른다.
     */
    static class PayWebViewClient extends BridgeWebViewClient {

        private final Bridge capBridge;
        private final TaamPayNavPlugin plugin;

        PayWebViewClient(Bridge bridge, TaamPayNavPlugin plugin) {
            super(bridge);
            this.capBridge = bridge;
            this.plugin = plugin;
        }

        /** 결제 중이 아닌 화면의 하위 프레임이 사용자 동작 없이 앱을 띄우려 하면 아무것도 하지 않고 막는다(머리말 9). */
        @Override
        public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
            if (plugin.blocksFrameAppLaunch(request)) {
                Logger.warn(TAG, "사용자 동작 없는 하위 프레임의 앱 실행을 막음 — " + request.getUrl().getScheme());
                return true;
            }
            return super.shouldOverrideUrlLoading(view, request);
        }

        @Override
        public void onReceivedError(WebView view, WebResourceRequest request, WebResourceError error) {
            if (plugin.keepsOwnErrorPage(request)) {
                dispatchError(view, false);
                return;
            }
            super.onReceivedError(view, request, error);
        }

        @Override
        public void onReceivedHttpError(WebView view, WebResourceRequest request, WebResourceResponse errorResponse) {
            if (plugin.keepsOwnErrorPage(request)) {
                dispatchError(view, true);
                return;
            }
            super.onReceivedHttpError(view, request, errorResponse);
        }

        /** 종전처럼 페이지 리스너에 알린다 — Bridge.getWebViewListeners() 는 패키지 전용이라 리플렉션(실패해도 알림만 빠진다). */
        @SuppressWarnings("unchecked")
        private void dispatchError(WebView view, boolean http) {
            try {
                Method m = Bridge.class.getDeclaredMethod("getWebViewListeners");
                m.setAccessible(true);
                Object o = m.invoke(capBridge);
                if (!(o instanceof List)) return;
                for (Object l : new ArrayList<Object>((List<Object>) o)) {
                    if (!(l instanceof WebViewListener)) continue;
                    if (http) ((WebViewListener) l).onReceivedHttpError(view);
                    else ((WebViewListener) l).onReceivedError(view);
                }
            } catch (Exception e) {
                Logger.debug(TAG, "오류 리스너 알림 생략 — " + e.getMessage());
            }
        }
    }

    // ═══ 웹 권한 거름 (머리말 8) ═══

    /**
     * Capacitor 의 BridgeWebChromeClient 를 그대로 이어받는다(알림창 · 파일 선택 · 전체 화면 …) — 바꾸는 것은 권한 둘:
     * 앱 출처 · tosspayments.com 이 아닌 출처의 위치 요청과 권한 요청(카메라 · 마이크 · MIDI · 보호된 미디어 ID)은
     * 묻지 않고 거절한다. 앱 출처는 종전 그대로(지도 「내 위치」 · 사진 촬영).
     * ⚠ 앱 화면에 박힌 다른 출처의 iframe(유튜브 광고 영상 · 지도 embed)도 거절된다 — 그 iframe 들은 권한을 쓰지 않는다
     *   (유튜브 일반 영상은 보호된 미디어 ID 가 필요 없다).
     */
    static class PayChromeClient extends BridgeWebChromeClient {

        private final TaamPayNavPlugin plugin;

        PayChromeClient(Bridge bridge, TaamPayNavPlugin plugin) {
            super(bridge);
            this.plugin = plugin;
        }

        @Override
        public void onGeolocationPermissionsShowPrompt(String origin, GeolocationPermissions.Callback callback) {
            if (!plugin.trustsOrigin(origin)) {
                Logger.warn(TAG, "앱 밖 출처의 위치 요청을 거절 — " + origin);
                callback.invoke(origin, false, false);
                return;
            }
            super.onGeolocationPermissionsShowPrompt(origin, callback);
        }

        @Override
        public void onPermissionRequest(PermissionRequest request) {
            String origin = null;
            try {
                Uri o = request.getOrigin();
                origin = o == null ? null : o.toString();
            } catch (Exception e) {
                origin = null;
            }
            if (!plugin.trustsOrigin(origin)) {
                Logger.warn(TAG, "앱 밖 출처의 권한 요청을 거절 — " + origin);
                request.deny();
                return;
            }
            super.onPermissionRequest(request);
        }
    }

    // ═══ 다시 만들어진 앱이 처음 연 링크를 또 받지 않게 (머리말 7) ═══

    /**
     * MainActivity.onCreate 에서 super.onCreate **전에** 부른다(scripts/android_paynav.py).
     *   BridgeActivity.load() 는 언제나 onNewIntent(getIntent()) 를 부르고, @capacitor/app 은 VIEW+데이터면
     *   appUrlOpen 을 다시 쏜다(retainUntilConsumed). getIntent() 는 그 task 를 처음 연 인텐트 그대로라
     *   ① 프로세스가 죽었다 되살아날 때(savedInstanceState 있음) ② 최근 앱에서 다시 열 때(FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY)
     *   이미 처리한 링크(크롬 「TAAM 앱 열기」의 ?toss_pay=success&paymentKey=… · ?toss_done=1 · 푸시 탭)가 또 들어가
     *   옛 결제 확인·「결제가 완료되었어요」가 뜬금없이 다시 돌았다. 그 두 경우만 런처 인텐트로 바꿔 둔다.
     * 예외는 삼킨다 — 실패하면 종전 동작(옛 링크를 한 번 더 받는다).
     */
    public static void resetStaleLaunchIntent(Activity activity, Bundle savedInstanceState) {
        try {
            if (activity == null) return;
            Intent cur = activity.getIntent();
            if (!isStaleLaunch(savedInstanceState != null, cur)) return;
            Intent fresh = new Intent(Intent.ACTION_MAIN);
            fresh.addCategory(Intent.CATEGORY_LAUNCHER);
            if (cur.getComponent() != null) fresh.setComponent(cur.getComponent());
            activity.setIntent(fresh);
            Logger.debug(TAG, "다시 만들어짐 — 처음 연 인텐트를 런처 인텐트로 바꿈");
        } catch (Exception e) {
            Logger.warn(TAG, "처음 연 인텐트를 바꾸지 못함 — 종전대로: " + e.getMessage());
        }
    }

    /** 다시 만들어진 시작인가 + 다시 보내면 안 되는 것(데이터 · extras · MAIN 이 아닌 action)을 싣고 있나. */
    static boolean isStaleLaunch(boolean restored, Intent intent) {
        if (intent == null) return false;
        boolean fromHistory = (intent.getFlags() & Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0;
        if (!restored && !fromHistory) return false;
        return intent.getData() != null || intent.getExtras() != null || !Intent.ACTION_MAIN.equals(intent.getAction());
    }
}
