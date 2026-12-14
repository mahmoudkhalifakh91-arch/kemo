/// الدخول بإيميل (المدير) أو باسم مستخدم (الموظفين).
/// اسم المستخدم بيتحول لإيميل داخلي ثابت، والموظف مش بيشوفه ولا بيحتاج إيميل حقيقي.
const employeeEmailDomain = 'pos.khalifa.local';

/// حساب المطوّر: مبيظهرش لأي مستخدم في قائمة المستخدمين (مش بيتعدّل ولا بيتوقف ولا بيتحذف من التطبيق).
const developerEmail = 'mahmoudkhalifa.kh91@gmail.com';

bool isDeveloperAccount(String identifier) => identifier.trim().toLowerCase() == developerEmail;

String loginEmail(String identifier) {
  final id = identifier.trim();
  return id.contains('@') ? id : '${id.toLowerCase()}@$employeeEmailDomain';
}
