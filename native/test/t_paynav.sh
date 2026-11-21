#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════
# 결제 내비게이션(TaamPayNav) 회귀 — 빌드 스크립트 + 안드로이드 판단 로직
#
#   ① scripts/android_paynav.py — cap add 가 만드는 모양 그대로의 MainActivity·매니페스트에
#      붙이고(두 번 돌려도 같음), 손댄 MainActivity·@capacitor/app 누락은 실패로 끝나는지
#   ② scripts/ios_paynav.py — 구글 로그인 스킴(CFBundleURLTypes:0)을 지키며 playtaam:// 를
#      덧붙이는지, packageClassList · LSApplicationQueriesSchemes, AppPlugin 누락 실패
#   ③ (선택) 안드로이드 컴파일 + 판단 로직(DecideTest) + 생명주기(LifecycleTest) — 실제 안드로이드
#      프레임워크 클래스가 필요하다:
#        ANDROID_ALL_JAR=…/android-all-16-robolectric-13921718-2.jar bash native/test/t_paynav.sh
#      (Maven Central org.robolectric:android-all — 200MB 라 저장소에 두지 않는다)
#      Capacitor·androidx 는 native/test/stubs 의 스텁(8.6.2 와 같은 시그니처)으로 컴파일한다.
#      스텁 Bridge 는 실제 순서를 옮겨 둔다 — 생성자 안 load() → Builder.create() 가 리스너 목록 교체 →
#      onStart → handleOnStart. load() 에서 단 WebViewListener 가 버려지던 것(2026-11-16 리뷰)을 LifecycleTest 가 잡는다.
#
#   ④ iOS 네이티브 브리지 문지기(native/test/ios_gate_check.py) — 소스 모양 + 판정 규칙
#      (2026-11-16 적대 리뷰 S2-IOS-1: 결제 중 앱 안에 뜬 다른 사이트가 Capacitor 플러그인을 부를 수 있었다)
#   ⑤ 출시 다음 단계(native/test/release_check.py · PyYAML) — codemagic.yaml 두 워크플로 끝 스텝이 앱이 읽는
#      빌드 번호로 app_version SQL 을 찍는지 실제로 bash 로 돌려 본다 (2026-11-16 적대 리뷰 S2-BUILD-3)
#   ⑥ 매니페스트(native/test/manifest_check.py · PyYAML) — codemagic 「App Links intent-filter 주입」 → android_paynav.py 를
#      CI 순서대로 돌린 매니페스트: 푸시 탭 OPEN_TAAM 필터 · App Links 는 루트(/)만 · APK 확인 스텝이 빠진 것을 잡는지
#      (2026-11-16 적대 리뷰 3차 OPEN_TAAM · APPLINK-PATHS). android-all 이 있으면 실제 IntentFilter 로 맞춰 본다(ManifestTest).
#   ⑦ iOS 결제 내비게이션(native/test/ios_nav_check.py) — 오류 화면·뒤로·취소 오류·웹 권한(2026-11-16 적대 리뷰 3차 S2-IOS-R2-1)
#
#   Xcode 타깃 등록(ios_paynav_xcodeproj.rb)·Swift 컴파일은 macOS 가 필요하다 —
#   Codemagic 의 「결제 내비게이션 포함 확인 (IPA)」 스텝이 결과를 본다.
#
# 사용: bash native/test/t_paynav.sh   (저장소 어디서든)
# ═══════════════════════════════════════════════════════════════
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAILN=0
ok(){ PASS=$((PASS+1)); echo "✅ $1"; }
ng(){ FAILN=$((FAILN+1)); echo "❌ $1"; }

mkandroid(){   # $1 = 루트 — Capacitor 8.6.2 android-template 과 같은 모양(appId com.playtaam.app)
  local R=$1
  mkdir -p "$R/native" "$R/android/app/src/main/java/com/playtaam/app" "$R/android/app/src/main/assets"
  cp -r "$ROOT/native/android" "$R/native/"
  printf 'package com.playtaam.app;\n\nimport com.getcapacitor.BridgeActivity;\n\npublic class MainActivity extends BridgeActivity {}\n' \
    > "$R/android/app/src/main/java/com/playtaam/app/MainActivity.java"
  cat > "$R/android/app/src/main/AndroidManifest.xml" <<'X'
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application android:allowBackup="true" android:label="@string/app_name" android:theme="@style/AppTheme">
        <activity
            android:name=".MainActivity"
            android:launchMode="singleTask"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>
    </application>
    <uses-permission android:name="android.permission.INTERNET" />
</manifest>
X
  echo '[{"pkg":"@capacitor/app","classpath":"com.capacitorjs.plugins.app.AppPlugin"}]' > "$R/android/app/src/main/assets/capacitor.plugins.json"
}

mkios(){   # $1 = 루트 — cap sync 뒤 + 구글 로그인 스텝 뒤의 모양
  local R=$1
  mkdir -p "$R/native" "$R/ios/App/App"
  cp -r "$ROOT/native/ios" "$R/native/"
  printf '{\n\t"appId": "com.playtaam.app",\n\t"packageClassList": [\n\t\t"SocialLoginPlugin",\n\t\t"AppPlugin"\n\t]\n}\n' > "$R/ios/App/App/capacitor.config.json"
  python3 - "$R/ios/App/App/Info.plist" <<'PY'
import plistlib, sys
plistlib.dump({'CFBundleExecutable': '$(EXECUTABLE_NAME)',
               'CFBundleURLTypes': [{'CFBundleURLSchemes': ['com.googleusercontent.apps.test']}],
               'UIBackgroundModes': ['remote-notification']}, open(sys.argv[1], 'wb'), sort_keys=False)
PY
}

# ── ① 안드로이드 스크립트 ──
A="$TMP/a"; mkandroid "$A"
if (cd "$A" && TAAM_ROOT=. python3 "$ROOT/scripts/android_paynav.py" >"$TMP/a1.log" 2>&1); then ok "android: 첫 실행"; else ng "android: 첫 실행"; cat "$TMP/a1.log"; fi
cp "$A/android/app/src/main/java/com/playtaam/app/MainActivity.java" "$TMP/ma1"; cp "$A/android/app/src/main/AndroidManifest.xml" "$TMP/mf1"
if (cd "$A" && TAAM_ROOT=. python3 "$ROOT/scripts/android_paynav.py" >"$TMP/a2.log" 2>&1) \
   && cmp -s "$TMP/ma1" "$A/android/app/src/main/java/com/playtaam/app/MainActivity.java" \
   && cmp -s "$TMP/mf1" "$A/android/app/src/main/AndroidManifest.xml"; then ok "android: 두 번 돌려도 같다"; else ng "android: 멱등 아님"; fi
MA="$A/android/app/src/main/java/com/playtaam/app/MainActivity.java"
python3 - "$MA" <<'PY' && ok "android: registerPlugin 이 super.onCreate 앞" || ng "android: 등록 순서"
import sys
s = open(sys.argv[1], encoding='utf-8').read()
a, b = s.find('registerPlugin(TaamPayNavPlugin.class);'), s.find('super.onCreate(')
sys.exit(0 if 0 <= a < b and s.count('registerPlugin(TaamPayNavPlugin.class);') == 1 and 'import android.os.Bundle;' in s else 1)
PY
python3 - "$MA" <<'PY2' && ok "android: resetStaleLaunchIntent 가 registerPlugin·super.onCreate 앞(다시 만들어진 앱이 옛 링크를 또 받지 않게)" || ng "android: resetStaleLaunchIntent 순서·개수"
import sys
s = open(sys.argv[1], encoding='utf-8').read()
r, a, b = s.find('TaamPayNavPlugin.resetStaleLaunchIntent(this, savedInstanceState);'), s.find('registerPlugin(TaamPayNavPlugin.class);'), s.find('super.onCreate(')
sys.exit(0 if 0 <= r < a < b and s.count('resetStaleLaunchIntent(') == 1 else 1)
PY2
python3 - "$MA" <<'PY3' && ok "android: 결제 페이지 저장(onSaveInstanceState · super 뒤) · 되살림(super.onCreate 뒤) — S2R3-AND-RECREATE" || ng "android: 결제 페이지 저장·되살림 줄"
import re, sys
s = open(sys.argv[1], encoding='utf-8').read()
sup, res = s.find('super.onCreate('), s.find('TaamPayNavPlugin.restorePaymentPage(this, getBridge(), savedInstanceState);')
m = re.search(r'public void onSaveInstanceState\(Bundle outState\) \{\s*super\.onSaveInstanceState\(outState\);[^}]*TaamPayNavPlugin\.savePaymentPage\(getBridge\(\), outState\);\s*\}', s)
sys.exit(0 if 0 <= sup < res and m and s.count('restorePaymentPage(') == 1 and s.count('savePaymentPage(') == 1 else 1)
PY3
H2="$TMP/h2"; mkandroid "$H2"
printf 'package com.playtaam.app;\n\nimport android.os.Bundle;\nimport com.getcapacitor.BridgeActivity;\n\npublic class MainActivity extends BridgeActivity {\n    @Override\n    protected void onCreate(Bundle savedInstanceState) {\n        TaamPayNavPlugin.resetStaleLaunchIntent(this, savedInstanceState);\n        registerPlugin(TaamPayNavPlugin.class);\n        super.onCreate(savedInstanceState);\n    }\n}\n' > "$H2/android/app/src/main/java/com/playtaam/app/MainActivity.java"
if (cd "$H2" && TAAM_ROOT=. python3 "$ROOT/scripts/android_paynav.py" >/dev/null 2>&1); then ng "android: 저장·되살림이 빠진 옛 판 MainActivity 를 통과시킴"; else ok "android: 저장·되살림이 빠진 옛 판 MainActivity 는 실패(새로 만들어야)"; fi
H="$TMP/h"; mkandroid "$H"
printf 'package com.playtaam.app;\n\nimport android.os.Bundle;\nimport com.getcapacitor.BridgeActivity;\n\npublic class MainActivity extends BridgeActivity {\n    @Override\n    protected void onCreate(Bundle savedInstanceState) {\n        registerPlugin(TaamPayNavPlugin.class);\n        super.onCreate(savedInstanceState);\n    }\n}\n' > "$H/android/app/src/main/java/com/playtaam/app/MainActivity.java"
if (cd "$H" && TAAM_ROOT=. python3 "$ROOT/scripts/android_paynav.py" >/dev/null 2>&1); then ng "android: 옛 스크립트로 반쯤 고친 MainActivity 를 통과시킴"; else ok "android: 옛 스크립트로 반쯤 고친 MainActivity 는 실패(새로 만들어야)"; fi
[ "$(grep -c 'android:scheme="playtaam"' "$A/android/app/src/main/AndroidManifest.xml")" = 1 ] && ok "android: playtaam:// 한 번" || ng "android: playtaam:// 개수"
python3 -c "import xml.dom.minidom,sys; xml.dom.minidom.parse(sys.argv[1])" "$A/android/app/src/main/AndroidManifest.xml" && ok "android: 매니페스트 XML" || ng "android: 매니페스트 XML"
head -1 "$A/android/app/src/main/java/com/playtaam/app/TaamPayNavPlugin.java" | grep -q '^package com.playtaam.app;' && ok "android: 플러그인 package" || ng "android: 플러그인 package"

B="$TMP/b"; mkandroid "$B"
printf 'package com.playtaam.app;\nimport com.getcapacitor.BridgeActivity;\npublic class MainActivity extends BridgeActivity {\n  void x(){}\n}\n' > "$B/android/app/src/main/java/com/playtaam/app/MainActivity.java"
if (cd "$B" && TAAM_ROOT=. python3 "$ROOT/scripts/android_paynav.py" >/dev/null 2>&1); then ng "android: 손댄 MainActivity 를 통과시킴"; else ok "android: 손댄 MainActivity 는 실패로 멈춘다"; fi
C="$TMP/c"; mkandroid "$C"; echo '[]' > "$C/android/app/src/main/assets/capacitor.plugins.json"
if (cd "$C" && TAAM_ROOT=. python3 "$ROOT/scripts/android_paynav.py" >/dev/null 2>&1); then ng "android: @capacitor/app 누락을 통과시킴"; else ok "android: @capacitor/app 누락은 실패"; fi

# ── ② iOS 스크립트 ──
I="$TMP/i"; mkios "$I"
if (cd "$I" && TAAM_ROOT=. python3 "$ROOT/scripts/ios_paynav.py" >"$TMP/i1.log" 2>&1); then ok "ios: 첫 실행"; else ng "ios: 첫 실행"; cat "$TMP/i1.log"; fi
cp "$I/ios/App/App/Info.plist" "$TMP/pl1"; cp "$I/ios/App/App/capacitor.config.json" "$TMP/cj1"
if (cd "$I" && TAAM_ROOT=. python3 "$ROOT/scripts/ios_paynav.py" >/dev/null 2>&1) && cmp -s "$TMP/pl1" "$I/ios/App/App/Info.plist" && cmp -s "$TMP/cj1" "$I/ios/App/App/capacitor.config.json"; then ok "ios: 두 번 돌려도 같다"; else ng "ios: 멱등 아님"; fi
python3 - "$I/ios/App/App/Info.plist" "$I/ios/App/App/capacitor.config.json" <<'PY' && ok "ios: 구글 스킴 0번 유지 · playtaam 덧붙임 · 목록" || ng "ios: plist/config 모양"
import json, plistlib, sys
pl = plistlib.load(open(sys.argv[1], 'rb')); cj = json.load(open(sys.argv[2]))
t = pl['CFBundleURLTypes']
ok = (t[0]['CFBundleURLSchemes'] == ['com.googleusercontent.apps.test'] and t[1]['CFBundleURLSchemes'] == ['playtaam']
      and len(t) == 2 and 'kakaotalk' in pl['LSApplicationQueriesSchemes'] and len(pl['LSApplicationQueriesSchemes']) <= 50
      and pl['CFBundleExecutable'] == '$(EXECUTABLE_NAME)' and pl['UIBackgroundModes'] == ['remote-notification']
      and cj['packageClassList'] == ['SocialLoginPlugin', 'AppPlugin', 'TaamPayNavPlugin'])
sys.exit(0 if ok else 1)
PY
cmp -s "$ROOT/native/ios/TaamPayNavPlugin.swift" "$I/ios/App/App/TaamPayNavPlugin.swift" && ok "ios: Swift 복사" || ng "ios: Swift 복사"
grep -q '^@objc(TaamPayNavPlugin)' "$ROOT/native/ios/TaamPayNavPlugin.swift" && ok "ios: @objc 이름 고정(NSClassFromString)" || ng "ios: @objc 이름"
D="$TMP/d"; mkios "$D"; printf '{"packageClassList":["SocialLoginPlugin"]}' > "$D/ios/App/App/capacitor.config.json"
if (cd "$D" && TAAM_ROOT=. python3 "$ROOT/scripts/ios_paynav.py" >/dev/null 2>&1); then ng "ios: AppPlugin 누락을 통과시킴"; else ok "ios: AppPlugin 누락은 실패"; fi

# ── ④ iOS 브리지 문지기 · ⑤ 출시 다음 단계 ──
if python3 "$ROOT/native/test/ios_gate_check.py" "$ROOT/native/ios/TaamPayNavPlugin.swift" >"$TMP/ig.log" 2>&1; then ok "ios: 브리지 문지기 $(grep -c '^✅' "$TMP/ig.log")건"; else ng "ios: 브리지 문지기"; grep -v '^✅' "$TMP/ig.log"; fi
if python3 "$ROOT/native/test/release_check.py" "$ROOT/codemagic.yaml" >"$TMP/rc.log" 2>&1; then ok "출시 다음 단계 $(grep -c '^✅' "$TMP/rc.log")건"; else ng "출시 다음 단계(codemagic.yaml)"; grep -v '^✅' "$TMP/rc.log"; fi

# ── ⑥ 매니페스트 (CI 순서: App Links 스텝 → android_paynav.py) ──
M="$TMP/m"; mkandroid "$M"
MAN="$M/android/app/src/main/AndroidManifest.xml"
python3 - "$ROOT/codemagic.yaml" "$M" <<'PY0' || ng "android: codemagic App Links 스텝을 돌리지 못함"
import subprocess, sys, yaml
st = [s for s in yaml.safe_load(open(sys.argv[1], encoding='utf-8'))['workflows']['android-capacitor-workflow']['scripts'] if s.get('name', '').startswith('App Links intent-filter 주입')]
sys.exit(subprocess.run(['bash', '-c', st[0]['script']], cwd=sys.argv[2], capture_output=True).returncode if len(st) == 1 else 1)
PY0
if (cd "$M" && TAAM_ROOT=. python3 "$ROOT/scripts/android_paynav.py" >/dev/null 2>&1); then ok "android: App Links 뒤 결제 내비게이션"; else ng "android: App Links 뒤 결제 내비게이션"; fi
if python3 "$ROOT/native/test/manifest_check.py" "$ROOT" "$M" >"$TMP/mc.log" 2>&1; then ok "android: 매니페스트 $(grep -c '^✅' "$TMP/mc.log")건(푸시 탭 · App Links 루트 · APK 확인 스텝)"; else ng "android: 매니페스트"; grep -v '^✅' "$TMP/mc.log"; fi
if python3 "$ROOT/native/test/ios_nav_check.py" "$ROOT/native/ios/TaamPayNavPlugin.swift" "$ROOT/www/error.html" >"$TMP/in.log" 2>&1; then ok "ios: 결제 내비게이션 $(grep -c '^✅' "$TMP/in.log")건(오류 화면 · 뒤로 · 웹 권한)"; else ng "ios: 결제 내비게이션"; grep -v '^✅' "$TMP/in.log"; fi

# ── ③ 안드로이드 컴파일 + 판단 로직 (android-all 이 있을 때만) ──
JAR=${ANDROID_ALL_JAR:-}
if [ -n "$JAR" ] && [ -f "$JAR" ] && command -v javac >/dev/null; then
  OUT="$TMP/out"; mkdir -p "$OUT"
  if javac -nowarn -encoding UTF-8 -cp "$JAR" -d "$OUT" $(find "$ROOT/native/test/stubs" -name '*.java') \
       "$A"/android/app/src/main/java/com/playtaam/app/*.java "$ROOT/native/test/DecideTest.java" "$ROOT/native/test/LifecycleTest.java" "$ROOT/native/test/ManifestTest.java" >"$TMP/javac.log" 2>&1; then
    ok "android: MainActivity + TaamPayNavPlugin 컴파일"
    if java -Dstdout.encoding=UTF-8 -cp "$JAR:$OUT" com.playtaam.app.DecideTest >"$TMP/dt.log" 2>&1; then ok "android: 판단 $(tail -1 "$TMP/dt.log")"; else ng "android: 판단 로직"; grep -v '^✅' "$TMP/dt.log"; fi
    if java -Dstdout.encoding=UTF-8 -cp "$JAR:$OUT" com.playtaam.app.LifecycleTest >"$TMP/lt.log" 2>&1; then ok "android: 생명주기 $(tail -1 "$TMP/lt.log")"; else ng "android: 생명주기(리스너·뒤로·결제 출발 표시)"; grep -v '^✅' "$TMP/lt.log"; fi
    if java -Dstdout.encoding=UTF-8 -cp "$JAR:$OUT" com.playtaam.app.ManifestTest "$MAN" >"$TMP/mt.log" 2>&1; then ok "android: 매니페스트 해석 $(tail -1 "$TMP/mt.log")"; else ng "android: 매니페스트 해석(IntentFilter)"; grep -v '^✅' "$TMP/mt.log"; fi
  else
    ng "android: 컴파일"; grep -v '^Picked up' "$TMP/javac.log" | head -30
  fi
else
  echo "ⓘ 안드로이드 컴파일·판단 로직은 건너뜀 — ANDROID_ALL_JAR 를 주면 돈다"
fi

echo "──────── 통과 $PASS · 실패 $FAILN"
[ "$FAILN" = 0 ]
