package com.playtaam.app;
// 병합 전 매니페스트(App Links 스텝 + android_paynav.py 뒤)의 MainActivity 필터를 실제 android.content.IntentFilter 로 만들어
//   PackageManager 처럼 암시 인텐트를 맞춰 본다(startActivity 는 CATEGORY_DEFAULT 를 요구한다 · MATCH_DEFAULT_ONLY).
//   2026-11-16 적대 리뷰 3차: OPEN_TAAM(푸시 탭) · APPLINK-PATHS(App Links 는 루트만)
// 사용: java … com.playtaam.app.ManifestTest <AndroidManifest.xml>
import android.content.Intent;
import android.content.IntentFilter;
import android.net.Uri;
import android.os.PatternMatcher;
import java.util.*;
import javax.xml.parsers.DocumentBuilderFactory;
import org.w3c.dom.*;

public class ManifestTest {
  static int fails = 0, n = 0;
  static void ok(String name, boolean c) { n++; if (!c) { fails++; System.out.println("❌ " + name); } else System.out.println("✅ " + name); }
  static final String NS = "http://schemas.android.com/apk/res/android";
  static List<IntentFilter> filters = new ArrayList<>();

  static boolean resolves(Intent it) { return resolves(it, true); }
  /** startActivity 의 암시 인텐트는 CATEGORY_DEFAULT 를 요구한다(MATCH_DEFAULT_ONLY) — 런처 조회만 예외 */
  static boolean resolves(Intent it, boolean startActivity) {
    Set<String> cats = new HashSet<>(it.getCategories() == null ? Collections.<String>emptySet() : it.getCategories());
    if (startActivity) cats.add(Intent.CATEGORY_DEFAULT);
    for (IntentFilter f : filters) {
      int r = f.match(it.getAction(), it.getType(), it.getScheme(), it.getData(), cats, "test");
      if (r >= 0) return true;
    }
    return false;
  }
  static Intent view(String u) { Intent i = new Intent(Intent.ACTION_VIEW, Uri.parse(u)); i.addCategory(Intent.CATEGORY_BROWSABLE); return i; }

  public static void main(String[] a) throws Exception {
    DocumentBuilderFactory dbf = DocumentBuilderFactory.newInstance(); dbf.setNamespaceAware(true);
    Document doc = dbf.newDocumentBuilder().parse(new java.io.File(a[0]));
    NodeList acts = doc.getElementsByTagName("activity");
    for (int i = 0; i < acts.getLength(); i++) {
      Element act = (Element) acts.item(i);
      if (!act.getAttributeNS(NS, "name").endsWith("MainActivity")) continue;
      NodeList fl = act.getElementsByTagName("intent-filter");
      for (int j = 0; j < fl.getLength(); j++) {
        Element fe = (Element) fl.item(j);
        IntentFilter f = new IntentFilter();
        NodeList ch = fe.getChildNodes();
        for (int k = 0; k < ch.getLength(); k++) {
          if (!(ch.item(k) instanceof Element)) continue;
          Element e = (Element) ch.item(k);
          String tag = e.getTagName();
          if (tag.equals("action")) f.addAction(e.getAttributeNS(NS, "name"));
          else if (tag.equals("category")) f.addCategory(e.getAttributeNS(NS, "name"));
          else if (tag.equals("data")) {
            if (e.hasAttributeNS(NS, "scheme")) f.addDataScheme(e.getAttributeNS(NS, "scheme"));
            if (e.hasAttributeNS(NS, "host")) f.addDataAuthority(e.getAttributeNS(NS, "host"), null);
            if (e.hasAttributeNS(NS, "path")) f.addDataPath(e.getAttributeNS(NS, "path"), PatternMatcher.PATTERN_LITERAL);
            if (e.hasAttributeNS(NS, "pathPrefix")) f.addDataPath(e.getAttributeNS(NS, "pathPrefix"), PatternMatcher.PATTERN_PREFIX);
            if (e.hasAttributeNS(NS, "pathPattern")) f.addDataPath(e.getAttributeNS(NS, "pathPattern"), PatternMatcher.PATTERN_SIMPLE_GLOB);
          }
        }
        filters.add(f);
      }
    }
    ok("MainActivity 필터를 읽었다(" + filters.size() + "개)", filters.size() >= 4);
    // 푸시 탭 — FCM CommonNotificationBuilder: click_action 이 있으면 new Intent(click_action).setPackage(앱)
    Intent push = new Intent("OPEN_TAAM"); push.setPackage("com.playtaam.app"); push.putExtra("google.message_id", "0:1"); push.putExtra("url", "/?ticket=7");
    ok("푸시 탭 Intent(\"OPEN_TAAM\") → MainActivity 가 받는다(종전: 받는 화면 없음 — 아무 일도 안 일어남)", resolves(push));
    // App Links — 루트만
    ok("App Link 토스 successUrl /?toss_pay=success → 앱", resolves(view("https://taam-app.vercel.app/?toss_pay=success&paymentKey=k&orderId=taamtkt_1&amount=100")));
    ok("App Link 토스 failUrl /?toss_pay=fail → 앱", resolves(view("https://taam-app.vercel.app/?toss_pay=fail&code=USER_CANCEL")));
    ok("App Link 초대 playtaam.com/?invite= → 앱(앱이 그 주소로 연다)", resolves(view("https://playtaam.com/?invite=G1234567")));
    ok("App Link /?ticket= → 앱", resolves(view("https://taam-app.vercel.app/?ticket=1789")));
    ok("결제 링크 /pay/?t= → 앱이 받지 않는다(브라우저 — 결제 페이지가 사라지지 않게)", !resolves(view("https://taam-app.vercel.app/pay/?t=abc")));
    ok("명함 /card/ · 약관 /legal/ → 브라우저", !resolves(view("https://playtaam.com/card/x")) && !resolves(view("https://taam-app.vercel.app/legal/refund.html")));
    ok("주소만(경로 없음) → 브라우저(첫 화면이라 어느 쪽이든 같다)", !resolves(view("https://taam-app.vercel.app")));
    // 크롬 「TAAM 앱 열기」(1단계 index.html) — intent://taam-app.vercel.app/?toss_done=…#Intent;scheme=https;package=com.playtaam.app;end
    Intent done = Intent.parseUri("intent://taam-app.vercel.app/?toss_done=1&orderId=taamtkt_1#Intent;scheme=https;package=com.playtaam.app;end", Intent.URI_INTENT_SCHEME);
    done.addCategory(Intent.CATEGORY_BROWSABLE);
    ok("크롬 「TAAM 앱 열기」 intent → 앱", resolves(done));
    ok("결제 앱 복귀 playtaam:// → 앱", resolves(view("playtaam://pay")));
    Intent launcher = new Intent(Intent.ACTION_MAIN); launcher.addCategory(Intent.CATEGORY_LAUNCHER);
    ok("런처(queryIntentActivities MAIN·LAUNCHER) → 앱", resolves(launcher, false));
    ok("모르는 action → 안 받는다", !resolves(new Intent("com.example.OTHER")));
    System.out.println((fails == 0 ? "✅ 전부 통과 " : "❌ 실패 " + fails + " / ") + n + "건");
    System.exit(fails == 0 ? 0 : 1);
  }
}
