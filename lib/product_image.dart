import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'theme.dart';

/// صور جاهزة للأصناف (محفوظة داخل التطبيق، فمش بتزوّد حجم البيانات المحفوظة).
class ProductPreset {
  const ProductPreset(this.key, this.label, this.asset);
  final String key, label, asset;
}

/// مفيش صور جاهزة لمحل الدخان، الصور بترفع من الجهاز.
const productPresets = <ProductPreset>[];

/// صور النسخة القديمة (سباكة ومواد بناء): مش بتظهر في الاختيار، بس الأصناف القديمة اللي بتستخدمها لسه بتعرضها.
const _legacyPresets = <ProductPreset>[
  ProductPreset('starter', 'مارش', 'assets/products/starter.jpg'),
  ProductPreset('alternator', 'دينامو', 'assets/products/alternator.jpg'),
  ProductPreset('solenoid', 'سلف (أوتوماتيك المارش)', 'assets/products/solenoid.jpg'),
  ProductPreset('regulator', 'ريجيوليتر / دايودات', 'assets/products/regulator.jpg'),
  ProductPreset('parts', 'بنّاء / روتور / فرش', 'assets/products/parts.jpg'),
  ProductPreset('cables', 'كابلات ووصلات', 'assets/products/cables.jpg'),

  ProductPreset('cement', 'أسمنت', 'assets/products/cement.jpg'),
  ProductPreset('white_cement', 'أسمنت أبيض', 'assets/products/white_cement.jpg'),
  ProductPreset('ppr', 'بولي', 'assets/products/ppr.jpg'),
  ProductPreset('pvc', 'صرف', 'assets/products/pvc.jpg'),
  ProductPreset('valves', 'محابس', 'assets/products/valves.jpg'),
  ProductPreset('tools', 'لوازم', 'assets/products/tools.jpg'),
];

/// فك الـ base64 مرة واحدة بس، علشان الشبكة ما تعيدش الفك مع كل رسم.
final _bytesCache = <String, Uint8List>{};

ImageProvider? productImageProvider(String image) {
  if (image.isEmpty) return null;
  if (image.startsWith('asset:')) {
    final key = image.substring(6);
    for (final p in [...productPresets, ..._legacyPresets]) {
      if (p.key == key) return AssetImage(p.asset);
    }
    return null;
  }
  try {
    if (_bytesCache.length > 120) _bytesCache.clear();
    return MemoryImage(_bytesCache.putIfAbsent(image, () => base64Decode(image)));
  } catch (_) {
    return null;
  }
}

/// صورة المنتج، وبتعرض أيقونة بديلة لو مفيش صورة أو الصورة تالفة.
class ProductImage extends StatelessWidget {
  const ProductImage({
    super.key,
    required this.image,
    this.width,
    this.height,
    this.radius = 8,
    this.fit = BoxFit.cover,
  });

  final String image;
  final double? width, height;
  final double radius;
  final BoxFit fit;

  Widget _placeholder(BuildContext context) {
    final dark = isDark(context);
    final size = ((height ?? 64) * 0.45).clamp(18.0, 40.0);
    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark ? [Brand.navy800, Brand.navy900] : [Brand.slate100, Brand.slate200],
        ),
      ),
      child: Icon(
        Icons.inventory_2_outlined,
        size: size,
        color: dark ? Brand.navy300 : Brand.slate300,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = productImageProvider(image);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: provider == null
          ? _placeholder(context)
          : Image(
              image: provider,
              width: width,
              height: height,
              fit: fit,
              gaplessPlayback: true,
              errorBuilder: (c, _, __) => _placeholder(c),
            ),
    );
  }
}
