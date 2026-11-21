package androidx.activity;
// 컴파일 확인용 스텁 — @capacitor/android 8.6.2 · androidx 와 같은 시그니처만 (native/test/t_paynav.sh)
//   테스트는 Activity 생성자를 못 돌린다(Handler 에 Looper 가 필요) — Unsafe 로 만들므로 필드 초기화에 기대지 않는다.
//   startActivity 는 실행하지 않고 적어 둔다(결제 앱 실행 확인용).
import android.content.Intent;
import androidx.lifecycle.LifecycleOwner;
public class ComponentActivity extends android.app.Activity implements LifecycleOwner {
  private OnBackPressedDispatcher d;
  public java.util.List<Intent> started;
  /** 이 인텐트를 받을 앱이 없다고 칠 조건 — 테스트가 정한다(없으면 언제나 실행됨) */
  public java.util.function.Predicate<Intent> notFound;
  public final OnBackPressedDispatcher getOnBackPressedDispatcher() { if (d == null) d = new OnBackPressedDispatcher(); return d; }
  /** Activity.recreate() — 다시 만들라고 한 횟수만 센다(렌더러가 내려간 뒤 · TaamPayNav 머리말 10) */
  public int recreated;
  @Override public void recreate() { recreated++; }
  @Override public void startActivity(Intent intent) {
    if (notFound != null && notFound.test(intent)) throw new android.content.ActivityNotFoundException("테스트: 받을 앱 없음");
    if (started == null) started = new java.util.ArrayList<>(); started.add(intent);
  }
}
