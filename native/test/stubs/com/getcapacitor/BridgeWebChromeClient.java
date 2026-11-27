package com.getcapacitor;
// 생명주기 확인용 스텁 — @capacitor/android 8.6.2 BridgeWebChromeClient.java 의 「권한 두 갈래」를 그대로 옮겼다 (native/test/t_paynav.sh)
//   · 출처를 보지 않는다 — 앱이 이미 가진 권한이면 묻지 않고 허용한다:
//       onGeolocationPermissionsShowPrompt → callback.invoke(origin, true, false)          (BridgeWebChromeClient.java:270)
//       onPermissionRequest(VIDEO_CAPTURE · AUDIO_CAPTURE) → request.grant(resources)      (:113 · 권한 대화상자 뒤)
//       onPermissionRequest(그 밖 — PROTECTED_MEDIA_ID · MIDI_SYSEX) → request.grant(resources) (:122 · 묻지도 않음)
//     앱에 권한이 없으면 안드로이드 권한 대화상자(앱 이름만 보이고 출처는 안 보인다)를 띄운다 — 여기서는 bridge.systemDialogs 를 센다.
//   · 생성자가 bridge.registerForActivityResult 를 두 번 부른다(permissionLauncher · activityLauncher · :69-70).
//     액티비티가 STARTED 가 된 뒤에 부르면 안드로이드는 IllegalStateException 을 던진다 — 스텁 Bridge 가 흉내 낸다.
//   알림창·파일 선택 등 나머지는 이 테스트와 무관해 옮기지 않았다.
import android.webkit.GeolocationPermissions;
import android.webkit.PermissionRequest;
import android.webkit.WebChromeClient;
import java.util.Arrays;
import java.util.List;
public class BridgeWebChromeClient extends WebChromeClient {
  private Bridge bridge;
  public BridgeWebChromeClient(Bridge bridge) {
    this.bridge = bridge;
    bridge.registerForActivityResultStub(); // permissionLauncher
    bridge.registerForActivityResultStub(); // activityLauncher
  }
  @Override public void onPermissionRequest(final PermissionRequest request) {
    List<String> res = Arrays.asList(request.getResources());
    if (res.contains("android.webkit.resource.VIDEO_CAPTURE") || res.contains("android.webkit.resource.AUDIO_CAPTURE")) {
      if (bridge.appHasPermission) { request.grant(request.getResources()); return; } // RequestMultiplePermissions — 이미 있으면 대화상자 없이 true
      bridge.systemDialogs++;
      if (bridge.dialogAnswer) request.grant(request.getResources()); else request.deny();
    } else {
      request.grant(request.getResources());
    }
  }
  @Override public void onGeolocationPermissionsShowPrompt(String origin, GeolocationPermissions.Callback callback) {
    super.onGeolocationPermissionsShowPrompt(origin, callback);
    if (bridge.appHasPermission) { callback.invoke(origin, true, false); return; } // permission is already granted
    bridge.systemDialogs++;
    callback.invoke(origin, bridge.dialogAnswer, false);
  }
}
