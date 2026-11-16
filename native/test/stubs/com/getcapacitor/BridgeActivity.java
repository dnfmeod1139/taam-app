package com.getcapacitor;
// 컴파일 확인용 스텁 — @capacitor/android 8.6.2 · androidx 와 같은 시그니처만 (native/test/t_paynav.sh)
import android.os.Bundle;
import androidx.appcompat.app.AppCompatActivity;
public class BridgeActivity extends AppCompatActivity {
  public java.util.List<Class<? extends Plugin>> registered = new java.util.ArrayList<>();
  @Override protected void onCreate(Bundle savedInstanceState) { }
  public void registerPlugin(Class<? extends Plugin> plugin) { registered.add(plugin); }
}
