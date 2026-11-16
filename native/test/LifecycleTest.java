package com.playtaam.app;
// 결제 내비게이션 생명주기 회귀 — Capacitor 의 실제 순서(스텁 Bridge 가 옮겨 둔 것) 위에서 플러그인을 돌린다.
//   native/test/t_paynav.sh 가 android-all 로 컴파일·실행한다.
//
//   2026-11-16 적대 리뷰(S2-NATIVE-1): load() 에서 단 WebViewListener 는 Bridge.Builder.create() 가
//   목록을 갈아 끼워 버려졌다 → ① 결제 페이지의 뒤로 버튼이 한 번도 안 켜졌고 ② 「토스로 보냄」 표시가
//   앱 화면으로 돌아와도 안 지워져(카카오 → 토스 이동마다 새로 찍혀) 돌아온 직후 ~30초 동안 앱 화면의
//   외부 링크(구글 지도 등)가 크롬이 아니라 TAAM 웹뷰 안에 갇혔다(뒤로도 못 나옴).
//   아래 「사슬」 검사들은 옛 판에서 ❌ 다.
//
//   2026-11-16 적대 리뷰 2차(S2-AND-R1 · S2-AND-R2 · S2-BUILD-2) — 아래 「intent 정리」 · 「오류 화면」 · 「처음 인텐트」
//   검사들은 그 앞 판(9501bc3)에서 ❌ 다.
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import androidx.activity.OnBackPressedDispatcher;
import androidx.appcompat.app.AppCompatActivity;
import com.getcapacitor.Bridge;
import com.getcapacitor.BridgeWebViewClient;
import com.getcapacitor.WebViewListener;
import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.util.Collections;
import java.util.List;
import java.util.Map;

public class LifecycleTest {
  static int fails = 0, n = 0;
  static void ok(String name, boolean c) { n++; if (!c) { fails++; System.out.println("❌ " + name); } else System.out.println("✅ " + name); }

  /** 시계를 손으로 돌리는 플러그인 — 평범한 JVM 에서는 SystemClock 이 네이티브라 못 부른다. */
  public static class ClockPlugin extends TaamPayNavPlugin {
    static long t = 1_000_000L;
    @Override long now() { return t; }
  }

  /** WebView 생성자는 JVM 에서 못 돈다 — Unsafe 로 만들고 필요한 메서드만 덮는다. */
  public static class FakeWebView extends WebView {
    String url; int backs; int progress; boolean canBack; List<String> loaded;
    public FakeWebView() { super(null); }
    @Override public String getUrl() { return url; }
    @Override public boolean canGoBack() { return canBack; }
    @Override public void goBack() { backs++; }
    @Override public int getProgress() { return progress; }
    @Override public void loadUrl(String u) { loaded.add(u); }
    @Override public boolean post(Runnable r) { r.run(); return true; }
    @Override public void setWebViewClient(WebViewClient c) { }
  }

  /** WebView 가 WebViewClient 에 넘기는 요청 — 주소와 메인 프레임 여부만 쓴다 */
  public static class Req implements WebResourceRequest {
    final Uri url; final boolean main;
    Req(String u, boolean main) { this.url = Uri.parse(u); this.main = main; }
    public Uri getUrl() { return url; }
    public boolean isForMainFrame() { return main; }
    public boolean isRedirect() { return false; }
    public boolean hasGesture() { return true; }
    public String getMethod() { return "GET"; }
    public Map<String, String> getRequestHeaders() { return Collections.emptyMap(); }
  }
  public static class Err extends WebResourceError {
    public int getErrorCode() { return WebViewClient.ERROR_HOST_LOOKUP; }
    public CharSequence getDescription() { return "net::ERR_NAME_NOT_RESOLVED"; }
  }
  /** 오류 알림이 리스너에 가는지 센다 */
  public static class ErrCount extends WebViewListener {
    int err, http;
    @Override public void onReceivedError(WebView v) { err++; }
    @Override public void onReceivedHttpError(WebView v) { http++; }
  }

  static Object unsafe() throws Exception {
    Field f = Class.forName("sun.misc.Unsafe").getDeclaredField("theUnsafe"); f.setAccessible(true);
    return f.get(null);
  }
  @SuppressWarnings("unchecked")
  static <T> T alloc(Class<T> c) throws Exception {
    Object u = unsafe();
    return (T) u.getClass().getMethod("allocateInstance", Class.class).invoke(u, c);
  }

  static final String APP = "https://taam-app.vercel.app/";
  static final String TOSS = "https://pay.tosspayments.com/v2/checkout?x=1";
  static final String TOSS_CB = "https://api.tosspayments.com/v1/kakaopay/return?x=1";
  static final String KAKAO = "https://online-pay.kakao.com/mockup/v1/T123/mInfo";
  static final String KAKAO_INTENT = "intent://kakaopay/pg?url=https%3A%2F%2Fonline-pay.kakao.com%2Fpay#Intent;scheme=kakaotalk;package=com.kakao.talk;end";
  static final String SUCCESS = "https://taam-app.vercel.app/?toss_pay=success&paymentKey=k&orderId=taamtkt_1&amount=100";
  static final String MAPS = "https://www.google.com/maps/search/?api=1&query=x";

  static class Rig {
    AppCompatActivity act; FakeWebView wv; Bridge bridge; BridgeWebViewClient client; OnBackPressedDispatcher back;
    /** 페이지 하나가 끝까지 뜬다 — 실제 WebViewClient 순서: started → commitVisible → finished */
    void commit(String url) {
      wv.url = url;
      client.onPageStarted(wv, url, null);
      client.onPageCommitVisible(wv, url);
      client.onPageFinished(wv, url);
    }
    /** 웹뷰가 이 주소로 가려 한다 → true = 웹뷰 밖(앱 실행·크롬), false = 웹뷰 안 */
    boolean nav(String url) { return client.shouldOverrideUrlLoading(wv, new Req(url, true)); }
    /** 메인 프레임 네트워크 오류 · HTTP 오류 — WebView 가 WebViewClient 를 부르는 그대로 */
    void netError(String url, boolean main) { client.onReceivedError(wv, new Req(url, main), new Err()); }
    void httpError(String url, int code) { client.onReceivedHttpError(wv, new Req(url, true), new WebResourceResponse("text/html", "utf-8", code, "Error", null, null)); }
    boolean errorPage() { for (String u : wv.loaded) if (u.endsWith("/error.html")) return true; return false; }
    /** 오류 뒤 실제로 떠 있게 되는 화면을 커밋한다 — 클라이언트가 loadUrl 했으면 그 주소(error.html), 아니면 실패한 주소(WebView·서버 오류 화면) */
    String afterError(int loadedBefore, String failedUrl) {
      String shown = wv.loaded.size() > loadedBefore ? wv.loaded.get(wv.loaded.size() - 1) : failedUrl;
      commit(shown);
      return shown;
    }
    int startedN() { return act.started == null ? 0 : act.started.size(); }
    boolean toChrome(String url) { return bridge.externalOpened.contains(Uri.parse(url)); }
  }

  static Rig rig(boolean start) throws Exception {
    Rig r = new Rig();
    r.act = alloc(AppCompatActivity.class);
    r.bridge = new Bridge.Builder(r.act).addPlugin(ClockPlugin.class).create(); // 생성자 안 load() → 목록 교체
    r.wv = alloc(FakeWebView.class);
    r.wv.progress = 100; r.wv.canBack = true; r.wv.loaded = new java.util.ArrayList<>();
    r.bridge.webView = r.wv; // 실제로는 생성자 전에 있다 — JVM 에서 CookieManager 를 못 불러 뒤에 꽂는다
    r.client = r.bridge.getWebViewClient(); // 플러그인 load() 가 바꿔 단 클라이언트(실제로는 loadWebView() 가 WebView 에 단다)
    r.back = r.act.getOnBackPressedDispatcher();
    if (start) r.bridge.onStart(); // BridgeActivity.onCreate → onStart
    r.commit(APP);
    return r;
  }

  @SuppressWarnings("unchecked")
  static int listeners(Bridge b) throws Exception {
    Field f = Bridge.class.getDeclaredField("webViewListeners"); f.setAccessible(true);
    return ((List<Object>) f.get(b)).size();
  }

  public static void main(String[] a) throws Exception {
    // ── 리스너가 Builder.create() 뒤에도 남는가 ──
    {
      Rig r = rig(false);
      ok("create() 직후 — 플러그인 리스너는 아직 없다(load() 에서 달면 버려진다)", listeners(r.bridge) == 0);
      r.bridge.onStart();
      ok("onStart 뒤 리스너 1개", listeners(r.bridge) == 1);
      r.bridge.onStart(); r.bridge.onStart(); // 카카오톡 → 앱 복귀마다 onStart
      ok("onStart 를 여러 번 불러도 리스너 1개", listeners(r.bridge) == 1);
    }
    // ── 뒤로 버튼 ──
    {
      Rig r = rig(true);
      ok("뒤로 콜백은 load() 에서 한 번 등록", r.back.cbs.size() == 1);
      r.back.onBackPressed();
      ok("앱 화면 뒤로 = 시스템 기본(종전)", r.back.fallback == 1 && r.wv.backs == 0);
      ok("앱→토스 결제창 웹뷰 안", !r.nav(TOSS));
      r.commit(TOSS);
      r.back.onBackPressed();
      ok("토스 결제창 뒤로 = 웹뷰 뒤로", r.wv.backs == 1 && r.back.fallback == 1);
      r.commit(KAKAO);
      r.back.onBackPressed();
      ok("카카오 결제 페이지 뒤로 = 웹뷰 뒤로", r.wv.backs == 2 && r.back.fallback == 1);
      r.wv.canBack = false;
      r.back.onBackPressed();
      ok("결제 페이지인데 더 돌아갈 곳이 없으면 시스템 기본", r.wv.backs == 2 && r.back.fallback == 2);
      r.wv.canBack = true;
      r.commit(APP);
      r.back.onBackPressed();
      ok("앱 화면으로 돌아오면 다시 시스템 기본", r.wv.backs == 2 && r.back.fallback == 3);
    }
    // ── 사슬: 카카오페이 결제 → 앱으로 돌아온 직후의 외부 링크 (리뷰가 짚은 갇힘) ──
    {
      Rig r = rig(true);
      ClockPlugin.t = 1_000_000L;
      ok("사슬① 앱→토스 웹뷰 안", !r.nav(TOSS));
      ClockPlugin.t += 800;
      ok("사슬② 리다이렉트(앱 화면이 아직 커밋된 채)→카카오 웹뷰 안", !r.nav(KAKAO) && !r.toChrome(KAKAO));
      r.commit(KAKAO);
      ok("사슬③ 카카오→intent://카카오톡 = 앱 실행", r.nav(KAKAO_INTENT) && r.act.started != null && r.act.started.size() == 1
          && "kakaotalk://kakaopay/pg?url=https%3A%2F%2Fonline-pay.kakao.com%2Fpay".equals(String.valueOf(r.act.started.get(0).getData()))
          && r.act.started.get(0).hasCategory(Intent.CATEGORY_BROWSABLE));
      ClockPlugin.t += 20_000; // 카카오톡에서 결제하고 돌아옴
      r.bridge.onStart();
      ok("사슬④ 카카오→토스 콜백 웹뷰 안", !r.nav(TOSS_CB));
      ok("사슬⑤ 토스→successUrl(앱) 웹뷰 안", !r.nav(SUCCESS) && !r.toChrome(SUCCESS));
      r.commit(SUCCESS);
      ClockPlugin.t += 3_000;
      ok("사슬⑥ 돌아온 앱 화면의 구글 지도 = 크롬(갇히지 않는다)", r.nav(MAPS) && r.toChrome(MAPS));
      r.back.onBackPressed();
      ok("사슬⑦ 돌아온 앱 화면 뒤로 = 시스템 기본", r.back.fallback == 1);
    }
    // ── 리스너 이벤트가 하나도 안 와도(다른 Capacitor 판 등) successUrl 이동을 보면 풀린다 ──
    {
      Rig r = rig(false); // onStart 없음 = 리스너 없음
      ClockPlugin.t = 5_000_000L;
      r.nav(TOSS); ClockPlugin.t += 500; r.nav(KAKAO);
      r.wv.url = KAKAO; // 커밋 이벤트는 안 온다
      ClockPlugin.t += 10_000;
      r.nav(TOSS_CB);
      ok("리스너 없음① successUrl 웹뷰 안", !r.nav(SUCCESS));
      r.wv.url = SUCCESS;
      ClockPlugin.t += 2_000;
      ok("리스너 없음② 앱 화면의 구글 지도 = 크롬", r.nav(MAPS) && r.toChrome(MAPS));
    }
    // ── 결제 페이지 안의 토스 이동은 「토스로 보냄」 시각을 늘리지 않는다 ──
    {
      Rig r = rig(true);
      ClockPlugin.t = 9_000_000L;
      r.nav(TOSS); r.commit(TOSS);
      ClockPlugin.t += 25_000;
      ok("창① 토스→카카오 웹뷰 안", !r.nav(KAKAO)); r.commit(KAKAO);
      ClockPlugin.t += 4_000;
      ok("창② 카카오→토스 웹뷰 안", !r.nav(TOSS_CB));
      // 리스너가 못 본 채(예: bfcache 복원) 앱 화면으로 돌아왔다
      r.wv.url = APP;
      ClockPlugin.t += 2_000; // 앱을 떠난 지 31초
      ok("창③ 앱을 떠난 지 30초 넘음 → 앱 화면의 구글 지도 = 크롬", r.nav(MAPS) && r.toChrome(MAPS));
    }
    // ── 결제창에서 뒤로(goBack)로 앱 화면에 돌아오면 — 이동 가로채기를 안 지나므로 리스너만 본다 ──
    {
      Rig r = rig(true);
      ClockPlugin.t = 15_000_000L;
      r.nav(TOSS); r.commit(TOSS);
      ClockPlugin.t += 3_000;
      r.back.onBackPressed();
      ok("뒤로① 토스 결제창 뒤로 = 웹뷰 뒤로", r.wv.backs == 1);
      r.commit(APP); // goBack 으로 앱 화면이 다시 커밋
      ClockPlugin.t += 2_000;
      ok("뒤로② 앱 화면으로 돌아온 직후 구글 지도 = 크롬", r.nav(MAPS) && r.toChrome(MAPS));
    }
    // ── 30초 창 자체 ──
    {
      Rig r = rig(true);
      ClockPlugin.t = 20_000_000L;
      r.nav(TOSS);
      ClockPlugin.t += 5_000;
      ok("창④ 앱 화면이 커밋된 채 5초 뒤 카카오 = 웹뷰 안(리다이렉트 사슬)", !r.nav(KAKAO) && !r.toChrome(KAKAO));
      ClockPlugin.t += 26_000;
      ok("창⑤ 31초 뒤 앱 화면의 외부 링크 = 크롬", r.nav(MAPS) && r.toChrome(MAPS));
    }
    // ── intent:// 정리 — 크롬과 같게 (2026-11-16 적대 리뷰 S2-AND-R1) ──
    {
      Rig r = rig(true);
      r.nav(TOSS); r.commit(TOSS); r.nav(KAKAO); r.commit(KAKAO); // 결제 진행 중 화면 — 여기 스크립트가 intent:// 로 이동한다
      int n0 = r.startedN();
      // ① selector 로 다른 앱(BROWSABLE https 필터)을 고르고 본 인텐트엔 javascript: — 크롬은 띄우지 않는다
      boolean o1 = r.nav("intent:alert(document.cookie)#Intent;scheme=javascript;action=android.intent.action.VIEW;SEL;action=android.intent.action.VIEW;category=android.intent.category.BROWSABLE;scheme=https;package=com.example.browser;end");
      ok("intent① javascript: 데이터 + selector → 아무것도 띄우지 않음(웹뷰 이동도 막음)", o1 && r.startedN() == n0);
      // ② selector 로 우리 앱(playtaam 필터)을 고르고 본 인텐트는 MAIN + 임의 extras
      boolean o2 = r.nav("intent:#Intent;action=android.intent.action.MAIN;S.google.message_id=1;S.url=%2F%3Fx%3D1;SEL;action=android.intent.action.VIEW;category=android.intent.category.BROWSABLE;scheme=playtaam;package=com.playtaam.app;end");
      Intent i2 = r.startedN() > n0 ? r.act.started.get(r.startedN() - 1) : null;
      ok("intent② selector 없앰 — 본 인텐트가 대상 필터와 대조된다", o2 && i2 != null && i2.getSelector() == null && i2.getComponent() == null && i2.hasCategory(Intent.CATEGORY_BROWSABLE));
      // ③ 크롬 허용 목록 밖 실행 플래그
      int n3 = r.startedN();
      r.nav("intent://taam-app.vercel.app/#Intent;scheme=https;package=com.playtaam.app;launchFlags=0x1A88C000;end");
      Intent i3 = r.startedN() > n3 ? r.act.started.get(r.startedN() - 1) : null;
      ok("intent③ CLEAR_TASK·FORWARD_RESULT·EXCLUDE_FROM_RECENTS·TASK_ON_HOME 제거(크롬 허용 목록만)", i3 != null && (i3.getFlags() & ~TaamPayNavPlugin.ALLOWED_INTENT_FLAGS) == 0
          && (i3.getFlags() & (Intent.FLAG_ACTIVITY_CLEAR_TASK | Intent.FLAG_ACTIVITY_FORWARD_RESULT | Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS)) == 0);
      // ④ content: · file: 데이터
      int n4 = r.startedN();
      ok("intent④ content: · file: 데이터는 띄우지 않음", r.nav("intent://com.evil.provider/secret#Intent;scheme=content;end") && r.nav("intent:///data/x#Intent;scheme=file;end") && r.startedN() == n4);
      // ⑤ 결제 앱 intent 는 그대로 — 카카오톡(SEL 없음)
      int n5 = r.startedN();
      r.nav(KAKAO_INTENT);
      Intent i5 = r.startedN() > n5 ? r.act.started.get(r.startedN() - 1) : null;
      ok("intent⑤ 카카오톡 intent 는 그대로 실행", i5 != null && "kakaotalk".equals(i5.getScheme()) && "com.kakao.talk".equals(i5.getPackage()));
      // ⑥ 앱이 없으면 selector 의 package 로 Play 스토어(정리 전에 읽어 둔다)
      r.act.notFound = it -> "newbankapp".equals(it.getScheme());
      int n6 = r.startedN();
      r.nav("intent://pay?x=1#Intent;scheme=newbankapp;SEL;package=com.newbank.app;end");
      Intent i6 = r.startedN() > n6 ? r.act.started.get(r.startedN() - 1) : null;
      ok("intent⑥ 앱 없음 → selector package 의 스토어", i6 != null && "market://details?id=com.newbank.app".equals(String.valueOf(i6.getData())));
      r.act.notFound = null;
    }
    // ── 결제 페이지의 오류 화면 — errorPath 로 갈아 끼우지 않는다 (2026-11-16 적대 리뷰 S2-AND-R2) ──
    {
      Rig r = rig(true);
      ErrCount ec = new ErrCount(); r.bridge.addWebViewListener(ec);
      ok("오류⓪ 플러그인이 BridgeWebViewClient 를 이어받은 클라이언트로 바꿔 단다", r.client instanceof TaamPayNavPlugin.PayWebViewClient);
      r.nav(TOSS); r.commit(TOSS); r.nav(KAKAO); r.commit(KAKAO);
      r.nav(KAKAO_INTENT); r.bridge.onStart(); // 카카오톡에서 결제하고 돌아옴
      ok("오류① 카카오→토스 콜백 웹뷰 안", !r.nav(TOSS_CB));
      int L = r.wv.loaded.size();
      r.httpError(TOSS_CB, 502); // 토스 콜백이 한 번 5xx
      ok("오류② 결제 페이지 HTTP 오류 → error.html 로 안 바꾼다", r.wv.loaded.size() == L);
      ok("오류③ 그래도 리스너는 종전처럼 알림(onReceivedHttpError)", ec.http == 1);
      r.afterError(L, TOSS_CB); // 서버의 오류 페이지가 그 주소로 뜬다(옛 판: error.html)
      int gb = r.wv.backs, fb = r.back.fallback;
      r.back.onBackPressed();
      ok("오류④ 그 화면에서 뒤로 = 웹뷰 뒤로(결제 페이지로 돌아가 다시 시도) · 앱을 나가지 않는다", r.wv.backs == gb + 1 && r.back.fallback == fb);
      r.commit(KAKAO);
      ok("오류⑤ 카카오→토스 콜백 다시 웹뷰 안", !r.nav(TOSS_CB));
      L = r.wv.loaded.size(); int e0 = ec.err;
      r.netError(TOSS_CB, true); // 이번엔 네트워크 오류
      ok("오류⑥ 결제 페이지 네트워크 오류 → error.html 로 안 바꾼다 · 리스너 알림", r.wv.loaded.size() == L && ec.err == e0 + 1);
      r.afterError(L, TOSS_CB); // WebView 자기 오류 화면(실패한 주소 · 옛 판: error.html)
      gb = r.wv.backs; fb = r.back.fallback;
      r.back.onBackPressed();
      ok("오류⑦ 그 화면에서 뒤로 = 웹뷰 뒤로", r.wv.backs == gb + 1 && r.back.fallback == fb);
      r.commit(KAKAO);
      L = r.wv.loaded.size(); e0 = ec.err;
      r.netError("https://ads.example.com/frame", false); // 결제 페이지 안 iframe 오류
      ok("오류⑧ 하위 프레임 오류 = 종전대로(갈아 끼우지 않음 · 리스너 알림)", r.wv.loaded.size() == L && ec.err == e0 + 1);
      r.commit(SUCCESS);
      L = r.wv.loaded.size(); e0 = ec.err;
      r.netError(SUCCESS, true); // 앱 화면(successUrl)의 오류는 종전대로
      ok("오류⑨ 앱 화면 메인 프레임 오류 = 종전대로 error.html", r.wv.loaded.size() == L + 1 && r.wv.loaded.get(L).equals("https://localhost/error.html") && ec.err == e0 + 1);
      Rig r2 = rig(true);
      r2.httpError("https://taam-app.vercel.app/x", 500);
      ok("오류⑩ 앱 화면 HTTP 오류 = 종전대로 error.html", r2.errorPage());
    }
    // ── 다시 만들어진 앱이 처음 연 링크를 또 받지 않는다 (2026-11-16 적대 리뷰 S2-BUILD-2) ──
    {
      Class<?> mc = null;
      try { mc = Class.forName("com.playtaam.app.MainActivity"); } catch (ClassNotFoundException e) { }
      if (mc == null) {
        System.out.println("ⓘ MainActivity 없음 — 처음 인텐트 검사는 t_paynav.sh 에서만 돈다");
      } else {
        Method onCreate = mc.getDeclaredMethod("onCreate", Bundle.class); onCreate.setAccessible(true);
        Field seen = com.getcapacitor.BridgeActivity.class.getDeclaredField("seenIntent");
        Uri ret = Uri.parse("https://taam-app.vercel.app/?toss_pay=success&paymentKey=k_old&orderId=taamtkt_1&amount=100");
        // ① 크롬 「TAAM 앱 열기」로 처음 연 task — 처음 한 번은 그 링크를 받아야 한다
        Object a1 = alloc(mc); ((android.app.Activity) a1).setIntent(new Intent(Intent.ACTION_VIEW, ret));
        onCreate.invoke(a1, (Bundle) null);
        Intent s1 = (Intent) seen.get(a1);
        ok("처음① 새로 연 결제 복귀 링크 = 브리지가 그대로 받는다", s1 != null && ret.equals(s1.getData()));
        // ② 프로세스가 죽었다 되살아남(savedInstanceState) — 옛 링크를 또 보내면 옛 결제 확인이 다시 돈다
        Object a2 = alloc(mc); ((android.app.Activity) a2).setIntent(new Intent(Intent.ACTION_VIEW, ret));
        onCreate.invoke(a2, new Bundle());
        Intent s2 = (Intent) seen.get(a2);
        ok("처음② 프로세스 복원 = 런처 인텐트(옛 링크 안 보냄)", s2 != null && s2.getData() == null && Intent.ACTION_MAIN.equals(s2.getAction()) && s2.hasCategory(Intent.CATEGORY_LAUNCHER));
        // ③ 최근 앱에서 다시 엶(안드로이드 11 이하 뒤로 뒤 · 재부팅 뒤)
        Object a3 = alloc(mc); Intent h = new Intent(Intent.ACTION_VIEW, Uri.parse("https://taam-app.vercel.app/?toss_done=1"));
        h.addFlags(Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY); ((android.app.Activity) a3).setIntent(h);
        onCreate.invoke(a3, (Bundle) null);
        Intent s3 = (Intent) seen.get(a3);
        ok("처음③ 최근 앱에서 다시 엶 = 런처 인텐트(「결제가 완료되었어요」 다시 안 뜸)", s3 != null && s3.getData() == null && Intent.ACTION_MAIN.equals(s3.getAction()));
        @SuppressWarnings("unchecked") List<Class<?>> reg = (List<Class<?>>) com.getcapacitor.BridgeActivity.class.getDeclaredField("registered").get(a3);
        ok("처음④ 플러그인 등록은 그대로", reg != null && reg.contains(TaamPayNavPlugin.class));
      }
    }
    // ── 앱 화면의 링크는 종전 그대로 ──
    {
      Rig r = rig(true);
      ok("앱 화면 외부 링크 = 크롬(토스로 간 적 없음)", r.nav(MAPS) && r.toChrome(MAPS));
      ok("앱 화면 앱 링크 = 웹뷰 안", !r.nav("https://taam-app.vercel.app/legal/refund.html"));
      ok("앱 화면 4단 토스 호스트 = 웹뷰 안(기본 마스크는 못 받는다)", !r.nav("https://a.b.tosspayments.com/x") && r.bridge.externalOpened.size() == 1);
    }
    System.out.println((fails == 0 ? "✅ 전부 통과 " : "❌ 실패 " + fails + " / ") + n + "건");
    System.exit(fails == 0 ? 0 : 1);
  }
}
