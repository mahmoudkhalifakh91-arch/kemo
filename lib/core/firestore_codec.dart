/// تحويل بيانات التطبيق (JSON) لشكل Firestore REST والعكس.

Map<String, dynamic> encodeValue(Object? v) {
  if (v == null) return {'nullValue': null};
  if (v is bool) return {'booleanValue': v};
  if (v is int) return {'integerValue': '$v'};
  if (v is double) {
    final d = v.isFinite ? v : 0.0;
    return {'doubleValue': d};
  }
  if (v is num) return {'doubleValue': v.toDouble()};
  if (v is String) return {'stringValue': v};
  if (v is DateTime) return {'timestampValue': v.toUtc().toIso8601String()};
  if (v is List) {
    return {
      'arrayValue': {'values': v.map(encodeValue).toList()},
    };
  }
  if (v is Map) {
    return {
      'mapValue': {'fields': encodeFields(v.cast<String, dynamic>())},
    };
  }
  return {'stringValue': '$v'};
}

Map<String, dynamic> encodeFields(Map<String, dynamic> m) =>
    {for (final e in m.entries) e.key: encodeValue(e.value)};

Object? decodeValue(Object? raw) {
  if (raw is! Map) return null;
  if (raw.containsKey('nullValue')) return null;
  if (raw.containsKey('booleanValue')) return raw['booleanValue'] == true;
  if (raw.containsKey('integerValue')) return int.tryParse('${raw['integerValue']}') ?? 0;
  if (raw.containsKey('doubleValue')) {
    final d = raw['doubleValue'];
    if (d is num) return d.toDouble();
    return double.tryParse('$d') ?? 0.0;
  }
  if (raw.containsKey('stringValue')) return '${raw['stringValue']}';
  if (raw.containsKey('timestampValue')) return '${raw['timestampValue']}';
  if (raw.containsKey('arrayValue')) {
    final values = (raw['arrayValue'] as Map)['values'];
    if (values is! List) return <Object?>[];
    return values.map(decodeValue).toList();
  }
  if (raw.containsKey('mapValue')) {
    final fields = (raw['mapValue'] as Map)['fields'];
    return decodeFields(fields is Map ? fields : const {});
  }
  return null;
}

Map<String, dynamic> decodeFields(Map fields) =>
    {for (final e in fields.entries) '${e.key}': decodeValue(e.value)};
