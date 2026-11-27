package com.playtaam.app;
// 결제 내비게이션 판단 로직 회귀 — native/test/t_paynav.sh 가 실제 안드로이드 프레임워크(android-all)로 돌린다
import android.content.Intent;
import android.net.Uri;
import java.util.*;
public class DecideTest {
  static int fails = 0, n = 0;
  static void eq(String name, int want, int got) { n++; if (want != got) { fails++; System.out.println("❌ " + name + " want=" + want + " got=" + got); } else System.out.println("✅ " + name); }
  static void ok(String name, boolean c) { n++; if (!c) { fails++; System.out.println("❌ " + name); } else System.out.println("✅ " + name); }
  public static void main(String[] a) throws Exception {
    Set<String> app = new HashSet<>(Arrays.asList("taam-app.vercel.app", "localhost"));
    String APP = "https://taam-app.vercel.app/?x=1", TOSS = "https://pay.tosspayments.com/v2/abc", KAKAO = "https://online-pay.kakao.com/mockup/v1/T123/mInfo";
    int D = TaamPayNavPlugin.DEFAULT, W = TaamPayNavPlugin.IN_WEBVIEW, I = TaamPayNavPlugin.LAUNCH_INTENT, S = TaamPayNavPlugin.LAUNCH_SCHEME;
    // 앱 화면에서
    eq("앱→토스 결제창(3단)", W, TaamPayNavPlugin.decide(Uri.parse("https://pay.tosspayments.com/x"), APP, app));
    eq("앱→토스 4단 호스트", W, TaamPayNavPlugin.decide(Uri.parse("https://a.b.tosspayments.com/x"), APP, app));
    eq("앱→toss.im", W, TaamPayNavPlugin.decide(Uri.parse("https://pay.toss.im/x"), APP, app));
    eq("앱→앱(같은 호스트)", D, TaamPayNavPlugin.decide(Uri.parse("https://taam-app.vercel.app/legal/refund.html"), APP, app));
    eq("앱→외부 링크(타벨로그) 종전대로 크롬", D, TaamPayNavPlugin.decide(Uri.parse("https://tabelog.com/x"), APP, app));
    eq("앱→카카오 채널 링크 종전대로", D, TaamPayNavPlugin.decide(Uri.parse("https://pf.kakao.com/_abc"), APP, app));
    eq("앱→play 스토어", D, TaamPayNavPlugin.decide(Uri.parse("https://play.google.com/store/apps/details?id=com.playtaam.app"), APP, app));
    eq("앱→tel:", D, TaamPayNavPlugin.decide(Uri.parse("tel:0212345678"), APP, app));
    eq("앱→mailto:", D, TaamPayNavPlugin.decide(Uri.parse("mailto:a@b.c"), APP, app));
    eq("앱→kakaotalk:// (알려진 결제 스킴)", S, TaamPayNavPlugin.decide(Uri.parse("kakaotalk://kakaopay/pg?url=x"), APP, app));
    eq("앱→intent://", I, TaamPayNavPlugin.decide(Uri.parse("intent://x#Intent;scheme=y;end"), APP, app));
    eq("앱→data:", D, TaamPayNavPlugin.decide(Uri.parse("data:text/html,hi"), APP, app));
    eq("앱→about:blank", D, TaamPayNavPlugin.decide(Uri.parse("about:blank"), APP, app));
    // 결제 화면(토스·카카오)에서
    eq("토스→카카오 결제 페이지 앱 안", W, TaamPayNavPlugin.decide(Uri.parse(KAKAO), TOSS, app));
    eq("토스→카드사 페이지 앱 안", W, TaamPayNavPlugin.decide(Uri.parse("https://mpi.hyundaicard.com/x"), TOSS, app));
    eq("카카오→토스 콜백 앱 안", W, TaamPayNavPlugin.decide(Uri.parse("https://api.tosspayments.com/cb"), KAKAO, app));
    eq("카카오→successUrl(앱) 기본=앱 안", D, TaamPayNavPlugin.decide(Uri.parse("https://taam-app.vercel.app/?toss_pay=success&paymentKey=k&orderId=taamtkt_1&amount=100"), KAKAO, app));
    eq("카카오→intent://카카오톡", I, TaamPayNavPlugin.decide(Uri.parse("intent://kakaopay/pg?url=https%3A%2F%2Fx#Intent;scheme=kakaotalk;package=com.kakao.talk;end"), KAKAO, app));
    eq("카카오→kakaotalk://", S, TaamPayNavPlugin.decide(Uri.parse("kakaotalk://kakaopay/pg?url=x"), KAKAO, app));
    eq("카드사→ispmobile://", S, TaamPayNavPlugin.decide(Uri.parse("ispmobile://TID=1"), TOSS, app));
    eq("결제 중 모르는 스킴(은행앱)", S, TaamPayNavPlugin.decide(Uri.parse("newbankapp://pay?x=1"), TOSS, app));
    eq("결제 중 market://", S, TaamPayNavPlugin.decide(Uri.parse("market://details?id=com.kakao.talk"), TOSS, app));
    eq("결제 중 play 스토어 https → 스토어 앱(기본)", D, TaamPayNavPlugin.decide(Uri.parse("https://play.google.com/store/apps/details?id=x"), TOSS, app));
    eq("결제 중 tel:", S, TaamPayNavPlugin.decide(Uri.parse("tel:15881234"), TOSS, app));
    eq("결제 중 about:blank iframe", D, TaamPayNavPlugin.decide(Uri.parse("about:blank"), TOSS, app));
    eq("결제 중 javascript:", D, TaamPayNavPlugin.decide(Uri.parse("javascript:void(0)"), TOSS, app));
    // 현재 주소를 모를 때·오류 화면
    eq("현재 null → 외부 링크 기본", D, TaamPayNavPlugin.decide(Uri.parse("https://tabelog.com"), null, app));
    eq("현재 about:blank → 기본", D, TaamPayNavPlugin.decide(Uri.parse("https://tabelog.com"), "about:blank", app));
    eq("오류 화면(localhost) → 외부 링크 기본", D, TaamPayNavPlugin.decide(Uri.parse("https://tabelog.com"), "https://localhost/error.html", app));
    eq("대문자 호스트·스킴", W, TaamPayNavPlugin.decide(Uri.parse("HTTPS://PAY.TOSSPAYMENTS.COM/x"), APP, app));
    eq("대문자 앱 호스트", D, TaamPayNavPlugin.decide(Uri.parse("https://TAAM-APP.vercel.app/?toss_pay=success"), KAKAO, app));
    eq("가짜 토스 접미(eviltosspayments.com)", D, TaamPayNavPlugin.decide(Uri.parse("https://eviltosspayments.com/x"), APP, app));
    eq("null url", D, TaamPayNavPlugin.decide(null, APP, app));
    // 리다이렉트 사슬 — 앱 화면이 아직 「커밋된」 채 토스 → 302 → 카카오 (getUrl() 은 앱 화면)
    eq("사슬: 앱(커밋)→카카오, 방금 토스로 보냄 → 앱 안", W, TaamPayNavPlugin.decide(Uri.parse(KAKAO), APP, app, true));
    eq("사슬: 방금 토스로 보냄 → intent://", I, TaamPayNavPlugin.decide(Uri.parse("intent://x#Intent;scheme=kakaotalk;end"), APP, app, true));
    eq("사슬: 방금 토스로 보냄 → 은행 앱 스킴", S, TaamPayNavPlugin.decide(Uri.parse("newbankapp://x"), APP, app, true));
    eq("사슬 중 successUrl(앱) → 기본(앱 안)", D, TaamPayNavPlugin.decide(Uri.parse("https://taam-app.vercel.app/?toss_pay=success"), APP, app, true));
    eq("사슬 중 play 스토어 → 기본(스토어 앱)", D, TaamPayNavPlugin.decide(Uri.parse("https://play.google.com/store/apps/details?id=x"), APP, app, true));
    eq("토스로 보낸 적 없음 → 앱 화면의 카카오 링크는 종전대로", D, TaamPayNavPlugin.decide(Uri.parse(KAKAO), APP, app, false));
    // 「토스로 보냄」 시각 — 찍기·지우기 (2026-11-16 적대 리뷰: 결제 페이지 안의 토스 이동이 시각을 늘려 돌아온 앱 화면의 외부 링크가 갇혔다)
    ok("찍기: 앱 화면→토스", TaamPayNavPlugin.marksPayStart(Uri.parse(TOSS), APP, app));
    ok("찍기: 현재 모름→토스", TaamPayNavPlugin.marksPayStart(Uri.parse(TOSS), null, app));
    ok("찍기 안 함: 카카오→토스(이미 결제 중)", !TaamPayNavPlugin.marksPayStart(Uri.parse("https://api.tosspayments.com/cb"), KAKAO, app));
    ok("찍기 안 함: 토스→토스", !TaamPayNavPlugin.marksPayStart(Uri.parse(TOSS), TOSS, app));
    ok("찍기 안 함: 앱 화면→카카오(토스 아님)", !TaamPayNavPlugin.marksPayStart(Uri.parse(KAKAO), APP, app));
    ok("찍기 안 함: 가짜 토스 접미", !TaamPayNavPlugin.marksPayStart(Uri.parse("https://eviltosspayments.com/x"), APP, app));
    ok("찍기 안 함: intent://", !TaamPayNavPlugin.marksPayStart(Uri.parse("intent://pay.tosspayments.com#Intent;end"), APP, app));
    ok("지우기: successUrl", TaamPayNavPlugin.isAppUrl(Uri.parse("https://taam-app.vercel.app/?toss_pay=success&orderId=taamtkt_1"), app));
    ok("지우기: 대문자 앱 호스트 failUrl", TaamPayNavPlugin.isAppUrl(Uri.parse("HTTPS://TAAM-APP.VERCEL.APP/?toss_pay=fail"), app));
    ok("안 지움: 카카오·토스·앱 스킴·null", !TaamPayNavPlugin.isAppUrl(Uri.parse(KAKAO), app) && !TaamPayNavPlugin.isAppUrl(Uri.parse(TOSS), app)
        && !TaamPayNavPlugin.isAppUrl(Uri.parse("playtaam://taam-app.vercel.app/x"), app) && !TaamPayNavPlugin.isAppUrl(null, app));
    // 앱 호스트 읽기
    Set<String> h = new HashSet<>(); TaamPayNavPlugin.addHostOf(h, "https://taam-app.vercel.app"); TaamPayNavPlugin.addHostOf(h, null); TaamPayNavPlugin.addHostOf(h, "");
    ok("addHostOf", h.equals(new HashSet<>(Arrays.asList("taam-app.vercel.app"))));
    ok("isPackageName ok", TaamPayNavPlugin.isPackageName("com.kakao.talk"));
    ok("isPackageName 주입 차단", !TaamPayNavPlugin.isPackageName("com.x&id=evil") && !TaamPayNavPlugin.isPackageName("nodot") && !TaamPayNavPlugin.isPackageName(null));
    // intent 정리 — 크롬 ExternalNavigationHandler.sanitizeQueryIntentActivitiesIntent 와 똑같이
    //   2026-11-16 적대 리뷰(S2-AND-R1): 첫 판은 selector 와 크롬이 지우는 실행 플래그를 남겼다 — 아래 「selector 없음」·「플래그」 는 옛 판에서 ❌
    Intent it = Intent.parseUri("intent://kakaopay/pg?url=https%3A%2F%2Fx#Intent;scheme=kakaotalk;package=com.kakao.talk;S.browser_fallback_url=https%3A%2F%2Fm.kakaopay.com%2Ff;launchFlags=0x400000C3;component=com.evil/.X;end", Intent.URI_INTENT_SCHEME);
    TaamPayNavPlugin.sanitize(it);
    ok("intent data = kakaotalk://kakaopay/pg?...", "kakaotalk://kakaopay/pg?url=https%3A%2F%2Fx".equals(String.valueOf(it.getData())));
    ok("intent package", "com.kakao.talk".equals(it.getPackage()));
    ok("intent BROWSABLE", it.hasCategory(Intent.CATEGORY_BROWSABLE));
    ok("intent component 비움", it.getComponent() == null);
    ok("intent URI 권한 플래그 제거", (it.getFlags() & (Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_WRITE_URI_PERMISSION)) == 0);
    ok("intent 크롬 허용 밖 플래그 제거(NO_HISTORY)", (it.getFlags() & 0x40000000) == 0); ok("intent PERSISTABLE·PREFIX 제거", (it.getFlags() & 0xC0) == 0);
    ok("browser_fallback_url", "https://m.kakaopay.com/f".equals(it.getStringExtra("browser_fallback_url")));
    int allowed = Intent.FLAG_EXCLUDE_STOPPED_PACKAGES | Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_MATCH_EXTERNAL
        | Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_MULTIPLE_TASK | Intent.FLAG_ACTIVITY_NEW_DOCUMENT | Intent.FLAG_ACTIVITY_RETAIN_IN_RECENTS | Intent.FLAG_ACTIVITY_LAUNCH_ADJACENT;
    ok("허용 목록 = 크롬 ALLOWED_INTENT_FLAGS", TaamPayNavPlugin.ALLOWED_INTENT_FLAGS == allowed);
    // CLEAR_TASK(0x8000) · FORWARD_RESULT(0x2000000) · EXCLUDE_FROM_RECENTS(0x800000) · REORDER_TO_FRONT(0x20000) · CLEAR_TOP(0x4000000) · NEW_TASK(0x10000000)
    Intent fl = Intent.parseUri("intent://x#Intent;scheme=kakaotalk;launchFlags=0x16828000;end", Intent.URI_INTENT_SCHEME);
    TaamPayNavPlugin.sanitize(fl);
    ok("플래그: CLEAR_TASK·FORWARD_RESULT·EXCLUDE_FROM_RECENTS·REORDER_TO_FRONT 제거, CLEAR_TOP·NEW_TASK 유지", fl.getFlags() == (Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_NEW_TASK));
    Intent it2 = Intent.parseUri("intent:#Intent;action=android.intent.action.VIEW;SEL;component=a.b/.C;end", Intent.URI_INTENT_SCHEME);
    TaamPayNavPlugin.sanitize(it2);
    ok("selector 없앰(크롬 setSelector(null) · crbug.com/1254422)", it2.getSelector() == null);
    Intent it3 = Intent.parseUri("intent:alert(1)#Intent;scheme=javascript;action=android.intent.action.VIEW;SEL;action=android.intent.action.VIEW;category=android.intent.category.BROWSABLE;scheme=https;package=com.example.browser;end", Intent.URI_INTENT_SCHEME);
    String selPkg = TaamPayNavPlugin.selectorPackage(it3);
    TaamPayNavPlugin.sanitize(it3);
    ok("selector 의 package 는 정리 전에 읽는다(스토어 대체 경로)", "com.example.browser".equals(selPkg) && it3.getSelector() == null && it3.getPackage() == null);
    ok("javascript: 데이터 intent 는 띄우지 않는다", TaamPayNavPlugin.isBlockedIntent(it3));
    ok("content: 데이터 intent 는 띄우지 않는다", TaamPayNavPlugin.isBlockedIntent(Intent.parseUri("intent://com.evil.provider/x#Intent;scheme=content;end", Intent.URI_INTENT_SCHEME)));
    ok("file: 데이터 intent 는 띄우지 않는다", TaamPayNavPlugin.isBlockedIntent(Intent.parseUri("intent:///sdcard/x#Intent;scheme=file;end", Intent.URI_INTENT_SCHEME)));
    ok("chrome: · about: 데이터 intent 는 띄우지 않는다", TaamPayNavPlugin.isBlockedIntent(Intent.parseUri("intent://settings#Intent;scheme=chrome;end", Intent.URI_INTENT_SCHEME))
        && TaamPayNavPlugin.isBlockedIntent(Intent.parseUri("intent:blank#Intent;scheme=about;end", Intent.URI_INTENT_SCHEME)));
    ok("카카오톡·ISP·https·데이터 없음 intent 는 띄운다", !TaamPayNavPlugin.isBlockedIntent(it) && !TaamPayNavPlugin.isBlockedIntent(Intent.parseUri("intent://TID=1#Intent;scheme=ispmobile;package=kvp.jjy.MispAndroid320;end", Intent.URI_INTENT_SCHEME))
        && !TaamPayNavPlugin.isBlockedIntent(Intent.parseUri("intent://m.kakaopay.com/x#Intent;scheme=https;end", Intent.URI_INTENT_SCHEME))
        && !TaamPayNavPlugin.isBlockedIntent(Intent.parseUri("intent:#Intent;action=android.intent.action.VIEW;package=com.kakao.talk;end", Intent.URI_INTENT_SCHEME)));
    // 결제 페이지의 오류 화면 (2026-11-16 적대 리뷰 S2-AND-R2) — 결제 페이지 메인 프레임 오류만 errorPath 로 안 갈아 끼운다
    ok("오류: 카카오 메인 프레임 → WebView 자기 오류 화면", TaamPayNavPlugin.keepsOwnErrorPage(Uri.parse(KAKAO), true, app));
    ok("오류: 토스 콜백 메인 프레임 → 자기 오류 화면", TaamPayNavPlugin.keepsOwnErrorPage(Uri.parse("https://api.tosspayments.com/cb"), true, app));
    ok("오류: 카드사 http(평문) 메인 프레임 → 자기 오류 화면", TaamPayNavPlugin.keepsOwnErrorPage(Uri.parse("http://mpi.card.example/x"), true, app));
    ok("오류: 앱 화면(successUrl) → 종전대로 error.html", !TaamPayNavPlugin.keepsOwnErrorPage(Uri.parse("https://taam-app.vercel.app/?toss_pay=success"), true, app));
    ok("오류: 대문자 앱 호스트 → 종전대로", !TaamPayNavPlugin.keepsOwnErrorPage(Uri.parse("https://TAAM-APP.VERCEL.APP/"), true, app));
    ok("오류: localhost(error.html 자신) → 종전대로", !TaamPayNavPlugin.keepsOwnErrorPage(Uri.parse("https://localhost/error.html"), true, app));
    ok("오류: 하위 프레임 → 종전대로(Capacitor 도 메인 프레임만 갈아 끼운다)", !TaamPayNavPlugin.keepsOwnErrorPage(Uri.parse(KAKAO), false, app));
    ok("오류: null · data: → 종전대로", !TaamPayNavPlugin.keepsOwnErrorPage(null, true, app) && !TaamPayNavPlugin.keepsOwnErrorPage(Uri.parse("data:text/html,x"), true, app));
    // 다시 만들어진 앱의 처음 인텐트 (2026-11-16 적대 리뷰 S2-BUILD-2)
    Intent link = new Intent(Intent.ACTION_VIEW, Uri.parse("https://taam-app.vercel.app/?toss_pay=success&paymentKey=k&orderId=taamtkt_1&amount=100"));
    ok("처음 인텐트: 새로 연 App Link → 그대로(처음 한 번은 받아야 한다)", !TaamPayNavPlugin.isStaleLaunch(false, link));
    ok("처음 인텐트: 프로세스 복원(savedInstanceState) → 바꾼다", TaamPayNavPlugin.isStaleLaunch(true, link));
    Intent hist = new Intent(link); hist.addFlags(Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY);
    ok("처음 인텐트: 최근 앱에서 다시 엶 → 바꾼다", TaamPayNavPlugin.isStaleLaunch(false, hist));
    Intent push = new Intent(Intent.ACTION_MAIN); push.putExtra("google.message_id", "1"); push.addFlags(Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY);
    ok("처음 인텐트: 최근 앱의 푸시 탭 → 바꾼다", TaamPayNavPlugin.isStaleLaunch(false, push));
    Intent launcher = new Intent(Intent.ACTION_MAIN); launcher.addCategory(Intent.CATEGORY_LAUNCHER);
    ok("처음 인텐트: 런처 시작 → 바꿀 것 없음", !TaamPayNavPlugin.isStaleLaunch(true, launcher) && !TaamPayNavPlugin.isStaleLaunch(false, null));
    // 푸시 탭(FCM click_action OPEN_TAAM — 2026-11-16 적대 리뷰 3차 OPEN_TAAM): 새로 연 것은 그대로, 다시 만들어진 것은 바꾼다
    Intent ot = new Intent("OPEN_TAAM"); ot.setPackage("com.playtaam.app"); ot.putExtra("google.message_id", "0:1"); ot.putExtra("url", "/?ticket=1");
    ok("처음 인텐트: 새로 연 푸시 탭(OPEN_TAAM) → 그대로(푸시 플러그인이 받아야 한다)", !TaamPayNavPlugin.isStaleLaunch(false, ot));
    Intent oth = new Intent(ot); oth.addFlags(Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY);
    ok("처음 인텐트: 최근 앱의 푸시 탭(OPEN_TAAM) → 바꾼다(옛 푸시 url 을 또 열지 않게)", TaamPayNavPlugin.isStaleLaunch(false, oth) && TaamPayNavPlugin.isStaleLaunch(true, ot));
    // 웹 권한 출처 (2026-11-16 적대 리뷰 3차 S2R2-AND-B1) — 앱 · tosspayments.com 만 Capacitor 그대로
    ok("권한 출처: 앱 · 대문자 · 끝 슬래시", TaamPayNavPlugin.isTrustedOrigin("https://taam-app.vercel.app", app) && TaamPayNavPlugin.isTrustedOrigin("HTTPS://TAAM-APP.VERCEL.APP/", app));
    ok("권한 출처: 오류 화면 localhost · 토스(하위 도메인 깊이 무관)", TaamPayNavPlugin.isTrustedOrigin("https://localhost/", app) && TaamPayNavPlugin.isTrustedOrigin("https://pay.tosspayments.com", app)
        && TaamPayNavPlugin.isTrustedOrigin("https://a.b.tosspayments.com/", app));
    ok("권한 출처: 카카오 · 카드사 · toss.im(1.03 에서도 앱 밖) · 아무 사이트 = 아님", !TaamPayNavPlugin.isTrustedOrigin("https://online-pay.kakao.com", app)
        && !TaamPayNavPlugin.isTrustedOrigin("https://mpi.hyundaicard.com", app) && !TaamPayNavPlugin.isTrustedOrigin("https://pay.toss.im", app)
        && !TaamPayNavPlugin.isTrustedOrigin("https://promo.example", app));
    ok("권한 출처: 흉내 · 불투명 · 빈 값 · 다른 스킴 = 아님", !TaamPayNavPlugin.isTrustedOrigin("https://taam-app.vercel.app.evil.example", app)
        && !TaamPayNavPlugin.isTrustedOrigin("https://eviltosspayments.com", app) && !TaamPayNavPlugin.isTrustedOrigin("null", app)
        && !TaamPayNavPlugin.isTrustedOrigin(null, app) && !TaamPayNavPlugin.isTrustedOrigin("", app) && !TaamPayNavPlugin.isTrustedOrigin("file:///x", app)
        && !TaamPayNavPlugin.isTrustedOrigin("data:text/html,x", app));
    // 하위 프레임 앱 실행 (S2R2-AND-B2) — 결제 중이 아닌 화면 · 하위 프레임 · 제스처 없음 · 앱 스킴만 막는다
    ok("하위 프레임: 앱 화면 · 제스처 없음 · intent:// · 앱 스킴 = 막음", TaamPayNavPlugin.blocksFrameAppLaunch(Uri.parse("intent://x#Intent;scheme=y;end"), false, false, false)
        && TaamPayNavPlugin.blocksFrameAppLaunch(Uri.parse("kakaotalk://x"), false, false, false) && TaamPayNavPlugin.blocksFrameAppLaunch(Uri.parse("market://details?id=x"), false, false, false));
    ok("하위 프레임: 메인 프레임 · 제스처 있음 · 결제 중 = 막지 않음", !TaamPayNavPlugin.blocksFrameAppLaunch(Uri.parse("kakaotalk://x"), true, false, false)
        && !TaamPayNavPlugin.blocksFrameAppLaunch(Uri.parse("kakaotalk://x"), false, true, false) && !TaamPayNavPlugin.blocksFrameAppLaunch(Uri.parse("ispmobile://x"), false, false, true));
    ok("하위 프레임: http(s) · about · data · blob = 막지 않음", !TaamPayNavPlugin.blocksFrameAppLaunch(Uri.parse("https://x.example"), false, false, false)
        && !TaamPayNavPlugin.blocksFrameAppLaunch(Uri.parse("about:blank"), false, false, false) && !TaamPayNavPlugin.blocksFrameAppLaunch(Uri.parse("data:text/html,x"), false, false, false)
        && !TaamPayNavPlugin.blocksFrameAppLaunch(Uri.parse("blob:https://x/1"), false, false, false) && !TaamPayNavPlugin.blocksFrameAppLaunch(null, false, false, false));
    // 결제 복귀 주소 실패 → 결제키를 실은 오류 화면 (2026-11-20 적대 리뷰 4차 · S2R3-IOS-1 과 같은 처리) — 옛 판(cfda4d5)엔 함수가 없다(리플렉션 · ❌)
    java.lang.reflect.Method rem = null;
    try { rem = TaamPayNavPlugin.class.getDeclaredMethod("returnErrorUrl", Uri.class, boolean.class, Set.class, String.class); rem.setAccessible(true); } catch (NoSuchMethodException e) { }
    Set<String> srv = new HashSet<>(Arrays.asList("taam-app.vercel.app"));
    String ERR = "https://localhost/error.html";
    ok("복귀 실패: 함수 있음(returnErrorUrl)", rem != null);
    if (rem != null) {
      String r1 = (String) rem.invoke(null, Uri.parse("https://taam-app.vercel.app/?toss_pay=success&paymentKey=tgen_1&orderId=taamtkt_1&amount=100#access_token=x"), true, srv, ERR);
      ok("복귀 실패: successUrl → error.html?pay=1&ret=<인코딩 · 조각 버림>", (ERR + "?pay=1&ret=" + Uri.encode("https://taam-app.vercel.app/?toss_pay=success&paymentKey=tgen_1&orderId=taamtkt_1&amount=100")).equals(r1));
      ok("복귀 실패: 카드 등록 복귀(toss_billing) · 토스가 붙인 message(%인코딩·+)", rem.invoke(null, Uri.parse("https://taam-app.vercel.app/?toss_billing=fail&code=X&message=%EC%B7%A8%EC%86%8C+됨"), true, srv, ERR) == null
          && rem.invoke(null, Uri.parse("https://taam-app.vercel.app/?toss_billing=fail&code=X&message=%EC%B7%A8%EC%86%8C+%EB%90%A8"), true, srv, ERR) != null);
      ok("복귀 실패: 결제 복귀가 아닌 앱 주소 · /pay/ · http · 다른 호스트 · localhost · 하위 프레임 · 쿼리 없음 = null(종전)",
         rem.invoke(null, Uri.parse("https://taam-app.vercel.app/?ticket=1"), true, srv, ERR) == null
         && rem.invoke(null, Uri.parse("https://taam-app.vercel.app/pay/?toss_pay=success"), true, srv, ERR) == null
         && rem.invoke(null, Uri.parse("http://taam-app.vercel.app/?toss_pay=success"), true, srv, ERR) == null
         && rem.invoke(null, Uri.parse("https://evil.example/?toss_pay=success"), true, srv, ERR) == null
         && rem.invoke(null, Uri.parse("https://localhost/?toss_pay=success"), true, srv, ERR) == null
         && rem.invoke(null, Uri.parse("https://taam-app.vercel.app/?toss_pay=success"), false, srv, ERR) == null
         && rem.invoke(null, Uri.parse("https://taam-app.vercel.app/"), true, srv, ERR) == null
         && rem.invoke(null, Uri.parse("https://taam-app.vercel.app/?xtoss_pay=success"), true, srv, ERR) == null);
      ok("복귀 실패: 쿼리에 따옴표·꺾쇠(%가 아닌 날 글자)가 있으면 null — error.html 이 그대로 다시 열 모양만",
         rem.invoke(null, Uri.parse("https://taam-app.vercel.app/?toss_pay=success&x=\"><b>"), true, srv, ERR) == null);
    }
    System.out.println((fails == 0 ? "✅ 전부 통과 " : "❌ 실패 " + fails + " / ") + n + "건");
    System.exit(fails == 0 ? 0 : 1);
  }
}
