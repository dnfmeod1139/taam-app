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
//   2) intent:// — Intent.parseUri 로 풀어 결제 앱을 직접 띄운다(크롬과 같은 정리:
//      BROWSABLE 추가 · component/selector 비움 · URI 권한 플래그 제거).
//      앱이 없으면 browser_fallback_url(앱 안) → 없으면 Play 스토어(package=).
//      ⚠ Capacitor 기본은 intent:// 를 ACTION_VIEW 로 던져 ActivityNotFound 로 끝났다.
//   3) 그 밖의 앱 스킴(kakaotalk:// · ispmobile:// · market:// …)
//      결제 중이거나 알려진 결제 앱 스킴이면 ACTION_VIEW, 앱이 없으면 Play 스토어.
//      앱 화면에서 누른 tel: · mailto: 등은 기본 정책 그대로.
//   4) 뒤로 버튼 — 결제 페이지에서만 WebView 뒤로가기(결제창 → 앱 화면).
//      앱 화면에서는 종전 그대로(시스템 기본). @capacitor/app 의 뒤로 처리는
//      capacitor.config.json plugins.App.disableBackButtonHandler=true 로 꺼 둔다.
//   5) 서드파티 쿠키 허용 — 일부 카드사·간편결제 인증 화면이 iframe 쿠키를 쓴다
//      (토스 웹뷰 연동 가이드 권장).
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

import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.net.Uri;
import android.os.Looper;
import android.os.SystemClock;
import android.webkit.CookieManager;
import android.webkit.WebView;
import androidx.activity.OnBackPressedCallback;
import com.getcapacitor.Logger;
import com.getcapacitor.Plugin;
import com.getcapacitor.WebViewListener;
import com.getcapacitor.annotation.CapacitorPlugin;
import java.net.URISyntaxException;
import java.util.HashMap;
import java.util.HashSet;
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

    /** 결제 중이어도 스토어 앱으로 보낸다(기본 정책 = 외부). */
    static final String[] STORE_HOSTS = { "play.google.com", "market.android.com" };

    /** WebView 가 스스로 처리하는 스킴 — 손대지 않는다. */
    static final Set<String> PASS_SCHEMES = new HashSet<String>();

    /** 결제 앱 스킴 → 패키지 (앱이 없을 때 Play 스토어로). intent:// 는 package= 가 먼저다. */
    static final Map<String, String> SCHEME_PACKAGES = new HashMap<String, String>();

    static {
        String[] pass = { "about", "data", "blob", "javascript", "file", "content", "filesystem", "chrome" };
        for (String s : pass) PASS_SCHEMES.add(s);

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
        try {
            syncBack(bridge.getWebView()); // 이미 떠 있는 페이지 기준으로 뒤로 버튼을 맞춘다
        } catch (Exception e) {
            // 무시 — 다음 페이지 이벤트가 맞춘다
        }
    }

    // ═══ 이동 가로채기 ═══

    @Override
    public Boolean shouldOverrideLoad(Uri url) {
        try {
            long started = payStartAt;
            boolean pending = started > 0 && (now() - started) < PAY_START_WINDOW_MS;
            String cur = currentUrl();
            int d = decide(url, cur, appHosts, pending);
            if (isAppUrl(url, appHosts)) payStartAt = 0; // successUrl · failUrl — 결제 흐름이 앱으로 돌아온다
            switch (d) {
                case IN_WEBVIEW: {
                    // 앱 화면(또는 모름)에서 토스로 떠날 때만 시각을 찍는다 — 결제 페이지 안의 이동은 이미 「결제 중」이다
                    if (marksPayStart(url, cur, appHosts)) payStartAt = now();
                    return Boolean.FALSE;
                }
                case LAUNCH_INTENT:
                    launchIntentUri(url.toString());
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
     * intent:// 를 크롬과 같은 방식으로 정리한다 — 웹 페이지가 공개되지 않은 화면(컴포넌트)을
     * 직접 열거나, 우리 앱의 파일(FileProvider) 권한을 넘기지 못하게.
     */
    static Intent sanitize(Intent intent) {
        intent.addCategory(Intent.CATEGORY_BROWSABLE);
        intent.setComponent(null);
        int grant = Intent.FLAG_GRANT_READ_URI_PERMISSION
            | Intent.FLAG_GRANT_WRITE_URI_PERMISSION
            | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
            | Intent.FLAG_GRANT_PREFIX_URI_PERMISSION;
        intent.setFlags(intent.getFlags() & ~grant);
        Intent selector = intent.getSelector();
        if (selector != null) {
            selector.addCategory(Intent.CATEGORY_BROWSABLE);
            selector.setComponent(null);
        }
        return intent;
    }

    // ═══ 실행 ═══

    private void launchIntentUri(String url) {
        Intent intent;
        try {
            intent = Intent.parseUri(url, Intent.URI_INTENT_SCHEME);
        } catch (URISyntaxException e) {
            Logger.warn(TAG, "intent 주소를 해석하지 못함");
            return;
        }
        sanitize(intent);
        if (tryStart(intent)) {
            Logger.debug(TAG, "앱 실행 — intent " + intent.getScheme() + " / " + intent.getPackage());
            return;
        }

        // 앱이 없다 — 페이지가 준 대체 주소가 있으면 그쪽(앱 안), 없으면 스토어
        String fallback = intent.getStringExtra("browser_fallback_url");
        if (fallback != null) {
            Uri fb = Uri.parse(fallback);
            String fs = lower(fb.getScheme());
            if ("http".equals(fs) || "https".equals(fs)) {
                String fh = lower(fb.getHost());
                if (fh != null && hostIn(fh, STORE_HOSTS)) {
                    tryStart(new Intent(Intent.ACTION_VIEW, fb));
                } else {
                    loadInWebView(fallback);
                }
                return;
            }
        }
        String pkg = intent.getPackage();
        if (pkg == null && intent.getSelector() != null) pkg = intent.getSelector().getPackage();
        if (pkg == null) pkg = SCHEME_PACKAGES.get(lower(intent.getScheme()));
        if (pkg != null) openStore(pkg);
        else Logger.warn(TAG, "실행할 앱이 없고 대체 경로도 없음 — " + intent.getScheme());
    }

    private void launchScheme(Uri url) {
        Intent intent = new Intent(Intent.ACTION_VIEW, url);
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
}
