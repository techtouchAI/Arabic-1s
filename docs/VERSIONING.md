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

النتيجة تظهر في <https://github.com/techtouchAI/Arabic-1s/releases/latest> وهي الصفحة التي يفتحها زر «فتح صفحة تحديث التطبيق» داخل التطبيق.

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
2. **التوقيع نفسه.** التحديث فوق نسخة قديمة يحفظ بيانات المستخدم بشرط بقاء `applicationId` = `com.techtouchai.bayan` والتوقيع بمفتاح `release.jks` نفسه من الأسرار (`ANDROID_KEYSTORE_BASE64`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_PASSWORD`, `ANDROID_KEY_ALIAS`). بغيابها يُبنى الـ APK بمفتاح debug ولا يُثبَّت فوق نسخة موقّعة بمفتاح الإصدار.
3. **لا يُعاد استخدام إصدار قديم.** كل تشغيل يدوي ينشئ وسماً جديداً؛ والوسوم السابقة تبقى متاحة في صفحة `releases`.
4. **`main` هو الفرع الذي يُبنى.** التشغيل اليدوي يبني الفرع المختار في الواجهة؛ اختر `main` بعد دمج التعديلات.

## التحقق

```bash
python3 -m unittest discover -s tools -p 'test_release_version.py' -v
python3 -m unittest discover -s tools -p 'test_bump_version.py' -v
flutter analyze --fatal-infos --fatal-warnings
flutter test test/app_version_test.dart
```

مسار `Release` نفسه هو البوابة النهائية: إن نجح التشغيل فالحزمتان بُنيتا ونُشرتا فعلاً.
