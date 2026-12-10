import 'package:flutter/material.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart';

/// PROD-094 (owner, 10 Dec): «the ability to correctly identify non-printed vouchers». On a Bluetooth route the app
/// only knows the printer TOOK the receipt, not that paper came out (a ROVOO showed «تمت الطباعة» with nothing on
/// paper). So every «تمت الطباعة» carries «ما طلع الوصل؟»: one tap records those sales as NOT printed — they appear
/// under «غير المطبوعة», in HQ's reports, and can be reprinted.
SnackBar printedSnack({
  required bool ar,
  required String message,
  required ProductRepository repo,
  required List<String> operationIds,
  required ScaffoldMessengerState messenger,
}) {
  final ids = [for (final id in operationIds) if (id.isNotEmpty) id];
  return SnackBar(
    content: Text(message),
    duration: Duration(seconds: ids.isEmpty ? 2 : 7),
    action: ids.isEmpty
        ? null
        : SnackBarAction(
            label: ar ? 'ما طلع الوصل؟' : 'No paper?',
            onPressed: () async {
              final ok = await markNotPrinted(repo, ids);
              messenger.showSnackBar(SnackBar(
                content: Text(ok
                    ? (ar
                        ? 'تسجّل «غير مطبوع» — تلكاه بـ«غير المطبوعة» وتكدر تعيد طباعته'
                        : 'Recorded as not printed — find it under «Not printed» to reprint')
                    : (ar ? 'ما انحفظ، حاول مرة ثانية' : 'Could not record it, try again')),
              ));
            },
          ),
  );
}

/// Records [ids] as not printed on the server. True when every one was recorded.
Future<bool> markNotPrinted(ProductRepository repo, List<String> ids) async {
  var ok = true;
  for (final id in ids) {
    try {
      await repo.confirmPrint(id, printed: false);
    } catch (_) {
      ok = false;
    }
  }
  return ok;
}
