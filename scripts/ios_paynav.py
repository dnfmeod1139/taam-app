#!/usr/bin/env python3
# ═══════════════════════════════════════════════════════════════
# iOS — 결제를 앱 안에서 끝내게 한다 (TaamPayNavPlugin 등록 · 복귀 스킴 · 결제 앱 스킴)
#
# 왜 필요한가 — scripts/android_paynav.py 와 같은 사고(2026-11-16). iOS 도 allowNavigation 밖의
#   카카오 결제 페이지가 Safari 로 빠지고, successUrl 이 Safari(로그인 안 됨)에서 열린다.
#
# 무엇을 하나 (ios/ 는 저장소에 없다 — cap add 가 빌드마다 새로 만든다)
#   ① native/ios/TaamPayNavPlugin.swift → ios/App/App/ (Xcode 타깃 등록은 ios_paynav_xcodeproj.rb)
#   ② ios/App/App/capacitor.config.json 의 packageClassList 에 "TaamPayNavPlugin"
#      — npm 플러그인과 같은 등록 길(NSClassFromString). cap sync 가 이 목록을 다시 쓰므로
#        반드시 cap sync 뒤에 돈다. AppPlugin(@capacitor/app) 이 목록에 있는지도 본다.
#   ③ Info.plist CFBundleURLTypes 에 playtaam:// (결제 앱 → 앱 복귀 · 토스 card.appScheme)
#      ⚠ 구글 로그인 스텝이 CFBundleURLTypes:0 을 쓰므로 그 뒤에 돈다 — 새 항목으로 덧붙인다
#   ④ Info.plist LSApplicationQueriesSchemes 에 결제 앱 스킴 (토스 iOS 가이드 · 50개 이하)
#
#   여러 번 돌려도 같은 결과(멱등). 예상과 다르면 실패로 끝낸다.
#
# 사용: python3 scripts/ios_paynav.py   (저장소 루트 · cap sync ios 뒤)
# ═══════════════════════════════════════════════════════════════
import json
import os
import plistlib
import shutil
import sys

ROOT = os.environ.get('TAAM_ROOT', '.')
SRC = os.path.join(ROOT, 'native/ios/TaamPayNavPlugin.swift')
APP_DIR = os.path.join(ROOT, 'ios/App/App')
CAP_JSON = os.path.join(APP_DIR, 'capacitor.config.json')
INFO = os.path.join(APP_DIR, 'Info.plist')

PLUGIN_CLASS = 'TaamPayNavPlugin'
RETURN_SCHEME = 'playtaam'
URL_NAME = 'com.playtaam.app.payreturn'

# 토스페이먼츠 React Native SDK(convertUrl.ts)의 결제 앱 스킴 + 네이버 앱
QUERY_SCHEMES = [
    'kakaotalk', 'supertoss', 'ispmobile', 'kb-acp', 'newliiv', 'kbbank',
    'mpocket.online.ansimclick', 'lottesmartpay', 'lotteappcard', 'lpayapp', 'lmslpay',
    'cloudpay', 'hanawalletmembers', 'hdcardappcardansimclick', 'shinhan-sr-ansimclick',
    'wooripay', 'com.wooricard.wcard', 'newsmartpib', 'nhallonepayansimclick',
    'citimobileapp', 'shinsegaeeasypayment', 'naversearchthirdlogin', 'naversearchapp',
    'payco', 'kftc-bankpay',
]


def fail(msg):
    print('❌ ' + msg)
    sys.exit(1)


def copy_swift():
    if not os.path.exists(SRC):
        fail('%s 없음' % SRC)
    if not os.path.isdir(APP_DIR):
        fail('%s 없음 — cap add ios 가 먼저 돌아야 합니다' % APP_DIR)
    dst = os.path.join(APP_DIR, 'TaamPayNavPlugin.swift')
    shutil.copyfile(SRC, dst)
    print('✅ Swift 복사:', dst)


def patch_cap_json():
    if not os.path.exists(CAP_JSON):
        fail('%s 없음 — cap sync ios 가 먼저 돌아야 합니다' % CAP_JSON)
    cfg = json.load(open(CAP_JSON, encoding='utf-8'))
    lst = cfg.get('packageClassList')
    if not isinstance(lst, list):
        fail('packageClassList 가 목록이 아닙니다: %r' % (lst,))
    if 'AppPlugin' not in lst:
        fail('@capacitor/app(AppPlugin) 이 packageClassList 에 없습니다(npm install 확인): %r' % lst)
    if PLUGIN_CLASS in lst:
        print('ℹ️  packageClassList — 이미 있음')
    else:
        lst.append(PLUGIN_CLASS)
        cfg['packageClassList'] = lst
        with open(CAP_JSON, 'w', encoding='utf-8') as f:
            json.dump(cfg, f, indent='\t', ensure_ascii=False)
            f.write('\n')
        print('✅ packageClassList 에 %s 추가' % PLUGIN_CLASS)


def patch_info():
    if not os.path.exists(INFO):
        fail('%s 없음' % INFO)
    with open(INFO, 'rb') as f:
        pl = plistlib.load(f)

    types = pl.get('CFBundleURLTypes')
    if types is None:
        types = []
    if not isinstance(types, list):
        fail('CFBundleURLTypes 가 배열이 아닙니다')
    has = any(isinstance(t, dict) and RETURN_SCHEME in (t.get('CFBundleURLSchemes') or []) for t in types)
    if has:
        print('ℹ️  CFBundleURLTypes — %s:// 이미 있음' % RETURN_SCHEME)
    else:
        types.append({'CFBundleTypeRole': 'Editor', 'CFBundleURLName': URL_NAME,
                      'CFBundleURLSchemes': [RETURN_SCHEME]})
        print('✅ CFBundleURLTypes 에 %s:// 추가 (기존 %d개 유지)' % (RETURN_SCHEME, len(types) - 1))
    pl['CFBundleURLTypes'] = types

    q = pl.get('LSApplicationQueriesSchemes') or []
    if not isinstance(q, list):
        fail('LSApplicationQueriesSchemes 가 배열이 아닙니다')
    added = [s for s in QUERY_SCHEMES if s not in q]
    q = q + added
    if len(q) > 50:
        fail('LSApplicationQueriesSchemes 가 50개를 넘습니다(iOS 는 50개까지만 본다): %d' % len(q))
    pl['LSApplicationQueriesSchemes'] = q
    print('✅ LSApplicationQueriesSchemes — %d개 추가 (총 %d)' % (len(added), len(q)))

    with open(INFO, 'wb') as f:
        plistlib.dump(pl, f, sort_keys=False)


def verify():
    cfg = json.load(open(CAP_JSON, encoding='utf-8'))
    with open(INFO, 'rb') as f:
        pl = plistlib.load(f)
    schemes = [s for t in (pl.get('CFBundleURLTypes') or []) for s in (t.get('CFBundleURLSchemes') or [])]
    ok = (PLUGIN_CLASS in cfg.get('packageClassList', [])
          and os.path.exists(os.path.join(APP_DIR, 'TaamPayNavPlugin.swift'))
          and RETURN_SCHEME in schemes
          and 'kakaotalk' in (pl.get('LSApplicationQueriesSchemes') or []))
    print('==== 판정 ====')
    print('packageClassList =', cfg.get('packageClassList'))
    print('URL schemes      =', schemes)
    if not ok:
        fail('판정 실패')
    print('✅ iOS 결제 내비게이션 준비 완료 (Xcode 타깃 등록은 ios_paynav_xcodeproj.rb)')


def main():
    copy_swift()
    patch_cap_json()
    patch_info()
    verify()


if __name__ == '__main__':
    main()
