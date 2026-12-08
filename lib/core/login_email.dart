/// الدخول بإيميل (المدير) أو باسم مستخدم (الموظفين).
/// اسم المستخدم بيتحول لإيميل داخلي ثابت، والموظف مش بيشوفه ولا بيحتاج إيميل حقيقي.
const employeeEmailDomain = 'pos.khalifa.local';

String loginEmail(String identifier) {
  final id = identifier.trim();
  return id.contains('@') ? id : '${id.toLowerCase()}@$employeeEmailDomain';
}
