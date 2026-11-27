package androidx.activity;
// 컴파일 확인용 스텁 — @capacitor/android 8.6.2 · androidx 와 같은 시그니처만 (native/test/t_paynav.sh)
import androidx.lifecycle.LifecycleOwner;
public final class OnBackPressedDispatcher {
  public java.util.List<OnBackPressedCallback> cbs = new java.util.ArrayList<>();
  public int fallback = 0;
  public final void addCallback(LifecycleOwner owner, OnBackPressedCallback cb) { cbs.add(cb); }
  public final void onBackPressed() {
    for (int i = cbs.size() - 1; i >= 0; i--) { if (cbs.get(i).isEnabled()) { cbs.get(i).handleOnBackPressed(); return; } }
    fallback++;
  }
}
