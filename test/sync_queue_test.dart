import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/sync.dart';

void main() {
  test('عملية اترفعت ما ترجعش من التخزين وتفضل مستنية الرفع', () {
    final saved = [
      {
        'id': 'op-open-edit',
        'paths': ['sales/1005', 'logs/1'],
      },
    ];

    final merged = mergeSyncQueueItems(saved, const [], const ['op-open-edit']);

    expect(merged, isEmpty);
  });

  test('دمج تبويبين بيحتفظ بالعمليات الجديدة وبيشيل اللي خلصت بس', () {
    final saved = [
      {'id': 'done-op'},
      {'id': 'other-tab-op'},
    ];
    final current = [
      {'id': 'current-op'},
    ];

    final merged = mergeSyncQueueItems(saved, current, const ['done-op']);

    expect(merged.map((e) => e['id']), ['other-tab-op', 'current-op']);
  });

  test('أرقام العمليات المنتهية بتتدمج من غير تكرار', () {
    expect(mergeDoneSyncIds(const ['a', 'b'], const ['b', 'c']), [
      'a',
      'b',
      'c',
    ]);
  });
}
