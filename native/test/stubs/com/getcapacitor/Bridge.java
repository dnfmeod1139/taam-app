package com.getcapacitor;
// 컴파일 확인용 스텁 — @capacitor/android 8.6.2 · androidx 와 같은 시그니처만 (native/test/t_paynav.sh)
import android.webkit.WebView;
import androidx.appcompat.app.AppCompatActivity;
public class Bridge {
  public AppCompatActivity activity; public WebView webView; public String appUrl, serverUrl, host;
  public java.util.List<WebViewListener> listeners = new java.util.ArrayList<>();
  public AppCompatActivity getActivity() { return activity; }
  public android.content.Context getContext() { return activity; }
  public WebView getWebView() { return webView; }
  public String getHost() { return host; }
  public String getServerUrl() { return serverUrl; }
  public String getAppUrl() { return appUrl; }
  public void addWebViewListener(WebViewListener l) { listeners.add(l); }
}
