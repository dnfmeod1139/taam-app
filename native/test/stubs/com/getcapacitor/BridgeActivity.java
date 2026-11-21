package com.getcapacitor;
// 컴파일·생명주기 확인용 스텁 — @capacitor/android 8.6.2 · androidx 와 같은 시그니처만 (native/test/t_paynav.sh)
//   onCreate 는 실제 BridgeActivity 처럼 「그 순간의 getIntent()」를 브리지에 넘긴다 — 실제로는
//   Bridge 생성자(intentUri = getIntent().getData()) · load() → onNewIntent(getIntent()) → @capacitor/app
//   appUrlOpen(BridgeActivity.java:42·51). 여기서는 seenIntent 에 적는다(다시 만들어진 앱의 옛 링크 재전송 확인용).
import android.content.Intent;
import android.os.Bundle;
import androidx.appcompat.app.AppCompatActivity;
//   getBridge · onSaveInstanceState 는 실제(BridgeActivity.java:61·66)와 같은 시그니처 — 테스트가 bridge 를 꽂는다(실제로는 load() 가 만든다).
public class BridgeActivity extends AppCompatActivity {
  public java.util.List<Class<? extends Plugin>> registered = new java.util.ArrayList<>();
  public Intent seenIntent;
  protected Bridge bridge;
  public Bundle savedSeen;
  @Override protected void onCreate(Bundle savedInstanceState) { seenIntent = getIntent(); }
  public Bridge getBridge() { return this.bridge; }
  @Override public void onSaveInstanceState(Bundle outState) { savedSeen = outState; } // 실제: super(창 상태) + bridge.saveInstanceState(마지막 플러그인 호출)
  public void registerPlugin(Class<? extends Plugin> plugin) { if (registered == null) registered = new java.util.ArrayList<>(); registered.add(plugin); }
}
