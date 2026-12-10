# رقم إصدار التطبيق (Versioning)

## أين يُكتب الرقم؟

| المكان | الدور |
| --- | --- |
| `pubspec.yaml` → `version: 1.0.1+2` | **المصدر الوحيد للحقيقة.** الجزء `1.0.1` هو الرقم الذي يراه المستخدم، والجزء `+2` هو `versionCode` في أندرويد. |
| `lib/core/app_info.dart` | نسخة احتياطية تُبنى داخل التطبيق وتُعرض في **الإعدادات ← تحديث التطبيق**. |
| `.github/workflows/release.yml` | يقرأ الرقم من `pubspec.yaml` ويمرّره للبناء بـ `--dart-define=APP_VERSION/APP_BUILD`، ويسمّي الملفات ويُنشئ وسم الإصدار. |

لا يُكتب رقم الإصدار يدوياً في أي ملف آخر. اختبار `test/app_version_test.dart`
يفشل إذا اختلف `pubspec.yaml` عن `app_info.dart`.

## عند كل تعديل: خطوة واحدة

```bash
# تعديل برنامجي عادي (بدون إصدار جديد):
#   لا تلمس الرقم. الرقم يتغيّر فقط عند إصدار نسخة للمستخدمين.

# ١) إصدار تصحيحي جديد (الأكثر شيوعاً): 1.0.0+1 ← 1.0.1+2
python3 tools/bump_version.py --patch

# ٢) ميزات جديدة: 1.0.1+2 ← 1.1.0+3
python3 tools/bump_version.py --minor

# ٣) إصدار رئيسي: 1.1.0+3 ← 2.0.0+4
python3 tools/bump_version.py --major

# ٤) رقم صريح
python3 tools/bump_version.py --set 1.2.0
```

الخيارات `--commit --tag --push` تُنجز الالتزام والوسم والدفع في الخطوة نفسها:

```bash
python3 tools/bump_version.py --patch --commit --tag --push
```

ثم نشر الإصدار على صفحة التحديث:

```bash
gh release list                       # الإصدارات الحالية
gh run watch                          # متابعة بناء Release بعد دفع الوسم
```

دفع الوسم `bayan-vX.Y.Z` يُشغّل `.github/workflows/release.yml` تلقائياً فيبني
`bayan-android-X.Y.Z.apk` و`bayan-windows-X.Y.Z-x64.zip` (مع الرابطين الثابتين
`bayan-android.apk` و`bayan-windows-x64.zip`) وينشرها في:

<https://github.com/techtouchAI/Arabic-1s/releases/latest>

بدون وسم، يمكن تشغيل المسار يدوياً: **Actions ← Release ← Run workflow** مع
تفعيل `publish`.

## قواعد لا تُخالف

1. **`+B` يجب أن يزيد دائماً** عند كل إصدار، وإلا رفض أندرويد تثبيت الـ APK الجديد
   فوق القديم («لم يتم تثبيت التطبيق»). أداة `--revoke-tag` ترفع `+B` فقط عندما
   يُعاد إصدار النسخة نفسها (رقم تصحيحي دون تغيير سلوك التطبيق).
2. الرقم الظاهر في التطبيق يُقرأ من `AppInfo`، وهو مبني وقت البناء من
   `pubspec.yaml` — لا حاجة لتعديل شاشة الإعدادات عند كل إصدار.
3. تحديث بيانات المستخدم: التثبيت فوق النسخة القديمة يحفظ بيانات المدرس
   والخطط وأسئلتي المحفوظة، شرط أن يكون `applicationId` كما هو
   (`com.techtouchai.bayan`) وأن يكون التوقيع بمفتاح `release.jks` نفسه
   (`ANDROID_KEYSTORE_BASE64` في أسرار المستودع). تغيير المفتاح يُلزم بإزالة
   النسخة القديمة أولاً وتفقد البيانات.
4. النسخ السابقة تبقى متاحة في <https://github.com/techtouchAI/Arabic-1s/releases>.

## التحقق المحلي

```bash
flutter analyze --fatal-infos --fatal-warnings
flutter test test/app_version_test.dart
```
