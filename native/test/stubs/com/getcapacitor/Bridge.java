package com.getcapacitor;
// 컴파일·생명주기 확인용 스텁 — @capacitor/android 8.6.2 Bridge 의 「순서」를 그대로 옮겼다 (native/test/t_paynav.sh)
//   ① 생성자 안에서 플러그인을 만들고 load() 를 부른다      (Bridge.java:231 registerAllPlugins → PluginHandle:65·115)
//   ② Builder.create() 가 생성 직후 리스너 목록을 갈아 끼운다 (Bridge.java:1611 → 1629 setWebViewListeners(빌더 목록))
//      ⇒ load() 에서 addWebViewListener 한 리스너는 버려진다. 2026-11-16 TaamPayNav 가 이것을 밟았다.
//   ③ onStart() 가 플러그인마다 handleOnStart() 를 부른다   (Bridge.java:1344)
//   ④ launchIntent: 플러그인 shouldOverrideLoad 먼저, 아니면 앱 호스트·allowNavigation 만 앱 안,
//      나머지는 ACTION_VIEW(크롬) — 여기서는 externalOpened 에 적는다 (Bridge.java:389-427)
//   웹뷰는 생성자에서 null 이다 — 평범한 JVM 에는 WebView 공급자가 없어 CookieManager 를 부를 수 없다.
//   테스트는 create() 뒤에 webView 를 꽂는다.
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
  Bridge(AppCompatActivity activity, List<Class<? extends Plugin>> classes) {
    this.activity = activity;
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
  List<WebViewListener> getWebViewListeners() { return webViewListeners; } //               Bridge.java:1473
  void setWebViewListeners(List<WebViewListener> l) { this.webViewListeners = l; } //        Bridge.java:1477
  public void addWebViewListener(WebViewListener l) { webViewListeners.add(l); } //          Bridge.java:1497
  public void removeWebViewListener(WebViewListener l) { webViewListeners.remove(l); }
  public void onStart() { for (Plugin p : plugins.values()) p.handleOnStart(); } //          Bridge.java:1344
  public Plugin getPlugin(Class<? extends Plugin> c) { return plugins.get(c.getName()); }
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
