package com.getcapacitor;
// 컴파일 확인용 스텁 — @capacitor/android 8.6.2 · androidx 와 같은 시그니처만 (native/test/t_paynav.sh)
import android.net.Uri;
import androidx.appcompat.app.AppCompatActivity;
public class Plugin {
  protected Bridge bridge;
  public void setBridge(Bridge b) { bridge = b; }
  public void load() {}
  protected void handleOnStart() {} //                    Plugin.java:979 — Bridge.onStart 가 부른다
  public android.content.Context getContext() { return bridge.getContext(); }
  public AppCompatActivity getActivity() { return bridge.getActivity(); }
  public Bridge getBridge() { return bridge; }
  public Boolean shouldOverrideLoad(Uri url) { return null; }
}
