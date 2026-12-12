# رقم الإصدار والنشر (Versioning & Release)

## المبدأ: مصدر واحد للحقيقة

| المكان | الدور |
| --- | --- |
| `pubspec.yaml` → `version: 1.0.0+1` | **المصدر الوحيد.** `1.0.0` هو الرقم الذي يراه المستخدم، و`+1` هو `versionCode` في أندرويد. |
| `.github/workflows/release.yml` → وظيفة `prepare` | تقرأ الرقم، تحسب `versionCode` الجديد، وتُمرّره للبناء. |
| `lib/core/app_info.dart` | يستقبل الرقم وقت البناء بـ `--dart-define`، ويُعرض في **الإعدادات ← تحديث التطبيق**. قيمه المكتوبة في الملف ليست إلا احتياطاً حين لا يُمرَّر شيء. |

## كيف يتغيّر الرقم والبناء من Actions وحده

**لا حاجة لتعديل أي ملف من جهازك.** من GitHub:

> **Actions ← Release ← Run workflow ← فرع `main`**
> - `version`: اكتب الإصدار الجديد مثل `1.0.1` (اتركه فارغاً لاستخدام قيمة `pubspec.yaml`).
> - `publish`: **فعّله** لإنشاء الإصدار على صفحة Releases؛ إن تركته معطلاً يبقى البناء في Artifacts فقط.

ما يفعله المسار بعد ذلك:

1. **`prepare`** يحسب: `version` = المدخل (أو الوسم إن كان التشغيل بوسم، أو `pubspec.yaml`) و`build` = (أكبر `versionCode` بين `pubspec.yaml` والوسوم الموجودة) + ١. فلا يمكن أن يصدر رقم تثبيت مكرّر.
2. **`android`** يعيد كتابة سطر `version` في `pubspec.yaml` داخل مساحة البناء فقط (بلا commit)، يتحقق من مطابقته، ثم يبني:
   `flutter build apk --release --dart-define=APP_VERSION=1.0.1 --dart-define=APP_BUILD=2 --dart-define=APP_VERSION_TAG=bayan-v1.0.1`
   فتصبح `versionName` و`versionCode` في الـ APK والرقم المعروض في التطبيق واسم الملف **رقماً واحداً**.
3. **`windows`** يفعل الشيء نفسه لحزمة ويندوز.
4. **`release`** ينشئ الوسم `bayan-v1.0.1` على الالتزام المبني (إن لم يكن موجوداً)، يحسب `SHA256SUMS.txt`، وينشر:
   - `bayan-android-1.0.1.apk` و`bayan-android.apk`
   - `bayan-windows-1.0.1-x64.zip` و`bayan-windows-x64.zip`

النتيجة تظهر في صفحة الإصدارات داخل المستودع. **لا يذكر التطبيق هذه الصفحة ولا يفتحها**: لا رابط لمصدر المشروع ولا لصفحة التنزيل في أي شاشة، والتحديث يجري كله داخل التطبيق (`test/release_workflow_signing_test.dart` يفشل إن عاد رابط إلى `lib/presentation/`).

## الطرق الأخرى للتشغيل

```bash
# وسم صريح: يُبنى من الالتزام الموسوم ويُنشر على الوسم نفسه
git tag -a bayan-v1.0.1 -m "بَيَان 1.0.1" && git push origin bayan-v1.0.1
```

```bash
# متابعة النتيجة من سطر الأوامر
gh workflow run release.yml --ref main -f version=1.0.1 -f publish=true
gh run watch
```

## رفع الرقم في المستودع (اختياري لكن مستحسن)

البناء يعمل من المدخل مباشرة، لكن إبقاء `pubspec.yaml` مطابقاً للإصدار المنشور يجعل `flutter run` المحلي وأي بناء مستقبلي صحيحين:

```bash
python3 tools/bump_version.py --patch    # 1.0.0+1 -> 1.0.1+2
python3 tools/bump_version.py --minor    # 1.0.1+2 -> 1.1.0+3
python3 tools/bump_version.py --check    # طباعة الرقم الحالي فقط
```

`test/app_version_test.dart` يفشل إذا اختلف `pubspec.yaml` عن `AppInfo`، و`tools/test_release_version.py` يختبر منطق `prepare` نفسه على مستودعات git مؤقتة.

## قواعد لا تُخالف

1. **`+B` يزيد دائماً.** أندرويد يرفض تثبيت APK بـ `versionCode` مساوٍ أو أقل من المثبّت. المسار يضمن ذلك حسابياً، حتى لو نُسي رفع الرقم.
2. **التوقيع نفسه.** التحديث فوق نسخة قديمة يحفظ بيانات المستخدم بشرط بقاء `applicationId` = `com.techtouchai.bayan` والتوقيع بالمفتاح الرسمي الثابت (`release.jks`) نفسه في كل إصدار، من الأسرار `KEYSTORE_BASE64`, `KEYSTORE_STORE_PASSWORD`, `KEYSTORE_KEY_ALIAS`, `KEYSTORE_KEY_PASSWORD`. التفاصيل في [«التوقيع الرسمي الثابت»](#التوقيع-الرسمي-الثابت-signing).
3. **لا يُعاد استخدام إصدار قديم.** كل تشغيل يدوي ينشئ وسماً جديداً؛ والوسوم السابقة تبقى متاحة في صفحة `releases`.
4. **`main` هو الفرع الذي يُبنى.** التشغيل اليدوي يبني الفرع المختار في الواجهة؛ اختر `main` بعد دمج التعديلات.

## التوقيع الرسمي الثابت (Signing)

الاسم المستعار للمفتاح هو `Arabic-1s-id88`. التثبيت فوق نسخة موجودة ينجح فقط إذا
كانت الحزمتان موقّعتين بالشهادة نفسها؛ لذلك:

- **`release.yml`** يقرأ الأسرار الأربعة، يفكّ ترميز `KEYSTORE_BASE64` إلى
  `android/release.jks`، يكتب `android/key.properties`، ثم:
  - يسجّل بصمة الشهادة `SHA256` في ملخّص التشغيل (`RELEASE_CERT_SHA256`)؛
  - يبني بـ `-PrequireReleaseSigning=true`، فيفشل Gradle بدل الرجوع إلى مفتاح
    debug إن غاب المفتاح؛
  - يتحقق بـ `apksigner verify --print-certs` أن بصمة الـ APK الموقّع تساوي بصمة
    المفتاح، ويفشل التشغيل عند الاختلاف. فلا تُنشر حزمة لا تُثبَّت فوق القديمة.
- **`ci.yml`** يوقف التشغيل بخطأ `missing repository secrets` إن غاب أي سرّ من
  الأربعة، ثم يتحقق من بصمة الخزنة قبل البناء، ويبني بـ
  `-PrequireReleaseSigning=true`، ويفحص الـ APK بـ `apksigner` فيرفض أي بصمة
  غير `${RELEASE_CERT_SHA256}` ويرفض `CN=Android Debug`. **فلا يُبنى في CI أي
  تطبيق مؤقت**: لا توقيع بمفتاح debug ولا رجوع صامت.
- **البصمة الثابتة** `1D26A2BCF164786FDA53B515BEAF589F935365BA026AC0670FAEE1643D77B107`
  مكتوبة في `env` لكلٍّ من `ci.yml` و`release.yml` (مقارنة غير حساسة لحالة
  الأحرف)، و`test/release_workflow_signing_test.dart` يفشل إن اختُلفت أو حُذفت.
- **`key.properties` ناقص** (نسخة من مثال بلا كلمات المرور) لا يُعدّ خزنة صالحة:
  Gradle يفحص الحقول الأربعة كلها ويصرّح بالخطأ.
- **محلياً** يبقى `flutter build apk` يعمل بمفتاح debug مع تحذير صريح في سجل
  Gradle؛ لا تُوزّع تلك الحزمة، و`requireReleaseSigning=true` يمنعها حتى محلياً.

### إنشاء المفتاح (مرة واحدة، على جهاز موثوق)

```bash
KEYSTORE_STORE_PASSWORD='...' KEYSTORE_KEY_PASSWORD='...' \
KEYSTORE_KEY_ALIAS='Arabic-1s-id88' \
  tools/create_release_keystore.sh /secure/release.jks
```

يطبع السكربت VALUES الأربعة للأسرار وبصمة الشهادة. احتفظ بالملف خارج المستودع
وبنسخة احتياطية آمنة: فقدانه يعني تعذّر تثبيت أي إصدار مستقبلي فوق النسخ
المثبَّتة، ولا يمكن استعادته. ملفات `*.jks` و`android/key.properties`
مستثناة من Git (`.gitignore` و`android/.gitignore`).

## التحديث من داخل التطبيق

عند كل تشغيل يقرأ التطبيق
`GET https://api.github.com/repos/techtouchAI/Arabic-1s/releases/latest` (مهلة
١٥ ثانية). إذا كان الإصدار المنشور أحدث — ويُقارَن `X.Y.Z` ثم `versionCode`
المذكور في نص الإصدار — يظهر حوار التحديث على شاشة البدء مع زر تنزيل. زر
«الإعدادات ← تحديث التطبيق» يفتح الحوار نفسه ويعرض نتيجة الفحص ذاتها.

- **دون إنترنت** يظهر في الإعدادات «تعذّر التحقق التلقائي» فقط، ولا يظهر حوار
  عند البدء، ويبقى زر «التحقق من التحديث الآن» عاملاً لإعادة المحاولة.
- **لا شيء يُنزَّل أو يُثبَّت دون ضغط زر**: يُنزَّل الـ APK إلى مجلد مؤقت، ثم
  يُسلَّم إلى مثبّت النظام عبر `FileProvider`. إن لم يُمنح «تثبيت تطبيقات غير
  معروفة» يُفتح إعداد الصلاحية ويظهر تنبيه يشرح المفتاح المطلوب، ثم يُعاد
  المحاولة على الحزمة نفسها دون تنزيل جديد.
- **الصلاحية مُعلنة في البيان**: `REQUEST_INSTALL_PACKAGES` في
  `AndroidManifest.xml`. بدونها يعطّل Android ٨+ مفتاح «تثبيت تطبيقات غير
  معروفة» لهذا التطبيق (يظهر رمادياً غير قابل للتفعيل) ويرفض `installPackage()`
  بدء المثبّت، ويفحص `ci.yml` وجودها داخل APK المبني.
- **نص الإصدار** يجب أن يبقى حاوياً سطر `versionCode` كما يولّده `release.yml`؛
  بدونه يُعتمد رقم الوسم (`+B` إن وُجد، وإلا ٠).

## التحقق

```bash
python3 -m unittest discover -s tools -p 'test_release_version.py' -v
python3 -m unittest discover -s tools -p 'test_bump_version.py' -v
flutter analyze --fatal-infos --fatal-warnings
flutter test test/app_version_test.dart
flutter test test/app_update_test.dart
flutter test test/release_workflow_signing_test.dart
flutter test test/app_flow_and_layout_test.dart
```

مسار `Release` نفسه هو البوابة النهائية: إن نجح التشغيل فالحزمتان بُنيتا ونُشرتا فعلاً.
