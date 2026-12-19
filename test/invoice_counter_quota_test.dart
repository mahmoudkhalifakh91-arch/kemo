import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/core/global_ids.dart';
import 'package:khalifa_pos/core/models.dart';
import 'package:khalifa_pos/core/pos_data.dart';
import 'package:khalifa_pos/sync.dart';

Sale _sale(int number, DateTime date, {int? invoiceNo}) => Sale(
  number: number,
  invoiceNo: invoiceNo,
  date: date,
  items: const [
    SaleItem(
      productId: 1,
      name: 'صنف',
      quantity: 1,
      sellPrice: 10,
      buyPrice: 5,
    ),
  ],
);

Map<String, dynamic> _batch(
  String id,
  List<Map<String, dynamic>> writes,
  List<String> paths,
) => {
  'id': id,
  'uid': 'u1',
  'shop': 'shop1',
  'role': 'manager',
  'writes': [
    ...writes,
    {
      'update': {
        'name': 'projects/p/databases/(default)/documents/shops/shop1/ops/$id',
        'fields': {},
      },
    },
  ],
  'paths': paths,
  'stock': {'1': -1.0},
};

void main() {
  test('عداد الفواتير بيكمل بعد آخر رقم قديم وبيصلح الأرقام العالمية', () {
    final data = PosData(
      sales: [
        _sale(2000000000000000, DateTime(2026, 12, 19, 10)),
        _sale(invoiceStart(9) + 100, DateTime(2026, 12, 18, 10)),
        _sale(1000000000000000, DateTime(2026, 12, 19, 9)),
      ],
    );

    data.normalizeInvoiceNumbers();

    final byNumber = {for (final s in data.sales) s.number: s};
    expect(invoiceLabel(invoiceStart(9) + 100), 'I-1101');
    expect(byNumber[1000000000000000]!.invoiceNo, 1102);
    expect(byNumber[2000000000000000]!.invoiceNo, 1103);
    expect(data.previewInvoiceNo, 1104);
    expect(invoiceLabel(2000000000000000, 1103), '1103');
  });

  test('رقم الفاتورة بييجي من بلوك محجوز لو متاح', () {
    final data = PosData();
    var next = 2000;
    data.invoiceNumberAllocator = () => next++;

    expect(data.previewInvoiceNo, 2000);
    expect(data.previewInvoiceNo, 2000);
  });

  test('دمج عمليات الطابور بيقلل العلامات وكتابات نفس المستند', () {
    Map<String, dynamic> productUpdate(double delta) => {
      'update': {
        'name':
            'projects/p/databases/(default)/documents/shops/shop1/products/1',
        'fields': {
          'stock': {'doubleValue': 10 + delta},
        },
      },
      'updateMask': {
        'fieldPaths': ['stock'],
      },
      'updateTransforms': [
        {'fieldPath': 'updatedAt', 'setToServerValue': 'REQUEST_TIME'},
        {
          'fieldPath': 'stock',
          'increment': {'doubleValue': delta},
        },
      ],
    };
    final batches = [
      _batch('op1', [productUpdate(-1)], ['products/1']),
      _batch('op2', [productUpdate(-2)], ['products/1']),
    ];

    final compacted = compactSyncBatches(
      batches,
      newOpId: () => 'merged',
      markerWrite: (id, uid, paths) => {
        'update': {
          'name':
              'projects/p/databases/(default)/documents/shops/shop1/ops/$id',
          'fields': {},
        },
      },
    );

    expect(compacted, hasLength(1));
    expect(compacted.single['mergedIds'], ['op1', 'op2']);
    final writes = compacted.single['writes'] as List;
    expect(writes, hasLength(2)); // منتج واحد + علامة واحدة
    final transforms = (writes.first as Map)['updateTransforms'] as List;
    final stock = transforms.firstWhere((e) => e['fieldPath'] == 'stock');
    expect(stock['increment']['doubleValue'], -3.0);
  });
}
