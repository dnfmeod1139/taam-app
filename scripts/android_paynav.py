#!/usr/bin/env python3
# ═══════════════════════════════════════════════════════════════
# 안드로이드 — 결제를 앱 안에서 끝내게 한다 (TaamPayNavPlugin 등록)
#
# 왜 필요한가 (2026-11-16 운영 보고)
#   토스 결제창에서 카카오페이를 누르면 카카오 결제 페이지가 크롬으로 빠졌다.
#   회원은 카카오톡에서 결제한 뒤 앱으로 돌아오는데 결제는 크롬에 남아 승인이 안 되고,
#   크롬으로 가면 로그인이 안 돼 「로그인이 필요합니다」가 반복됐다.
#   native/android/TaamPayNavPlugin.java 가 결제 흐름 전체를 앱 WebView 안에 붙잡고
#   intent:// · 결제 앱 스킴은 앱으로 정확히 띄운다 (자세한 규칙은 그 파일 머리말).
#
# 무엇을 하나 (android/ 는 저장소에 없다 — cap add 가 빌드마다 새로 만든다)
#   ① native/android/TaamPayNavPlugin.java → MainActivity 옆에 복사 (package 를 맞춘다)
#   ② MainActivity.onCreate 에서 super.onCreate 전에 registerPlugin(TaamPayNavPlugin.class)
#      + 그보다 먼저 TaamPayNavPlugin.resetStaleLaunchIntent(this, savedInstanceState)
#        — 다시 만들어진 앱(프로세스 복원 · 최근 앱)이 처음 연 링크를 appUrlOpen 으로 또 받지 않게
#        (2026-11-16 적대 리뷰 S2-BUILD-2: 크롬 「TAAM 앱 열기」로 시작된 task 는 다시 만들어질 때마다
#         옛 ?toss_pay=success&paymentKey=… 를 또 받아 결제 확인이 엉뚱하게 다시 돌았다)
#      + super.onCreate **뒤에** TaamPayNavPlugin.restorePaymentPage(this, getBridge(), savedInstanceState)
#        · onSaveInstanceState 에서 TaamPayNavPlugin.savePaymentPage(getBridge(), outState)
#        — 결제 도중(카카오톡·카드 앱에 가 있는 동안) 안드로이드가 앱을 내렸다 다시 만들면 Capacitor 는 언제나 앱 첫 화면을 새로 열어
#          앱 안 결제 페이지(결제를 끝낼 유일한 곳)가 사라졌다 — 그 기록을 남겼다 되살린다(2026-11-16 적대 리뷰 3차 S2R3-AND-RECREATE)
#   ③ MainActivity 에 앱 복귀 스킴 playtaam:// intent-filter
#      (토스 card.appScheme — ISP/페이북 앱이 결제 뒤 이 스킴으로 앱을 다시 부른다)
#   ④ MainActivity 에 푸시 탭 action OPEN_TAAM intent-filter (+ DEFAULT)
#      send-push 가 FCM android.notification.click_action = "OPEN_TAAM" 으로 보낸다. 앱이 뒤에 있거나 꺼져 있을 때
#      알림을 누르면 FCM 은 new Intent("OPEN_TAAM").setPackage(앱) 를 연다 — 받는 화면이 없으면 아무 일도 안 일어나
#      푸시를 눌러도 앱이 안 열리고 알림 url 도 안 열렸다(2026-11-16 적대 리뷰 3차 OPEN_TAAM · 2026-08 부터).
#      MainActivity 는 singleTask 라 떠 있으면 onNewIntent 로 받고, @capacitor/push-notifications 가 extras
#      (google.message_id)를 보고 pushNotificationActionPerformed 를 쏜다.
#   ⑤ 확인 — @capacitor/app 이 capacitor.plugins.json 에 등록됐는가 (appUrlOpen 복귀)
#
#   여러 번 돌려도 같은 결과(멱등). 무엇이든 예상과 다르면 실패로 끝낸다 —
#   조용히 빠지면 또 크롬으로 새는 빌드가 스토어에 올라간다.
#
# 사용: python3 scripts/android_paynav.py   (저장소 루트 · cap add/sync android 뒤)
# ═══════════════════════════════════════════════════════════════
import json
import os
import re
import sys

ROOT = os.environ.get('TAAM_ROOT', '.')
SRC_PLUGIN = os.path.join(ROOT, 'native/android/TaamPayNavPlugin.java')
JAVA_DIR = os.path.join(ROOT, 'android/app/src/main/java')
MANIFEST = os.path.join(ROOT, 'android/app/src/main/AndroidManifest.xml')
PLUGINS_JSON = os.path.join(ROOT, 'android/app/src/main/assets/capacitor.plugins.json')

RETURN_SCHEME = 'playtaam'
PUSH_ACTION = 'OPEN_TAAM'   # supabase/functions/send-push/index.ts 의 android.notification.click_action 과 같은 글자
REGISTER_LINE = 'registerPlugin(TaamPayNavPlugin.class);'
RESET_LINE = 'TaamPayNavPlugin.resetStaleLaunchIntent(this, savedInstanceState);'
RESTORE_LINE = 'TaamPayNavPlugin.restorePaymentPage(this, getBridge(), savedInstanceState);'
SAVE_LINE = 'TaamPayNavPlugin.savePaymentPage(getBridge(), outState);'
LINES = (REGISTER_LINE, RESET_LINE, RESTORE_LINE, SAVE_LINE)


def fail(msg):
    print('❌ ' + msg)
    sys.exit(1)


def find_main_activity():
    hits = []
    for d, _, files in os.walk(JAVA_DIR):
        for f in files:
            if f == 'MainActivity.java':
                hits.append(os.path.join(d, f))
    if len(hits) != 1:
        fail('MainActivity.java 를 정확히 하나 찾지 못했습니다: %r' % hits)
    return hits[0]


def copy_plugin(main_path):
    src = open(SRC_PLUGIN, encoding='utf-8').read()
    act = open(main_path, encoding='utf-8').read()
    m = re.search(r'^\s*package\s+([A-Za-z0-9_.]+)\s*;', act, re.M)
    if not m:
        fail('MainActivity 의 package 줄을 찾지 못했습니다')
    pkg = m.group(1)
    new, n = re.subn(r'^package\s+[A-Za-z0-9_.]+\s*;', 'package %s;' % pkg, src, count=1, flags=re.M)
    if n != 1:
        fail('TaamPayNavPlugin.java 의 package 줄을 찾지 못했습니다')
    dst = os.path.join(os.path.dirname(main_path), 'TaamPayNavPlugin.java')
    open(dst, 'w', encoding='utf-8').write(new)
    print('✅ 플러그인 복사:', dst, '(package %s)' % pkg)
    return pkg


def patch_main_activity(main_path):
    src = open(main_path, encoding='utf-8').read()
    if all(x in src for x in LINES):
        print('ℹ️  MainActivity — 이미 등록됨')
        return
    if any(x in src for x in LINES):
        fail('MainActivity 에 결제 내비게이션이 반쯤만 들어가 있습니다(옛 스크립트?) — android/ 를 새로 만드세요:\n' + src)
    # cap add 가 만드는 그대로의 모양(빈 클래스)만 고친다. 누가 손댄 MainActivity 면
    # 어디에 넣어야 할지 모르니 멈춘다(엉뚱한 곳에 넣어 빌드를 깨는 것보다 낫다).
    m = re.search(r'public\s+class\s+MainActivity\s+extends\s+BridgeActivity\s*\{\s*\}', src)
    if not m:
        fail('MainActivity 가 예상한 모양(빈 BridgeActivity)이 아닙니다 — 손으로 registerPlugin 을 넣으세요:\n' + src)
    body = (
        'public class MainActivity extends BridgeActivity {\n'
        '\n'
        '    @Override\n'
        '    protected void onCreate(Bundle savedInstanceState) {\n'
        '        // 결제 내비게이션 — 토스·카카오페이·카드사 결제를 앱 안에서 끝낸다 (scripts/android_paynav.py)\n'
        '        // ⚠ super.onCreate 전에 등록해야 브리지가 만들어질 때 함께 올라간다\n'
        '        // ⚠ 다시 만들어질 때(프로세스 복원 · 최근 앱) 처음 연 링크를 또 보내지 않게 — 브리지가 getIntent() 를 읽기 전에\n'
        '        ' + RESET_LINE + '\n'
        '        ' + REGISTER_LINE + '\n'
        '        super.onCreate(savedInstanceState);\n'
        '        // ⚠ 결제 도중 다시 만들어졌으면(프로세스·렌더러를 내림 · 「활동 유지 안함」) 브리지가 막 만든 WebView 에 앱 안 결제 페이지를 되살린다\n'
        '        ' + RESTORE_LINE + '\n'
        '    }\n'
        '\n'
        '    @Override\n'
        '    public void onSaveInstanceState(Bundle outState) {\n'
        '        super.onSaveInstanceState(outState);\n'
        '        // 결제 페이지(카카오페이·카드사 …)에 있으면 그 기록을 남긴다 — 위 onCreate 가 되살린다\n'
        '        ' + SAVE_LINE + '\n'
        '    }\n'
        '}'
    )
    src = src[:m.start()] + body + src[m.end():]
    if 'import android.os.Bundle;' not in src:
        src = re.sub(r'(import\s+com\.getcapacitor\.BridgeActivity\s*;)', r'import android.os.Bundle;\n\1', src, count=1)
        if 'import android.os.Bundle;' not in src:
            fail('MainActivity 에 import 를 넣지 못했습니다')
    open(main_path, 'w', encoding='utf-8').write(src)
    print('✅ MainActivity — registerPlugin(TaamPayNavPlugin.class) · 결제 페이지 저장·복원 추가')


def patch_manifest():
    src = open(MANIFEST, encoding='utf-8').read()
    if ('android:scheme="%s"' % RETURN_SCHEME) in src:
        print('ℹ️  매니페스트 — %s:// 이미 있음' % RETURN_SCHEME)
        return
    m = re.search(r'(<activity\b[^>]*android:name="[^"]*MainActivity"[^>]*>)', src)
    if not m:
        fail('매니페스트에서 MainActivity 를 찾지 못했습니다')
    filt = ('\n            <!-- 결제 앱(ISP/페이북 등)에서 앱으로 돌아오는 스킴 — 토스 card.appScheme (scripts/android_paynav.py) -->'
            '\n            <intent-filter>\n'
            '                <action android:name="android.intent.action.VIEW" />\n'
            '                <category android:name="android.intent.category.DEFAULT" />\n'
            '                <category android:name="android.intent.category.BROWSABLE" />\n'
            '                <data android:scheme="%s" />\n'
            '            </intent-filter>' % RETURN_SCHEME)
    src = src[:m.end()] + filt + src[m.end():]
    open(MANIFEST, 'w', encoding='utf-8').write(src)
    print('✅ 매니페스트 — %s:// intent-filter 추가' % RETURN_SCHEME)


def patch_push_action():
    src = open(MANIFEST, encoding='utf-8').read()
    if ('android:name="%s"' % PUSH_ACTION) in src:
        print('ℹ️  매니페스트 — %s 이미 있음' % PUSH_ACTION)
        return
    m = re.search(r'(<activity\b[^>]*android:name="[^"]*MainActivity"[^>]*>)', src)
    if not m:
        fail('매니페스트에서 MainActivity 를 찾지 못했습니다')
    filt = ('\n            <!-- 푸시 알림 탭 — send-push 의 FCM click_action (scripts/android_paynav.py) -->'
            '\n            <intent-filter>\n'
            '                <action android:name="%s" />\n'
            '                <category android:name="android.intent.category.DEFAULT" />\n'
            '            </intent-filter>' % PUSH_ACTION)
    src = src[:m.end()] + filt + src[m.end():]
    open(MANIFEST, 'w', encoding='utf-8').write(src)
    print('✅ 매니페스트 — %s intent-filter 추가(푸시 탭)' % PUSH_ACTION)


def check_app_plugin():
    if not os.path.exists(PLUGINS_JSON):
        fail('capacitor.plugins.json 이 없습니다 — cap sync android 가 먼저 돌아야 합니다')
    data = json.load(open(PLUGINS_JSON, encoding='utf-8'))
    classes = [p.get('classpath', '') for p in data if isinstance(p, dict)]
    if 'com.capacitorjs.plugins.app.AppPlugin' not in classes:
        fail('@capacitor/app 이 등록되지 않았습니다(npm install 확인) — 등록된 것: %r' % classes)
    print('✅ @capacitor/app 등록됨 (appUrlOpen 복귀)')


def main():
    if not os.path.exists(SRC_PLUGIN):
        fail('%s 없음' % SRC_PLUGIN)
    main_path = find_main_activity()
    copy_plugin(main_path)
    patch_main_activity(main_path)
    patch_manifest()
    patch_push_action()
    check_app_plugin()

    # 결과를 다시 읽어 판정 — 선언이 아니라 결과를 본다
    act = open(main_path, encoding='utf-8').read()
    i_reg = act.find(REGISTER_LINE)
    i_rst = act.find(RESET_LINE)
    i_sup = act.find('super.onCreate(')
    i_res = act.find(RESTORE_LINE)
    i_ssv = act.find('super.onSaveInstanceState(outState);')
    i_sav = act.find(SAVE_LINE)
    ok = (i_reg >= 0 and i_sup > i_reg and 0 <= i_rst < i_sup and i_res > i_sup and 0 <= i_ssv < i_sav
          and all(act.count(x) == 1 for x in LINES)
          and os.path.exists(os.path.join(os.path.dirname(main_path), 'TaamPayNavPlugin.java'))
          and ('android:scheme="%s"' % RETURN_SCHEME) in open(MANIFEST, encoding='utf-8').read()
          and open(MANIFEST, encoding='utf-8').read().count('android:name="%s"' % PUSH_ACTION) == 1)
    if not ok:
        fail('판정 실패 — 위 로그를 보세요')
    print('==== MainActivity ====')
    print(act)
    print('✅ 결제 내비게이션 준비 완료 — 결제는 앱 안에서, 결제 앱은 앱으로')


if __name__ == '__main__':
    main()
