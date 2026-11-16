package com.getcapacitor;
// 생명주기 확인용 스텁 — @capacitor/android 8.6.2 BridgeWebViewClient 가 리스너를 부르는 방식 그대로
//   (언제나 bridge.getWebViewListeners() 를 그 자리에서 읽는다 · onPageLoaded 는 진행률 100 일 때만)
import android.graphics.Bitmap;
import android.net.Uri;
import android.webkit.WebView;
public class BridgeWebViewClient {
  private final Bridge bridge;
  public BridgeWebViewClient(Bridge bridge) { this.bridge = bridge; }
  public boolean shouldOverrideUrlLoading(WebView view, Uri url) { return bridge.launchIntent(url); }
  public void onPageStarted(WebView view, String url, Bitmap favicon) {
    for (WebViewListener l : bridge.getWebViewListeners()) l.onPageStarted(view);
  }
  public void onPageCommitVisible(WebView view, String url) {
    for (WebViewListener l : bridge.getWebViewListeners()) l.onPageCommitVisible(view, url);
  }
  public void onPageFinished(WebView view, String url) {
    if (view.getProgress() == 100) for (WebViewListener l : bridge.getWebViewListeners()) l.onPageLoaded(view);
  }
}
