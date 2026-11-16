package androidx.activity;
// 컴파일 확인용 스텁 — @capacitor/android 8.6.2 · androidx 와 같은 시그니처만 (native/test/t_paynav.sh)
public abstract class OnBackPressedCallback {
  private boolean enabled;
  public OnBackPressedCallback(boolean enabled) { this.enabled = enabled; }
  public final boolean isEnabled() { return enabled; }
  public final void setEnabled(boolean e) { enabled = e; }
  public abstract void handleOnBackPressed();
}
