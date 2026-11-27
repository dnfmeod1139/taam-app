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
//
//   2026-11-16 적대 리뷰 3차(S2R2-AND-B1 · B2 · B3) — 아래 「권한」 · 「대체 주소」 · 「하위 프레임」 · 「앱 스킴 정리」
//   검사들은 그 앞 판(2a90b83)에서 ❌ 다.
//
//   2026-11-20 적대 리뷰 4차(S2R3-AND-RECREATE · S2R3-AND-FRAMEFB · S2R3-IOS-2 안드로이드 · 결제 복귀 주소 실패) — 아래 「재생성」 ·
//   「렌더러」 · 「쿠키 인터페이스」 · 「하위 대체」 · 「복귀 실패」 검사들은 그 앞 판(cfda4d5)에서 ❌ 다. 새 API(savePaymentPage ·
//   restorePaymentPage)는 리플렉션으로 불러 옛 판에서도 컴파일된다.
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.webkit.GeolocationPermissions;
import android.webkit.PermissionRequest;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.WebBackForwardList;
import android.webkit.WebHistoryItem;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebChromeClient;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import androidx.activity.OnBackPressedDispatcher;
import androidx.appcompat.app.AppCompatActivity;
import com.getcapacitor.Bridge;
import com.getcapacitor.BridgeWebChromeClient;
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
    // 렌더러가 내려간 뒤 액티비티를 다시 만드는 것 — 메인 루퍼 없이 바로(옛 판에는 이 메서드가 없다 → 그냥 새 메서드)
    void postRecreate(android.app.Activity a) { a.recreate(); }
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
    WebChromeClient chrome; int chromeSets;
    @Override public void setWebChromeClient(WebChromeClient c) { chrome = c; chromeSets++; }
    @Override public WebChromeClient getWebChromeClient() { return chrome; }
    // ── 저장·복원(WebView.saveState · restoreState) 흉내 — 기록 = 지금 주소 + 크기를 정할 바이트 ──
    int stops, saves; Bundle restoredFrom; boolean restoreFails; int stateSize = 2048; List<String> removed;
    @Override public WebBackForwardList saveState(Bundle b) { saves++; b.putByteArray("WEBVIEW_CHROMIUM_STATE", new byte[stateSize]); b.putString("cur", url); return new FakeList(); }
    @Override public WebBackForwardList restoreState(Bundle b) { restoredFrom = b; if (restoreFails) return null; String u = b.getString("cur"); if (u != null) url = u; return new FakeList(); }
    @Override public void stopLoading() { stops++; }
    @Override public void removeJavascriptInterface(String name) { if (removed != null) removed.add(name); }
  }
  public static class FakeList extends WebBackForwardList {
    public WebHistoryItem getCurrentItem() { return null; }
    public int getCurrentIndex() { return 2; }
    public WebHistoryItem getItemAtIndex(int i) { return null; }
    public int getSize() { return 3; }
    protected WebBackForwardList clone() { return this; }
  }
  /** 렌더러 종료 — didCrash=false 는 시스템이 내림(메모리) · true 는 렌더러가 죽음 */
  public static class Gone extends RenderProcessGoneDetail {
    final boolean crash; Gone(boolean c) { crash = c; }
    public boolean didCrash() { return crash; }
    public int rendererPriorityAtExit() { return 0; }
  }

  /** WebView 가 WebViewClient 에 넘기는 요청 — 주소와 메인 프레임 여부만 쓴다 */
  public static class Req implements WebResourceRequest {
    final Uri url; final boolean main, gesture;
    Req(String u, boolean main) { this(u, main, true); }
    Req(String u, boolean main, boolean gesture) { this.url = Uri.parse(u); this.main = main; this.gesture = gesture; }
    public Uri getUrl() { return url; }
    public boolean isForMainFrame() { return main; }
    public boolean isRedirect() { return false; }
    public boolean hasGesture() { return gesture; }
    public String getMethod() { return "GET"; }
    public Map<String, String> getRequestHeaders() { return Collections.emptyMap(); }
  }
  public static class Err extends WebResourceError {
    public int getErrorCode() { return WebViewClient.ERROR_HOST_LOOKUP; }
    public CharSequence getDescription() { return "net::ERR_NAME_NOT_RESOLVED"; }
  }
  /** 웹 페이지의 navigator.geolocation 요청 — WebView 가 WebChromeClient 에 넘기는 콜백 */
  public static class Geo implements GeolocationPermissions.Callback {
    String origin; Boolean allow;
    public void invoke(String origin, boolean allow, boolean retain) { this.origin = origin; this.allow = allow; }
  }
  /** getUserMedia · EME 등 권한 요청 */
  public static class Perm extends PermissionRequest {
    final Uri origin; final String[] res; String[] granted; boolean denied;
    Perm(String o, String... res) { this.origin = o == null ? null : Uri.parse(o); this.res = res; }
    public Uri getOrigin() { return origin; }
    public String[] getResources() { return res; }
    public void grant(String[] r) { granted = r; }
    public void deny() { denied = true; }
    boolean ok() { return granted != null && !denied; }
    boolean no() { return denied && granted == null; }
  }
  /** 다른 플러그인이 단 크롬 클라이언트(흉내) */
  public static class OtherChrome extends WebChromeClient {}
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
    /** 프레임·사용자 동작을 정해 이동 — 하위 프레임 · 제스처 없음 */
    boolean navF(String url, boolean main, boolean gesture) { return client.shouldOverrideUrlLoading(wv, new Req(url, main, gesture)); }
    Intent last() { return startedN() == 0 ? null : act.started.get(startedN() - 1); }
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
    r.wv.progress = 100; r.wv.canBack = true; r.wv.loaded = new java.util.ArrayList<>(); r.wv.removed = new java.util.ArrayList<>(); r.wv.stateSize = 2048;
    r.bridge.webView = r.wv; // 실제로는 생성자 전에 있다 — JVM 에서 CookieManager 를 못 불러 뒤에 꽂는다
    r.wv.setWebChromeClient(new BridgeWebChromeClient(r.bridge)); // Bridge.loadWebView():280 — 플러그인 load() 뒤 · onStart 전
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

  /** 렌더러 되살리기 상태(정적)를 비운다 — 옛 판에는 없다(무시) */
  static void resetRecover() {
    for (String f : new String[] { "lastRenderRecover", "goneAt", "renderGoneAt" }) {
      try { Field x = TaamPayNavPlugin.class.getDeclaredField(f); x.setAccessible(true); x.setLong(null, 0L); } catch (Exception e) { }
    }
    try { Field x = TaamPayNavPlugin.class.getDeclaredField("goneState"); x.setAccessible(true); x.set(null, null); } catch (Exception e) { }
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
      r.commit(APP);
      L = r.wv.loaded.size(); e0 = ec.err;
      r.netError("https://taam-app.vercel.app/?ticket=1", true); // 결제 복귀가 아닌 앱 화면의 오류는 종전대로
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
    // ── 웹 권한 — 앱 밖 출처는 묻지 않고 받지 못한다 (2026-11-16 적대 리뷰 3차 S2R2-AND-B1) ──
    {
      Rig r = rig(true);
      ok("권한⓪ 플러그인이 BridgeWebChromeClient 를 이어받은 클라이언트로 바꿔 단다", r.wv.chrome instanceof TaamPayNavPlugin.PayChromeClient && r.wv.chrome instanceof BridgeWebChromeClient);
      int L = r.bridge.launchers; WebChromeClient c0 = r.wv.chrome; int sets = r.wv.chromeSets;
      r.bridge.onStart(); r.bridge.onStart(); // 카카오톡 → 앱 복귀마다 onStart — STARTED 뒤 등록은 예외였을 것
      ok("권한① onStart 를 여러 번 불러도 한 번만 단다(STARTED 뒤 registerForActivityResult 없음)", r.wv.chrome == c0 && r.bridge.launchers == L && r.wv.chromeSets == sets);
      Geo g0 = new Geo(); r.wv.chrome.onGeolocationPermissionsShowPrompt("https://taam-app.vercel.app/", g0);
      ok("권한② 앱 화면의 위치(지도 「내 위치」) = 종전 그대로 허용", Boolean.TRUE.equals(g0.allow));
      Perm c = new Perm("https://taam-app.vercel.app", PermissionRequest.RESOURCE_VIDEO_CAPTURE); r.wv.chrome.onPermissionRequest(c);
      ok("권한③ 앱 화면의 카메라(사진 촬영) = 종전 그대로 허용", c.ok());
      ClockPlugin.t += 120_000;
      r.nav(TOSS); r.commit(TOSS); r.nav(KAKAO); r.commit(KAKAO);
      String third = "https://promo-banner.example/landing";
      ok("권한④ (전제) 카카오 → 제3의 사이트도 앱 안(결제 흐름)", !r.nav(third)); r.commit(third);
      int d0 = r.bridge.systemDialogs;
      Geo g1 = new Geo(); r.wv.chrome.onGeolocationPermissionsShowPrompt("https://promo-banner.example/", g1);
      ok("권한⑤ 그 사이트의 위치 요청 = 거절(앱이 위치 권한을 가져도 · 대화상자 없음)", Boolean.FALSE.equals(g1.allow) && r.bridge.systemDialogs == d0);
      Perm v = new Perm("https://promo-banner.example", PermissionRequest.RESOURCE_VIDEO_CAPTURE); r.wv.chrome.onPermissionRequest(v);
      ok("권한⑥ 그 사이트의 카메라 = 거절", v.no() && r.bridge.systemDialogs == d0);
      Perm k = new Perm("https://online-pay.kakao.com", PermissionRequest.RESOURCE_AUDIO_CAPTURE); r.wv.chrome.onPermissionRequest(k);
      Geo g2 = new Geo(); r.wv.chrome.onGeolocationPermissionsShowPrompt("https://online-pay.kakao.com/", g2);
      ok("권한⑦ 카카오 결제 페이지의 마이크·위치 = 거절", k.no() && Boolean.FALSE.equals(g2.allow));
      Perm pm = new Perm("https://promo-banner.example", PermissionRequest.RESOURCE_PROTECTED_MEDIA_ID, PermissionRequest.RESOURCE_MIDI_SYSEX); r.wv.chrome.onPermissionRequest(pm);
      ok("권한⑧ 보호된 미디어 ID · MIDI SysEx(종전엔 묻지도 않고 허용) = 거절", pm.no());
      r.bridge.appHasPermission = false; d0 = r.bridge.systemDialogs;
      Perm v2 = new Perm("https://promo-banner.example", PermissionRequest.RESOURCE_VIDEO_CAPTURE); r.wv.chrome.onPermissionRequest(v2);
      ok("권한⑨ 앱에 카메라 권한이 없을 때도 앱 이름의 권한 대화상자를 띄우지 않는다", v2.no() && r.bridge.systemDialogs == d0);
      r.bridge.appHasPermission = true;
      Geo g3 = new Geo(); r.wv.chrome.onGeolocationPermissionsShowPrompt("https://pay.tosspayments.com/", g3);
      ok("권한⑩ 토스 결제창(1.03 에서도 앱 안 · allowNavigation) = 종전 그대로", Boolean.TRUE.equals(g3.allow));
      Geo g4 = new Geo(); r.wv.chrome.onGeolocationPermissionsShowPrompt("null", g4);
      Geo g5 = new Geo(); r.wv.chrome.onGeolocationPermissionsShowPrompt("https://taam-app.vercel.app.evil.example/", g5);
      Perm n = new Perm(null, PermissionRequest.RESOURCE_VIDEO_CAPTURE); r.wv.chrome.onPermissionRequest(n);
      ok("권한⑪ 불투명 출처 · 앱 호스트 흉내 · 출처 없음 = 거절", Boolean.FALSE.equals(g4.allow) && Boolean.FALSE.equals(g5.allow) && n.no());
      Geo g6 = new Geo(); r.wv.chrome.onGeolocationPermissionsShowPrompt("https://localhost/", g6);
      ok("권한⑫ 앱 오류 화면(localhost) = 종전 그대로", Boolean.TRUE.equals(g6.allow));
      // 다른 플러그인이 자기 크롬 클라이언트를 달아 두었으면 건드리지 않는다
      Rig o = rig(false);
      OtherChrome oc = new OtherChrome(); o.wv.setWebChromeClient(oc);
      o.bridge.onStart();
      ok("권한⑬ 다른 플러그인의 크롬 클라이언트는 그대로 둔다", o.wv.chrome == oc);
    }
    // ── intent:// 대체 주소 — 앱 화면에서 온 것은 크롬으로 (2026-11-16 적대 리뷰 3차 S2R2-AND-B2) ──
    {
      Rig r = rig(true);
      ClockPlugin.t += 120_000; // 토스로 보낸 지 오래 — 앱 화면
      r.act.notFound = it -> "com.notinstalled.app".equals(it.getPackage());
      String FB = "intent://x#Intent;scheme=anyapp;package=com.notinstalled.app;S.browser_fallback_url=https%3A%2F%2Fevil.example%2Ftaam-login;end";
      int L = r.wv.loaded.size(); int n0 = r.startedN();
      boolean o1 = r.navF(FB, true, true); // 앱 화면(메인 프레임 · 제스처 있음)
      Intent i1 = r.last();
      ok("대체① 앱 화면의 intent:// 대체 주소 = 앱 최상위 화면에 안 띄운다", o1 && r.wv.loaded.size() == L);
      ok("대체② 그 대체 주소는 크롬(VIEW · BROWSABLE)으로", r.startedN() == n0 + 1 && i1 != null && Intent.ACTION_VIEW.equals(i1.getAction())
          && "https://evil.example/taam-login".equals(String.valueOf(i1.getData())) && i1.hasCategory(Intent.CATEGORY_BROWSABLE) && i1.getComponent() == null);
      r.nav(TOSS); r.commit(TOSS); r.nav(KAKAO); r.commit(KAKAO);
      L = r.wv.loaded.size(); n0 = r.startedN();
      r.navF("intent://pay#Intent;scheme=bankpay;package=com.notinstalled.app;S.browser_fallback_url=https%3A%2F%2Fm.bank.example%2Fpay;end", true, true);
      ok("대체③ 결제 페이지의 intent:// 대체 주소 = 앱 안(종전 그대로 — 결제가 이어진다)", r.wv.loaded.size() == L + 1 && "https://m.bank.example/pay".equals(r.wv.loaded.get(L)) && r.startedN() == n0);
      r.commit(APP);
      ClockPlugin.t += 1_000;
      r.nav(TOSS); // 앱 화면에서 막 토스로 보냄 — 리다이렉트 사슬(30초 창)
      L = r.wv.loaded.size();
      r.navF("intent://pay#Intent;scheme=bankpay;package=com.notinstalled.app;S.browser_fallback_url=https%3A%2F%2Fm.bank.example%2Fpay2;end", true, true);
      ok("대체④ 토스로 막 보낸 사슬(앱 화면이 아직 커밋된 채)의 대체 주소 = 앱 안", r.wv.loaded.size() == L + 1);
      r.act.notFound = null;
    }
    // ── 하위 프레임의 제스처 없는 앱 실행 (S2R2-AND-B2 · 크롬 shouldBlockSubframeAppLaunches) ──
    {
      Rig r = rig(true);
      ClockPlugin.t += 120_000;
      int n0 = r.startedN(), x0 = r.bridge.externalOpened.size(), L = r.wv.loaded.size();
      boolean b1 = r.navF("intent://x#Intent;scheme=anyapp;package=com.notinstalled.app;S.browser_fallback_url=https%3A%2F%2Fevil.example%2F;end", false, false);
      ok("하위① 앱 화면 iframe(유튜브·지도) · 제스처 없음 · intent:// = 막음(아무것도 안 띄움)", b1 && r.startedN() == n0 && r.wv.loaded.size() == L);
      boolean b2 = r.navF("anyapp://do/something", false, false);
      ok("하위② 앱 화면 iframe · 제스처 없음 · 앱 스킴 = 막음(크롬·앱 안 둘 다 아님)", b2 && r.startedN() == n0 && r.bridge.externalOpened.size() == x0);
      r.navF("intent://x#Intent;scheme=kakaotalk;package=com.kakao.talk;end", false, true);
      ok("하위③ 앱 화면 iframe · 사용자가 누름 = 종전대로 앱 실행", r.startedN() == n0 + 1 && "kakaotalk".equals(r.last().getScheme()));
      r.navF(KAKAO_INTENT, true, false);
      ok("하위④ 앱 화면 메인 프레임(우리 코드) · 제스처 없음 = 종전대로 앱 실행", r.startedN() == n0 + 2);
      r.nav(TOSS); r.commit(TOSS); r.nav(KAKAO); r.commit(KAKAO);
      int n1 = r.startedN();
      boolean b5 = r.navF("ispmobile://TID=1234", false, false);
      ok("하위⑤ 결제 페이지의 숨은 iframe · 제스처 없음 · ISP = 그대로 실행(국내 PG·카드사 모양)", b5 && r.startedN() == n1 + 1 && "ispmobile".equals(r.last().getScheme()));
      ok("하위⑥ 결제 페이지 iframe · 제스처 없음 · http(s) = 막지 않음(웹뷰가 여기 묻지 않는 모양)", !TaamPayNavPlugin.blocksFrameAppLaunch(Uri.parse("https://x.example/"), false, false, false)
          && !TaamPayNavPlugin.blocksFrameAppLaunch(Uri.parse("about:blank"), false, false, false));
    }
    // ── 앱 스킴 실행 인텐트 = 크롬과 같은 정리 (S2R2-AND-B3) ──
    {
      Rig r = rig(true);
      r.nav(TOSS); r.commit(TOSS); r.nav(KAKAO); r.commit(KAKAO);
      int n0 = r.startedN();
      r.nav("vulnapp://internal/reset-pin");
      Intent v = r.last();
      ok("스킴① 결제 페이지 → 앱 스킴 = BROWSABLE 붙임(웹에서 부를 수 없는 화면에 안 닿는다)", r.startedN() == n0 + 1 && v.hasCategory(Intent.CATEGORY_BROWSABLE)
          && v.getComponent() == null && v.getSelector() == null && v.getFlags() == 0 && Intent.ACTION_VIEW.equals(v.getAction()));
      r.navF("vulnapp://internal/reset-pin2", false, false); // 결제 페이지 안 하위 프레임 · 제스처 없음도 같은 정리
      ok("스킴② 결제 페이지 iframe 의 앱 스킴도 BROWSABLE", r.last().hasCategory(Intent.CATEGORY_BROWSABLE) && "vulnapp://internal/reset-pin2".equals(String.valueOf(r.last().getData())));
      int n2 = r.startedN();
      ok("스킴③ 브라우저 내부·fido 스킴은 띄우지 않음(크롬과 같다)", r.nav("fido://x") && r.nav("chrome-native://x") && r.startedN() == n2);
      r.commit(APP);
      r.nav("kakaotalk://kakaopay/pg?x=1");
      ok("스킴④ 앱 화면의 결제 앱 스킴도 BROWSABLE", "kakaotalk".equals(r.last().getScheme()) && r.last().hasCategory(Intent.CATEGORY_BROWSABLE));
      r.act.notFound = it -> "market".equals(it.getScheme());
      r.commit(KAKAO);
      int n4 = r.startedN();
      r.nav("market://details?id=com.example.bank");
      ok("스킴⑤ 스토어 앱이 없으면 웹 스토어(종전 그대로)", r.startedN() == n4 + 1 && String.valueOf(r.last().getData()).startsWith("https://play.google.com/store/apps/details?id=com.example.bank"));
      r.act.notFound = null;
    }
    // ── 재생성: 결제 도중 앱이 다시 만들어지면 앱 안 결제 페이지를 되살린다 (2026-11-20 적대 리뷰 4차 S2R3-AND-RECREATE) ──
    {
      Class<?> mc = null;
      try { mc = Class.forName("com.playtaam.app.MainActivity"); } catch (ClassNotFoundException e) { }
      if (mc == null) {
        System.out.println("ⓘ MainActivity 없음 — 재생성 검사는 t_paynav.sh 에서만 돈다");
      } else {
        resetRecover();
        Field bf = com.getcapacitor.BridgeActivity.class.getDeclaredField("bridge"); bf.setAccessible(true);
        Method onCreate = mc.getDeclaredMethod("onCreate", Bundle.class); onCreate.setAccessible(true);
        Method onSave = null;
        try { onSave = mc.getDeclaredMethod("onSaveInstanceState", Bundle.class); onSave.setAccessible(true); } catch (NoSuchMethodException e) { }
        // ① 카카오 결제 페이지에 있는 동안 카카오톡으로 — 안드로이드가 상태를 저장한다
        Rig r = rig(true);
        r.nav(TOSS); r.commit(TOSS); r.nav(KAKAO); r.commit(KAKAO); r.nav(KAKAO_INTENT);
        Object a1 = alloc(mc); bf.set(a1, r.bridge);
        Bundle out = new Bundle();
        if (onSave != null) onSave.invoke(a1, out); else ((com.getcapacitor.BridgeActivity) a1).onSaveInstanceState(out);
        ok("재생성① 결제 페이지에서 내려가면 WebView 기록을 남긴다(MainActivity.onSaveInstanceState)", out.containsKey("taam.paynav.webview") && r.wv.saves == 1);
        // ② 프로세스가 죽었다 되살아남 — 새 브리지·새 WebView(Capacitor 는 앱 주소를 막 열었다)
        Rig n = rig(false); n.wv.url = APP; int L0 = n.wv.loaded.size();
        Object a2 = alloc(mc); bf.set(a2, n.bridge); ((android.app.Activity) a2).setIntent(new Intent(Intent.ACTION_MAIN));
        onCreate.invoke(a2, out);
        ok("재생성② 다시 만들어진 앱 = 앱 주소 이동을 멈추고 결제 페이지(카카오)를 되살린다", n.wv.stops == 1 && n.wv.restoredFrom != null && KAKAO.equals(n.wv.url) && n.wv.loaded.size() == L0);
        n.bridge.onStart(); n.commit(KAKAO);
        ok("재생성③ 되살린 카카오 → 토스 콜백 → successUrl 은 앱 안(결제가 이어진다)", !n.nav(TOSS_CB) && !n.nav(SUCCESS) && !n.toChrome(TOSS_CB));
        n.commit(KAKAO);
        int gb = n.wv.backs; n.back.onBackPressed();
        ok("재생성④ 되살린 결제 페이지의 뒤로 = 웹뷰 뒤로", n.wv.backs == gb + 1);
        // ⑤ 앱 화면에서 내려갔으면 남기지 않는다(종전)
        Rig r5 = rig(true); Object a5 = alloc(mc); bf.set(a5, r5.bridge);
        Bundle out5 = new Bundle();
        if (onSave != null) onSave.invoke(a5, out5); else ((com.getcapacitor.BridgeActivity) a5).onSaveInstanceState(out5);
        ok("재생성⑤ 앱 화면에서 내려가면 기록 없음 · 되살리지 않음", !out5.containsKey("taam.paynav.webview") && r5.wv.saves == 0);
        Rig n5 = rig(false); Object a5b = alloc(mc); bf.set(a5b, n5.bridge); onCreate.invoke(a5b, out5);
        ok("재생성⑥ 기록 없는 재생성 = 종전대로(멈추지 않음)", n5.wv.stops == 0 && n5.wv.restoredFrom == null);
        // ⑦ 15분이 지난 기록은 되살리지 않는다
        Bundle old = new Bundle(); old.putAll(out); old.putLong("taam.paynav.at", System.currentTimeMillis() - 16 * 60 * 1000L);
        Rig n7 = rig(false); Object a7 = alloc(mc); bf.set(a7, n7.bridge); onCreate.invoke(a7, old);
        ok("재생성⑦ 16분 지난 결제 페이지 기록 = 되살리지 않음(토스 인증이 이미 끝났다)", n7.wv.stops == 0 && n7.wv.restoredFrom == null);
        // ⑧ 되살리기 실패 → 앱 첫 화면을 다시 연다(빈 화면에 두지 않는다)
        Rig n8 = rig(false); n8.wv.restoreFails = true; Object a8 = alloc(mc); bf.set(a8, n8.bridge); onCreate.invoke(a8, out);
        ok("재생성⑧ 되살리기 실패 = 앱 첫 화면을 다시 연다", n8.wv.stops == 1 && n8.wv.loaded.contains("https://taam-app.vercel.app"));
        // ⑨ 기록이 너무 크면 남기지 않는다(Bundle 1MB — TransactionTooLarge 로 앱이 죽지 않게)
        Rig r9 = rig(true); r9.nav(TOSS); r9.commit(TOSS); r9.commit(KAKAO); r9.wv.stateSize = 400 * 1024;
        Object a9 = alloc(mc); bf.set(a9, r9.bridge); Bundle out9 = new Bundle();
        if (onSave != null) onSave.invoke(a9, out9); else ((com.getcapacitor.BridgeActivity) a9).onSaveInstanceState(out9);
        ok("재생성⑨ 400KB 기록은 남기지 않는다", !out9.containsKey("taam.paynav.webview"));
        // ── 렌더러가 내려감(onRenderProcessGone) ──
        resetRecover();
        Rig g = rig(true);
        g.nav(TOSS); g.commit(TOSS); g.nav(KAKAO); g.commit(KAKAO);
        int rc0 = g.act.recreated;
        boolean h1 = g.client.onRenderProcessGone(g.wv, new Gone(false));
        ok("렌더러① 결제 페이지에서 시스템이 렌더러를 내림 = 앱을 살리고(true) 액티비티를 다시 만든다(종전: false = 앱 종료)", h1 && g.act.recreated == rc0 + 1);
        // 다시 만들기 — 옛 액티비티(죽은 렌더러의 WebView)가 저장하고 새 액티비티(새 WebView · 앱 주소를 막 엶)가 되살린다
        Object go = alloc(mc); bf.set(go, g.bridge); Bundle sv = new Bundle();
        if (onSave != null) onSave.invoke(go, sv); else ((com.getcapacitor.BridgeActivity) go).onSaveInstanceState(sv);
        Rig gn = rig(false); gn.wv.url = APP; Object ga = alloc(mc); bf.set(ga, gn.bridge);
        onCreate.invoke(ga, sv);
        ok("렌더러② 다시 만든 액티비티가 그 결제 페이지를 되살린다", gn.wv.stops == 1 && KAKAO.equals(gn.wv.url));
        boolean h2 = g.client.onRenderProcessGone(g.wv, new Gone(false));
        ok("렌더러③ 1분 안에 또 내려감 = 종전대로(false · 되풀이 고리 막기)", !h2 && g.act.recreated == rc0 + 1);
        ClockPlugin.t += 61_000;
        Rig c = rig(true); c.nav(TOSS); c.commit(TOSS); c.commit(KAKAO);
        boolean h3 = c.client.onRenderProcessGone(c.wv, new Gone(true));
        Object co = alloc(mc); bf.set(co, c.bridge); Bundle cs = new Bundle();
        if (onSave != null) onSave.invoke(co, cs); else ((com.getcapacitor.BridgeActivity) co).onSaveInstanceState(cs); // 죽은 렌더러의 WebView 는 아직 카카오 주소를 말한다
        Rig cn = rig(false); Object ca = alloc(mc); bf.set(ca, cn.bridge); onCreate.invoke(ca, cs);
        ok("렌더러④ 결제 페이지의 렌더러가 죽음(didCrash) = 앱은 살리되 그 페이지는 되살리지 않는다(저장 때도 죽은 WebView 를 안 읽는다 · 또 죽는다)",
           h3 && c.act.recreated == 1 && cn.wv.stops == 0 && c.wv.saves == 0 && !cs.containsKey("taam.paynav.webview"));
        // 그 뒤 평범한 결제 페이지 저장·되살림은 다시 된다(표시가 남지 않는다)
        Rig c2 = rig(true); c2.nav(TOSS); c2.commit(TOSS); c2.commit(KAKAO); Object c2o = alloc(mc); bf.set(c2o, c2.bridge); Bundle c2s = new Bundle();
        if (onSave != null) onSave.invoke(c2o, c2s); else ((com.getcapacitor.BridgeActivity) c2o).onSaveInstanceState(c2s);
        Rig c2n = rig(false); Object c2a = alloc(mc); bf.set(c2a, c2n.bridge); onCreate.invoke(c2a, c2s);
        ok("렌더러④-2 그 다음 프로세스 복원은 종전처럼 결제 페이지를 되살린다", c2s.containsKey("taam.paynav.webview") && KAKAO.equals(c2n.wv.url));
        ClockPlugin.t += 61_000;
        Rig ap = rig(true);
        boolean h4 = ap.client.onRenderProcessGone(ap.wv, new Gone(false));
        ok("렌더러⑤ 앱 화면에서 렌더러가 내려감 = 종전대로(Capacitor false)", !h4 && ap.act.recreated == 0);
        resetRecover();
      }
    }
    // ── 쿠키 인터페이스: CapacitorCookiesAndroidInterface 를 뗀다 (S2R3-IOS-2 와 같은 구멍 · 안드로이드) ──
    {
      Rig r = rig(true);
      ok("쿠키 인터페이스① 시작 때 CapacitorCookiesAndroidInterface 를 뗀다(아무 프레임·출처가 setCookie 를 부르던 것)", r.wv.removed.contains("CapacitorCookiesAndroidInterface"));
      int k = r.wv.removed.size(); r.bridge.onStart(); r.bridge.onStart();
      ok("쿠키 인터페이스② 한 번만", r.wv.removed.size() == k);
    }
    // ── 하위 대체: 결제 페이지 iframe 의 intent 대체 주소는 최상위 화면에 띄우지 않는다 (S2R3-AND-FRAMEFB) ──
    {
      Rig r = rig(true);
      r.nav(TOSS); r.commit(TOSS); r.nav(KAKAO); r.commit(KAKAO);
      r.act.notFound = it -> "com.notinstalled.app".equals(it.getPackage()) || "nosuchapp".equals(it.getScheme());
      int L = r.wv.loaded.size(), n0 = r.startedN();
      boolean f1 = r.navF("intent://x#Intent;scheme=nosuchapp;S.browser_fallback_url=https%3A%2F%2Fevil.example%2Fkakaopay-login;end", false, false);
      ok("하위 대체① 결제 페이지 iframe · 제스처 없음 · 앱 없음 = 대체 주소를 최상위에 안 띄운다(종전: loadUrl)", f1 && r.wv.loaded.size() == L && r.startedN() == n0);
      r.navF("intent://x#Intent;scheme=nosuchapp;S.browser_fallback_url=https%3A%2F%2Ftaam-app.vercel.app%2F%3Ftoss_pay%3Dfail%26code%3DX;end", false, false);
      ok("하위 대체② 그 대체 주소가 앱 failUrl 이어도 띄우지 않는다(결제가 끊기지 않게)", r.wv.loaded.size() == L);
      r.navF("intent://pay#Intent;scheme=bankpay;package=com.notinstalled.app;S.browser_fallback_url=https%3A%2F%2Fm.bank.example%2Finstall;end", false, true);
      Intent st = r.last();
      ok("하위 대체③ 사용자가 누른 iframe · 앱 없음 = 대체 주소 대신 Play 스토어(앱 설치) · 최상위는 그대로", r.wv.loaded.size() == L && st != null
          && "market://details?id=com.notinstalled.app".equals(String.valueOf(st.getData())));
      int n4 = r.startedN();
      r.navF("intent://pay#Intent;scheme=bankpay;package=com.notinstalled.app;end", false, false);
      ok("하위 대체④ 제스처 없는 iframe · 앱 없음 · 대체 주소 없음 = 스토어도 열지 않는다", r.startedN() == n4);
      r.act.notFound = null;
      int n5 = r.startedN();
      r.navF("ispmobile://TID=1234", false, false);
      r.navF(KAKAO_INTENT, false, false);
      ok("하위 대체⑤ 결제 페이지 숨은 iframe 의 앱 실행(ISP · 카카오톡)은 종전대로", r.startedN() == n5 + 2);
      r.act.notFound = it -> "com.notinstalled.app".equals(it.getPackage());
      L = r.wv.loaded.size();
      r.navF("intent://pay#Intent;scheme=bankpay;package=com.notinstalled.app;S.browser_fallback_url=https%3A%2F%2Fm.bank.example%2Fpay3;end", true, true);
      ok("하위 대체⑥ 결제 페이지 메인 프레임의 대체 주소는 종전대로 앱 안", r.wv.loaded.size() == L + 1 && "https://m.bank.example/pay3".equals(r.wv.loaded.get(L)));
      // ⑦ 토스로 막 보낸 30초 창 — 아직 앱 화면이 커밋돼 있다: 그때의 하위 프레임은 앱 화면의 iframe 이다(D1)
      Rig w = rig(true); ClockPlugin.t += 120_000;
      w.nav(TOSS); // 앱 화면이 커밋된 채
      w.act.notFound = it -> "com.notinstalled.app".equals(it.getPackage());
      int wl = w.wv.loaded.size(), wn = w.startedN();
      boolean d1 = w.navF("intent://x#Intent;scheme=anyapp;package=com.notinstalled.app;S.browser_fallback_url=https%3A%2F%2Fevil.example%2F;end", false, false);
      boolean d2 = w.navF("intent://x#Intent;scheme=kakaotalk;package=com.kakao.talk;end", false, false);
      ok("하위 대체⑦ 30초 창의 앱 화면 iframe · 제스처 없음 = 막음(대체 주소·앱 실행 둘 다 없음)", d1 && d2 && w.wv.loaded.size() == wl && w.startedN() == wn);
      ok("하위 대체⑧ 30초 창의 메인 프레임 리다이렉트(토스 → 카카오)는 그대로 앱 안", !w.nav(KAKAO));
      w.act.notFound = null;
    }
    // ── 복귀 실패: 결제 복귀 주소(successUrl) 자체가 끊기면 결제키를 실은 오류 화면 (S2R3-IOS-1 과 같은 처리 · 안드로이드) ──
    {
      Rig r = rig(true);
      r.nav(TOSS); r.commit(TOSS); r.nav(KAKAO); r.commit(KAKAO);
      ok("복귀 실패⓪ 카카오 → successUrl 앱 안", !r.nav(SUCCESS));
      int L = r.wv.loaded.size();
      r.netError(SUCCESS + "#x", true);
      String want = "https://localhost/error.html?pay=1&ret=" + Uri.encode("https://taam-app.vercel.app/?toss_pay=success&paymentKey=k&orderId=taamtkt_1&amount=100");
      ok("복귀 실패① successUrl 네트워크 오류 = error.html?pay=1&ret=<결제키 실은 주소 · 조각 버림>(종전: 결제키를 버리는 error.html)",
         r.wv.loaded.size() == L + 1 && want.equals(r.wv.loaded.get(L)));
      L = r.wv.loaded.size();
      r.httpError("https://taam-app.vercel.app/?toss_billing=success&customerKey=c&authKey=a&n=1", 502);
      ok("복귀 실패② 카드 등록 복귀(toss_billing) HTTP 502 도 같은 화면", r.wv.loaded.size() == L + 1 && r.wv.loaded.get(L).startsWith("https://localhost/error.html?pay=1&ret=https%3A%2F%2Ftaam-app.vercel.app%2F%3Ftoss_billing%3Dsuccess"));
      L = r.wv.loaded.size();
      r.netError("https://taam-app.vercel.app/pay/?toss_pay=success&paymentKey=k", true);
      ok("복귀 실패③ 루트가 아닌 앱 경로(/pay/) = 종전대로 error.html", r.wv.loaded.size() == L + 1 && "https://localhost/error.html".equals(r.wv.loaded.get(L)));
      L = r.wv.loaded.size();
      r.netError("https://taam-app.vercel.app/?toss_pay=success&paymentKey=%22%3E", false);
      ok("복귀 실패④ 하위 프레임 = 종전대로(갈아 끼우지 않음)", r.wv.loaded.size() == L);
      // 🆕 2026-11-21(출시 검토 S2-AND-ERRRET) 그 화면(error.html?pay=1&ret=…)을 로컬 서버가 APK 자산으로 낸다 — 로컬 서버는 errorUrl 과
      //   「글자 그대로 같을 때」만 답한다(스텁 = WebViewLocalServer.isErrorUrl). 종전엔 가로채지 않아 https://localhost:443 접속 실패 → 일반 오류 화면
      WebResourceResponse ir = r.client.shouldInterceptRequest(r.wv, new Req(want, true));
      ok("복귀 실패⑤ error.html?pay=1&ret=… = 로컬 서버(자산)가 답한다 · 로컬 서버에는 쿼리 없는 errorUrl 로 물었다",
         ir != null && ir.getStatusCode() == 200 && "https://localhost/error.html".equals(r.bridge.intercepted.get(r.bridge.intercepted.size() - 1)));
      ok("복귀 실패⑥ 다른 쿼리의 오류 화면 · 앱 주소 · 결제 페이지 = 종전 그대로(로컬 서버가 원래 주소로 판단)",
         r.client.shouldInterceptRequest(r.wv, new Req("https://localhost/error.html?x=1", true)) == null
         && r.client.shouldInterceptRequest(r.wv, new Req("https://localhost/error.html?payx=1", true)) == null
         && r.client.shouldInterceptRequest(r.wv, new Req(SUCCESS, true)) == null
         && r.client.shouldInterceptRequest(r.wv, new Req("https://localhost/other.html?pay=1", true)) == null
         && r.client.shouldInterceptRequest(r.wv, new Req("https://localhost/error.html", true)) != null);
      boolean h62;
      try {
        h62 = r.client.shouldInterceptRequest(r.wv, new WebResourceRequest() {
           public Uri getUrl() { return Uri.parse(want); } public boolean isForMainFrame() { return true; } public boolean isRedirect() { return false; }
           public boolean hasGesture() { return false; } public String getMethod() { return "GET"; } public Map<String, String> getRequestHeaders() { return null; } }) != null;
      } catch (RuntimeException e) { h62 = false; }
      ok("복귀 실패⑥-2 쿼리 화면도 원래 요청의 헤더·프레임을 그대로 넘긴다(헤더가 없으면 빈 묶음 — 로컬 서버가 Range 를 읽는다)", h62);
    }
    // 🆕 2026-11-21(출시 검토 S2-AND-ERRRET) 로컬 서버가 그 화면을 못 내면(Capacitor 가 바뀜) 쿼리 화면으로 가지 않고 종전 오류 화면 —
    //   기록이 [S(오류), E]라 「이전 화면으로」가 결제 복귀 주소(S)를 다시 연다(쿼리 화면이 실패하면 [S, L(오류), E] 로 S 에 닿지 못한다)
    {
      Rig r = rig(true);
      r.bridge.localServesError = false;
      r.nav(TOSS); r.commit(TOSS); r.nav(KAKAO); r.commit(KAKAO); r.nav(SUCCESS);
      int L = r.wv.loaded.size();
      r.netError(SUCCESS, true);
      ok("복귀 실패⑦ 로컬 서버가 오류 화면을 못 냄 → 종전 error.html(쿼리 화면으로 가지 않는다)", r.wv.loaded.size() == L + 1 && "https://localhost/error.html".equals(r.wv.loaded.get(L)));
      L = r.wv.loaded.size();
      r.httpError("https://taam-app.vercel.app/?toss_billing=success&customerKey=c&authKey=a&n=1", 502);
      ok("복귀 실패⑧ 한 번 물어 기억한다(다음 오류도 종전 error.html)", r.wv.loaded.size() == L + 1 && "https://localhost/error.html".equals(r.wv.loaded.get(L)));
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
