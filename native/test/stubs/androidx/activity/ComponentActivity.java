package androidx.activity;
// 컴파일 확인용 스텁 — @capacitor/android 8.6.2 · androidx 와 같은 시그니처만 (native/test/t_paynav.sh)
import androidx.lifecycle.LifecycleOwner;
public class ComponentActivity extends android.app.Activity implements LifecycleOwner {
  private final OnBackPressedDispatcher d = new OnBackPressedDispatcher();
  public final OnBackPressedDispatcher getOnBackPressedDispatcher() { return d; }
}
