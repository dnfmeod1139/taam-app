#!/usr/bin/env python3
# 안드로이드 매니페스트 회귀 — codemagic 의 실제 스텝 스크립트를 그대로 돌린다 (2026-11-16 적대 리뷰 3차)
#   OPEN_TAAM      : send-push 가 FCM click_action = "OPEN_TAAM" 으로 보내는데 그 action 을 받는 화면이 없어
#                    앱이 뒤에 있을 때 푸시를 눌러도 아무 일도 안 일어났다(2026-08 부터).
#   APPLINK-PATHS  : App Links 가 두 호스트의 모든 경로를 받아 /pay/?t= · /card/ 링크가 앱 첫 화면으로 사라졌다 → 루트(/)만.
#
#   ① android 루트(cap add 모양 + android_paynav.py 를 돈 뒤)에 codemagic 「App Links intent-filter 주입」 스텝을 돌린다
#      (CI 순서: App Links → … → 결제 내비게이션 · 여기서는 t_paynav.sh 가 App Links 를 먼저 돌리고 넘긴다)
#   ② 모양: MainActivity 의 필터 — OPEN_TAAM(+DEFAULT) 한 번 · App Links 는 autoVerify · 두 호스트 · path="/" 하나 ·
#      send-push 의 click_action 글자와 같다
#   ③ codemagic 「결제 내비게이션 포함 확인 (APK · 병합 매니페스트)」 스텝을 가짜 APK·병합 매니페스트로 돌린다 —
#      다 있으면 통과 · OPEN_TAAM 이 빠지거나 App Links 가 모든 경로면 실패해야 한다
# 사용: python3 native/test/manifest_check.py <저장소 루트> <android 를 품은 루트(App Links 스텝 전)>
import os
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
import zipfile

try:
    import yaml
except ImportError:
    print('ⓘ PyYAML 없음 — 건너뜀')
    sys.exit(0)

ROOT, R = sys.argv[1], sys.argv[2]
A = '{http://schemas.android.com/apk/res/android}'
fails = 0


def ok(name, c):
    global fails
    print(('✅ ' if c else '❌ ') + name)
    if not c:
        fails += 1


cm = yaml.safe_load(open(os.path.join(ROOT, 'codemagic.yaml'), encoding='utf-8'))
steps = cm['workflows']['android-capacitor-workflow']['scripts']


def step(prefix):
    hit = [s for s in steps if s.get('name', '').startswith(prefix)]
    return hit[0]['script'] if len(hit) == 1 else None


def run(script, cwd):
    r = subprocess.run(['bash', '-c', script], cwd=cwd, capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr


al = step('App Links intent-filter 주입')
ok('codemagic: 「App Links intent-filter 주입」 스텝이 있다', al is not None)
code, out = run(al, R)
ok('App Links 스텝이 성공(cap add 모양 매니페스트)', code == 0)
code2, _ = run(al, R)
MF = os.path.join(R, 'android/app/src/main/AndroidManifest.xml')
src = open(MF, encoding='utf-8').read()
ok('App Links 스텝 두 번 = 한 번(멱등)', code2 == 0 and src.count('android:autoVerify="true"') == 1)

root = ET.parse(MF).getroot()
acts = [a for a in root.iter('activity') if (a.get(A + 'name') or '').endswith('MainActivity')]
ok('MainActivity 하나', len(acts) == 1)
filters = list(acts[0].iter('intent-filter')) if acts else []


def actions(f):
    return [x.get(A + 'name') for x in f.findall('action')]


def cats(f):
    return [x.get(A + 'name') for x in f.findall('category')]


ot = [f for f in filters if 'OPEN_TAAM' in actions(f)]
ok('OPEN_TAAM 필터 한 개 · DEFAULT 카테고리(startActivity 암시 인텐트 조건)', len(ot) == 1 and 'android.intent.category.DEFAULT' in cats(ot[0]))
sp = open(os.path.join(ROOT, 'supabase/functions/send-push/index.ts'), encoding='utf-8').read()
m = re.search(r'click_action:\s*"([^"]+)"', sp)
ok('send-push 의 click_action 글자 = 매니페스트 action (%s)' % (m.group(1) if m else None), bool(m) and m.group(1) == 'OPEN_TAAM')
al_f = [f for f in filters if f.get(A + 'autoVerify') == 'true']
ok('App Links 필터 한 개', len(al_f) == 1)
if al_f:
    d = al_f[0].findall('data')
    hosts = sorted(x.get(A + 'host') for x in d if x.get(A + 'host'))
    paths = [x.get(A + 'path') for x in d if x.get(A + 'path') is not None]
    others = [x for x in d if any(x.get(A + k) is not None for k in ('pathPrefix', 'pathPattern', 'pathAdvancedPattern', 'pathSuffix'))]
    ok('App Links: 두 호스트(taam-app.vercel.app · playtaam.com) · https', hosts == ['playtaam.com', 'taam-app.vercel.app']
       and [x.get(A + 'scheme') for x in d if x.get(A + 'scheme')] == ['https', 'https'])
    ok('App Links: 경로는 루트(/) 하나 — /pay/ · /card/ 는 브라우저', paths == ['/'] and not others)
    ok('App Links: VIEW · DEFAULT · BROWSABLE', actions(al_f[0]) == ['android.intent.action.VIEW']
       and set(cats(al_f[0])) == {'android.intent.category.DEFAULT', 'android.intent.category.BROWSABLE'})
ok('playtaam:// 필터 그대로', any(x.get(A + 'scheme') == 'playtaam' for f in filters for x in f.findall('data')))
ok('런처 그대로', any('android.intent.action.MAIN' in actions(f) and 'android.intent.category.LAUNCHER' in cats(f) for f in filters))

# ③ APK 확인 스텝 — 가짜 APK + 병합 매니페스트(= 이 매니페스트)
chk = step('결제 내비게이션 포함 확인 (APK')
ok('codemagic: 「결제 내비게이션 포함 확인 (APK …)」 스텝이 있다', chk is not None)


def fake_apk(base, manifest_text, classes, extra=('savePaymentPage', 'restorePaymentPage')):
    shutil.rmtree(os.path.join(base, 'android'), ignore_errors=True)
    apkd = os.path.join(base, 'android/app/build/outputs/apk/release')
    mmd = os.path.join(base, 'android/app/build/intermediates/merged_manifest/release')
    os.makedirs(apkd)
    os.makedirs(mmd)
    with zipfile.ZipFile(os.path.join(apkd, 'app-release.apk'), 'w') as z:
        z.writestr('classes.dex', ('dex\n035\0' + '\0'.join(classes) + '\0resetStaleLaunchIntent\0' + '\0'.join(extra) + '\0').encode())
        z.writestr('assets/capacitor.plugins.json', '[{"pkg":"@capacitor/app","classpath":"com.capacitorjs.plugins.app.AppPlugin"}]')
        z.writestr('assets/capacitor.config.json', '{"plugins":{"App":{"disableBackButtonHandler": true}}}')
    open(os.path.join(mmd, 'AndroidManifest.xml'), 'w', encoding='utf-8').write(manifest_text)


CLS = ['Lcom/playtaam/app/TaamPayNavPlugin;', 'Lcom/playtaam/app/TaamPayNavPlugin$PayWebViewClient;',
       'Lcom/playtaam/app/TaamPayNavPlugin$PayChromeClient;', 'Lcom/capacitorjs/plugins/app/AppPlugin;']
if chk:
    t = tempfile.mkdtemp()
    try:
        fake_apk(t, src, CLS)
        c, o = run(chk, t)
        ok('APK 확인: 다 있으면 통과', c == 0 and '✅ 푸시 탭 OPEN_TAAM' in o and '✅ App Links 는 루트' in o)
        if c != 0:
            print(o)
        no_ot = re.sub(r'<intent-filter>\s*<action android:name="OPEN_TAAM"\s*/>\s*<category[^>]*/>\s*</intent-filter>', '', src)
        fake_apk(t, no_ot, CLS)
        c, o = run(chk, t)
        ok('APK 확인: OPEN_TAAM 이 빠지면 실패', no_ot != src and c != 0 and '❌ OPEN_TAAM' in o)
        all_paths = src.replace('<data android:path="/" />', '')
        fake_apk(t, all_paths, CLS)
        c, o = run(chk, t)
        ok('APK 확인: App Links 가 모든 경로면 실패', all_paths != src and c != 0 and '❌ App Links 경로' in o)
        fake_apk(t, src, CLS[:2] + CLS[3:])
        c, o = run(chk, t)
        ok('APK 확인: 권한 거름 클래스(PayChromeClient)가 빠지면 실패', c != 0 and 'PayChromeClient; 없음' in o)
        fake_apk(t, src, CLS, extra=('savePaymentPage',))
        c, o = run(chk, t)
        ok('APK 확인: 결제 페이지 되살림(restorePaymentPage)이 빠지면 실패 — S2R3-AND-RECREATE', c != 0 and '❌ restorePaymentPage 없음' in o)
    finally:
        shutil.rmtree(t, ignore_errors=True)
print('──────── 실패 %d' % fails)
sys.exit(1 if fails else 0)
