package com.playtaam.app;
// 결제 내비게이션 생명주기 회귀 — Capacitor 의 실제 순서(스텁 Bridge 가 옮겨 둔 것) 위에서 플러그인을 돌린다.
//   native/test/t_paynav.sh 가 android-all 로 컴파일·실행한다.
//
//   2026-11-16 적대 리뷰(S2-NATIVE-1): load() 에서 단 WebViewListener 는 Bridge.Builder.create() 가
//   목록을 갈아 끼워 버려졌다 → ① 결제 페이지의 뒤로 버튼이 한 번도 안 켜졌고 ② 「토스로 보냄」 표시가
//   앱 화면으로 돌아와도 안 지워져(카카오 → 토스 이동마다 새로 찍혀) 돌아온 직후 ~30초 동안 앱 화면의
//   외부 링크(구글 지도 등)가 크롬이 아니라 TAAM 웹뷰 안에 갇혔다(뒤로도 못 나옴).
//   아래 「사슬」 검사들은 옛 판에서 ❌ 다.
import android.content.Intent;
import android.net.Uri;
import android.webkit.WebView;
import androidx.activity.OnBackPressedDispatcher;
import androidx.appcompat.app.AppCompatActivity;
import com.getcapacitor.Bridge;
import com.getcapacitor.BridgeWebViewClient;
import java.lang.reflect.Field;
import java.util.List;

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
    boolean nav(String url) { return client.shouldOverrideUrlLoading(wv, Uri.parse(url)); }
    boolean toChrome(String url) { return bridge.externalOpened.contains(Uri.parse(url)); }
  }

  static Rig rig(boolean start) throws Exception {
    Rig r = new Rig();
    r.act = alloc(AppCompatActivity.class);
    r.bridge = new Bridge.Builder(r.act).addPlugin(ClockPlugin.class).create(); // 생성자 안 load() → 목록 교체
    r.wv = alloc(FakeWebView.class);
    r.wv.progress = 100; r.wv.canBack = true; r.wv.loaded = new java.util.ArrayList<>();
    r.bridge.webView = r.wv; // 실제로는 생성자 전에 있다 — JVM 에서 CookieManager 를 못 불러 뒤에 꽂는다
    r.client = new BridgeWebViewClient(r.bridge);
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
