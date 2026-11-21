#!/usr/bin/env python3
# 출시 다음 단계(codemagic.yaml) 회귀 — 2026-11-16 적대 리뷰 S2-BUILD-3
#   두 워크플로 끝의 「출시 다음 단계」 스텝이 있는지, 거기 찍는 번호가 앱이 읽는 빌드 번호
#   (「빌드 버전을 User-Agent 에 새김」의 APP_UA_BUILD — taamCheckAppUpdate 가 app_config.app_version 과 견준다)와
#   같은 식인지, 그 플랫폼의 app_version SQL 을 찍는지 실제로 bash 로 돌려 본다.
# 사용: python3 native/test/release_check.py <codemagic.yaml>
import os
import re
import subprocess
import sys

try:
    import yaml
except ImportError:
    print('ⓘ PyYAML 없음 — 건너뜀')
    sys.exit(0)

d = yaml.safe_load(open(sys.argv[1], encoding='utf-8'))
fails = 0


def ok(name, c):
    global fails
    print(('✅ ' if c else '❌ ') + name)
    if not c:
        fails += 1


def run(script, env):
    e = dict(os.environ)
    e.update(env)
    r = subprocess.run(['bash', '-c', script], capture_output=True, text=True, env=e)
    return r.returncode, r.stdout + r.stderr


for wf, plat, store in (('ios-capacitor-workflow', 'ios', 'App Store'), ('android-capacitor-workflow', 'android', 'Play')):
    steps = d['workflows'][wf]['scripts']
    ua = [s for s in steps if 'APP_UA_BUILD' in s.get('script', '')]
    rel = [s for s in steps if s.get('name', '').startswith('출시 다음 단계')]
    ok('%s: 「출시 다음 단계」 스텝이 있다' % plat, len(rel) == 1)
    if len(rel) != 1 or len(ua) != 1:
        continue
    ok('%s: 「출시 다음 단계」는 맨 끝(빌드·포함 확인 뒤)' % plat, steps[-1] is rel[0])
    env = {'BUILD_NUMBER': '37', 'MARKETING_VERSION': '1.04'}
    m = re.search(r'APP_UA_BUILD="(\$\(\([^"]+\)\))"', ua[0]['script'])
    _, ua_out = run('echo ' + m.group(1), env) if m else (1, '')
    code, out = run(rel[0]['script'], env)
    num = ua_out.strip()
    ok('%s: 스텝이 성공으로 끝난다(빌드를 세우지 않는다)' % plat, code == 0)
    ok('%s: 찍는 번호 = 앱이 읽는 빌드 번호(UA %s)' % (plat, num), bool(num) and ("'%s'::jsonb" % num) in out)
    ok('%s: 그 플랫폼의 app_version 을 올리는 SQL' % plat,
       ("'{%s,latest_build}'" % plat) in out and "key = 'app_version'" in out and ("'{%s,min_build}'" % ('android' if plat == 'ios' else 'ios')) not in out)
    ok('%s: 「실제로 출시된 뒤에만」 · %s 안내' % (plat, store), '실제로 출시된 뒤에만' in out and store in out)
    # 🆕 2026-11-21(출시 검토 S2-AND-ERRRET) 결제 복귀 순간 연결이 끊긴 경우(비행기 모드)의 「결제 확인 다시 시도」 실기기 확인 — 두 플랫폼 모두
    ok('%s: 실기기 확인에 「비행기 모드 → 결제 확인 다시 시도」가 있다' % plat, '비행기 모드' in out and '결제 확인 다시 시도' in out)
andw = d['workflows']['android-capacitor-workflow']
ok('android: 자동 트리거 없음을 스텝이 전제한다(triggering 이 생기면 이 검사를 고친다)', 'triggering' not in andw)
print('──────── 실패 %d' % fails)
sys.exit(1 if fails else 0)
