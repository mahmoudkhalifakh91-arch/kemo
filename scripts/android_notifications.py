"""بيظبط مشروع أندرويد (اللي بيعمله flutter create) علشان الإشعارات المجدولة المحلية."""
import pathlib
import re

gradle = pathlib.Path('android/app/build.gradle.kts')
assert gradle.exists(), 'android/app/build.gradle.kts not found'
g = gradle.read_text()

# 1) core library desugaring (مطلوب لـ flutter_local_notifications): جوه compileOptions الموجود أصلاً
if 'isCoreLibraryDesugaringEnabled' not in g:
    g2 = re.sub(r'(compileOptions\s*\{)', r'\1\n        isCoreLibraryDesugaringEnabled = true', g, count=1)
    if g2 == g:  # مفيش compileOptions في القالب: نضيف بلوك جديد
        g2 = g + '\nandroid {\n    compileOptions {\n        isCoreLibraryDesugaringEnabled = true\n    }\n}\n'
    g = g2
if 'coreLibraryDesugaring(' not in g:
    g += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'

# 2) minSdk 24 على الأقل (أندرويد 7+)
g2 = re.sub(r'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = maxOf(flutter.minSdkVersion, 24)', g, count=1)
if g2 == g and 'maxOf(flutter.minSdkVersion, 24)' not in g:
    print('WARNING: minSdk line not found; set minSdk >= 24 manually if the build complains')
g = g2

gradle.write_text(g)
final = gradle.read_text()
assert 'isCoreLibraryDesugaringEnabled = true' in final and 'coreLibraryDesugaring(' in final, 'desugaring was not applied'
print('Gradle: desugaring enabled')

# 4) صلاحيات وreceivers الإشعارات المجدولة
manifest = pathlib.Path('android/app/src/main/AndroidManifest.xml')
xml = manifest.read_text()
xml = xml.replace('<application', '<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>\n    <application', 1)
pkg = 'com.dexterous.flutterlocalnotifications'
receivers = f"""    <receiver android:exported="false" android:name="{pkg}.ScheduledNotificationReceiver" />
        <receiver android:exported="false" android:name="{pkg}.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
            </intent-filter>
        </receiver>
    </application>"""
assert '</application>' in xml
manifest.write_text(xml.replace('</application>', receivers, 1))
print('Manifest: notification receivers added')
