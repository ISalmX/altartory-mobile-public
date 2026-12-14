# رفع تطبيق الترتوري على TestFlight بدون ماك

كل الخطوات من المتصفح (ويندوز يكفي). ما في شهادات ولا CSR: GitHub بيوقّع تلقائيًا عبر مفتاح API.

## 1) سجّل التطبيق في App Store Connect (مرة وحدة)
1. developer.apple.com → Account → Membership details → انسخ **Team ID** (10 حروف/أرقام).
2. developer.apple.com → Certificates, IDs & Profiles → Identifiers → **+** → App IDs → App → Bundle ID (Explicit): `com.altartoryev.station`، الاسم: AlTartory EV. الإذن الوحيد المطلوب: لا شي إضافي. Register.
3. appstoreconnect.apple.com → Apps → **+** → New App: iOS، الاسم "الترتوري EV"، اللغة الأساسية Arabic، Bundle ID من القائمة، SKU: `altartory-ev-1`.

## 2) مفتاح API
appstoreconnect.apple.com → Users and Access → Integrations → App Store Connect API → **+** (Generate API Key): الاسم `github`، الصلاحية **Admin** (مطلوبة ليسوّي شهادة التوزيع تلقائيًا). نزّل ملف `.p8` (بينزل مرة وحدة بس!) وسجّل **Key ID** و**Issuer ID** (فوق الصفحة).

## 3) أسرار GitHub (Secrets)
في ريبو altartory-mobile → Settings → Secrets and variables → Actions → New repository secret. أربعة أسرار:
- `APPLE_TEAM_ID` = Team ID
- `ASC_KEY_ID` = Key ID
- `ASC_ISSUER_ID` = Issuer ID
- `ASC_KEY_P8` = افتح ملف `.p8` بالمفكرة وانسخ كل محتواه (من BEGIN لـ END)
لا تبعتهم لأي حدا، ولا لي بالشات.

## 4) شغّل البناء
تبويب Actions → **TestFlight** → Run workflow. بياخد 10–20 دقيقة. إذا نجح، بعد حوالي 10-30 دقيقة بيظهر البيلد في App Store Connect → التطبيق → TestFlight.

## 5) ركّبه على تلفونك
1. App Store Connect → Users and Access → أضف نفسك (أو تأكد إنك موجود) بدور Admin.
2. التطبيق → TestFlight → Internal Testing → **+** مجموعة جديدة → أضف نفسك → أضف البيلد.
3. على الآيفون نزّل تطبيق **TestFlight** من App Store، سجّل بنفس Apple ID، وبيطلع لك التطبيق جاهز للتثبيت. (الاختبار الداخلي ما بدو مراجعة من أبل.)
عند الأسئلة "Export Compliance": جاوب لا (المفتاح موجود بالتطبيق أصلًا).

## 6) إذا فشل البناء
افتح الـ run → انسخ آخر 30 سطر من الخطأ وابعتهم لي (بدون أي سر).
