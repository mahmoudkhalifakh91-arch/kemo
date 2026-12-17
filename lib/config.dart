/// إعدادات Firebase (تسجيل الدخول + المستخدمين + المزامنة). الاتنين دول معرّفات عامة وآمن يتحطوا في التطبيق،
/// والحماية الفعلية من قواعد Firestore (ملف firebase/firestore.rules).
/// مشروع: العز للدخان (casher-fawzy). مصدرهم: Firebase Console > Project settings > General.
/// ملاحظة: التطبيق بيكلم Firebase بواجهة REST، فمش محتاج باقي حقول الإعداد (authDomain / appId / analytics...).
const firebaseProjectId = 'casher-fawzy';
const firebaseApiKey = 'AIzaSyBKRV9qmcOrWFO_HLgMheuPRwFY_sAyVzs';

/// نسخة الأوفلاين: من غير Firebase ولا مزامنة. تسجيل الدخول والمستخدمين محليين على الجهاز.
/// بتتفعّل وقت البناء بـ: flutter build ... --dart-define=OFFLINE=true
const offlineMode = bool.fromEnvironment('OFFLINE');
