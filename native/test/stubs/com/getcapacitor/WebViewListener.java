package com.getcapacitor;
// 컴파일 확인용 스텁 — @capacitor/android 8.6.2 WebViewListener 와 같은 시그니처만
import android.webkit.RenderProcessGoneDetail;
import android.webkit.WebView;
public abstract class WebViewListener {
  public void onPageLoaded(WebView webView) {}
  public void onReceivedError(WebView webView) {}
  public void onReceivedHttpError(WebView webView) {}
  public void onPageStarted(WebView webView) {}
  public boolean onRenderProcessGone(WebView webView, RenderProcessGoneDetail detail) { return false; }
  public void onPageCommitVisible(WebView view, String url) {}
}
