package com.getcapacitor;
// 컴파일·생명주기 확인용 스텁 — @capacitor/android 8.6.2 Bridge 의 「순서」를 그대로 옮겼다 (native/test/t_paynav.sh)
//   ① 생성자 안에서 플러그인을 만들고 load() 를 부른다      (Bridge.java:231 registerAllPlugins → PluginHandle:65·115)
//   ② Builder.create() 가 생성 직후 리스너 목록을 갈아 끼운다 (Bridge.java:1611 → 1629 setWebViewListeners(빌더 목록))
//      ⇒ load() 에서 addWebViewListener 한 리스너는 버려진다. 2026-11-16 TaamPayNav 가 이것을 밟았다.
//   ③ onStart() 가 플러그인마다 handleOnStart() 를 부른다   (Bridge.java:1344)
//   ④ launchIntent: 플러그인 shouldOverrideLoad 먼저, 아니면 앱 호스트·allowNavigation 만 앱 안,
//      나머지는 ACTION_VIEW(크롬) — 여기서는 externalOpened 에 적는다 (Bridge.java:389-427)
//   ⑤ WebViewClient 는 생성자 맨 앞에서 만들고(Bridge.java:209) 플러그인 load() 뒤 loadWebView() 가 WebView 에 단다
//      (:281) — load() 에서 setWebViewClient 로 바꾼 것이 그대로 쓰인다. errorPath = error.html (capacitor.config.json)
//   ⑥ loadWebView() 가 webView.setWebChromeClient(new BridgeWebChromeClient(this)) — 플러그인 load() 뒤(:280).
//      BridgeWebChromeClient 생성자는 registerForActivityResult 를 부른다 — STARTED 뒤면 예외(:1008 · androidx).
//      스텁은 onStart() 가 handleOnStart 를 다 부른 뒤(onActivityPostStarted) STARTED 로 본다.
//   웹뷰는 생성자에서 null 이다 — 평범한 JVM 에는 WebView 공급자가 없어 CookieManager 를 부를 수 없다.
//   테스트는 create() 뒤에 webView 를 꽂고 기본 크롬 클라이언트를 단다(loadWebView 의 그 줄).
import android.net.Uri;
import android.webkit.WebView;
import androidx.appcompat.app.AppCompatActivity;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
public class Bridge {
  public AppCompatActivity activity; public WebView webView;
  public String appUrl = "https://taam-app.vercel.app", serverUrl = "https://taam-app.vercel.app", host = "localhost";
  public List<Uri> externalOpened = new ArrayList<>();
  private List<WebViewListener> webViewListeners = new ArrayList<>(); //  Bridge.java:164
  private final Map<String, Plugin> plugins = new LinkedHashMap<>();
  private BridgeWebViewClient webViewClient; //                                                Bridge.java:131
  public String errorPath = "error.html"; //                                                  capacitor.config.json server.errorPath
  Bridge(AppCompatActivity activity, List<Class<? extends Plugin>> classes) {
    this.activity = activity;
    this.webViewClient = new BridgeWebViewClient(this); //                                    Bridge.java:209 (플러그인보다 먼저)
    for (Class<? extends Plugin> c : classes) { //                        registerAllPlugins → new PluginHandle → load()
      try {
        Plugin p = c.getDeclaredConstructor().newInstance();
        p.setBridge(this);
        p.load();
        plugins.put(c.getName(), p);
      } catch (ReflectiveOperationException e) { throw new RuntimeException(e); }
    }
  }
  public AppCompatActivity getActivity() { return activity; }
  public android.content.Context getContext() { return activity; }
  public WebView getWebView() { return webView; }
  public String getHost() { return host; }
  public String getServerUrl() { return serverUrl; }
  public String getAppUrl() { return appUrl; }
  public String getErrorUrl() { //                                                            Bridge.java:553
    if (errorPath == null || errorPath.trim().isEmpty()) return null;
    return "https://" + getHost() + "/" + errorPath;
  }
  public void reset() {} //                                                                   Bridge.java:584 (저장된 호출 비우기)
  public BridgeWebViewClient getWebViewClient() { return webViewClient; } //                  Bridge.java:1464
  public void setWebViewClient(BridgeWebViewClient client) { //                               Bridge.java:1468
    this.webViewClient = client;
    if (webView != null) webView.setWebViewClient(client);
  }
  List<WebViewListener> getWebViewListeners() { return webViewListeners; } //               Bridge.java:1473
  void setWebViewListeners(List<WebViewListener> l) { this.webViewListeners = l; } //        Bridge.java:1477
  public void addWebViewListener(WebViewListener l) { webViewListeners.add(l); } //          Bridge.java:1497
  public void removeWebViewListener(WebViewListener l) { webViewListeners.remove(l); }
  public void onStart() { for (Plugin p : plugins.values()) p.handleOnStart(); started = true; } // Bridge.java:1344
  // ── 웹 권한 흉내(BridgeWebChromeClient 스텁이 읽는다) ──
  public boolean appHasPermission = true;   // 회원이 이미 TAAM 에 위치·카메라를 허용했다(지도 「내 위치」 · 사진 촬영)
  public boolean dialogAnswer = true;        // 안드로이드 권한 대화상자에서 누를 답
  public int systemDialogs = 0, launchers = 0;
  public boolean started = false;            // 액티비티 STARTED — 이 뒤 registerForActivityResult 는 예외
  public void registerForActivityResultStub() { //                                           Bridge.java:1008
    if (started) throw new IllegalStateException("LifecycleOwner is attempting to register while current state is STARTED");
    launchers++;
  }
  public Plugin getPlugin(Class<? extends Plugin> c) { return plugins.get(c.getName()); }
  // ── 로컬 서버 흉내(WebViewLocalServer.shouldInterceptRequest) — 오류 화면은 errorUrl 과 「글자 그대로 같을 때」만 APK 자산으로 답한다
  //    (WebViewLocalServer.java:210 · 241 isErrorUrl). 그 밖은 null(= WebView 가 네트워크로). Range 헤더를 읽는다(:367 — 헤더가 null 이면 멈춘다)
  public boolean localServesError = true;            // false = 오류 화면을 못 내는 로컬 서버(Capacitor 가 바뀐 경우 흉내)
  public List<String> intercepted = new ArrayList<>();
  public android.webkit.WebResourceResponse localServerIntercept(android.webkit.WebResourceRequest req) {
    Uri u = req.getUrl();
    intercepted.add(String.valueOf(u));
    Map<String, String> h = req.getRequestHeaders();
    h.get("Range");
    if (localServesError && String.valueOf(u).equals(getErrorUrl())) {
      return new android.webkit.WebResourceResponse("text/html", "utf-8", 200, "OK", new java.util.HashMap<String, String>(),
          new java.io.ByteArrayInputStream("<html>error</html>".getBytes()));
    }
    return null;
  }
  public boolean launchIntent(Uri url) { //                                                  Bridge.java:389
    for (Plugin p : plugins.values()) {
      Boolean o = p.shouldOverrideLoad(url);
      if (o != null) return o;
    }
    if (url.getScheme().equals("data") || url.getScheme().equals("blob")) return false;
    Uri appUri = Uri.parse(appUrl);
    String h = url.getHost();
    boolean app = appUri.getHost().equals(h) && url.getScheme().equals(appUri.getScheme());
    boolean allowNav = h != null && (h.equals("tosspayments.com") || h.matches("[^.]+\\.tosspayments\\.com")); // HostMask *.tosspayments.com
    if (!app && !allowNav) { externalOpened.add(url); return true; } //                       ACTION_VIEW → 크롬
    return false;
  }
  public static class Builder {
    private final List<WebViewListener> webViewListeners = new ArrayList<>(); //             Bridge.java:1518
    private final List<Class<? extends Plugin>> plugins = new ArrayList<>();
    private final AppCompatActivity activity;
    public Builder(AppCompatActivity activity) { this.activity = activity; }
    public Builder addPlugin(Class<? extends Plugin> c) { plugins.add(c); return this; }
    public Builder addWebViewListener(WebViewListener l) { webViewListeners.add(l); return this; }
    public Bridge create() {
      Bridge bridge = new Bridge(activity, plugins); //                                       Bridge.java:1611
      bridge.setWebViewListeners(webViewListeners); //                                        Bridge.java:1629
      return bridge;
    }
  }
}
