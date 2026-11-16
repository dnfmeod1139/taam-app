package androidx.activity;
// 컴파일 확인용 스텁 — @capacitor/android 8.6.2 · androidx 와 같은 시그니처만 (native/test/t_paynav.sh)
//   테스트는 Activity 생성자를 못 돌린다(Handler 에 Looper 가 필요) — Unsafe 로 만들므로 필드 초기화에 기대지 않는다.
//   startActivity 는 실행하지 않고 적어 둔다(결제 앱 실행 확인용).
import android.content.Intent;
import androidx.lifecycle.LifecycleOwner;
public class ComponentActivity extends android.app.Activity implements LifecycleOwner {
  private OnBackPressedDispatcher d;
  public java.util.List<Intent> started;
  public final OnBackPressedDispatcher getOnBackPressedDispatcher() { if (d == null) d = new OnBackPressedDispatcher(); return d; }
  @Override public void startActivity(Intent intent) { if (started == null) started = new java.util.ArrayList<>(); started.add(intent); }
}
