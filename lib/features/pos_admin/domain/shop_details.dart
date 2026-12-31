import 'package:inteshar/core/geo/governorates.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/pos_admin/domain/pos_roles.dart';

/// PROD-200 (the client, 31 Dec: «السماح بنسخ معلومات نقطة البيع»): a shop's details as text to paste into a chat, one
/// line each; what isn't known is left out. Never its password or its code.
String shopDetailsText(Entity store, {required String agent, required bool ar}) {
  final p = store.profile;
  final lines = [
    (ar ? 'نقطة البيع' : 'Point of sale', store.meta.name),
    (ar ? 'المالك' : 'Owner', p?.ownerName ?? ''),
    (ar ? 'رقم الدخول' : 'Login phone', counterUserOf(store)?.phone ?? ''),
    (ar ? 'الوكيل' : 'Agent', agent),
    (ar ? 'المحافظة' : 'Governorate',
        store.meta.governorates.map((g) => governorateLabel(g, ar ? 'ar' : 'en')).join(ar ? '، ' : ', ')),
    (ar ? 'العنوان' : 'Address', p?.address ?? ''),
    (ar ? 'المندوب' : 'Representative', p?.representative ?? ''),
  ];
  return [
    for (final (label, value) in lines)
      if (value.trim().isNotEmpty) '$label: ${value.trim()}',
  ].join('\n');
}
