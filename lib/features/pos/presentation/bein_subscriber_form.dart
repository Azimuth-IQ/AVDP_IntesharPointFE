import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart';
import 'package:inteshar/features/pos/domain/subscriber_phone.dart';

/// The subscriber a BeIN Premium card is sold to: first and last name, mobile number and
/// BeIN province. Nojoom creates the BeIN Connect subscription for this person at the moment
/// of sale, so the sheet cannot sell until [onChanged] reports complete details (null while
/// anything is missing). Nothing here is stored on the device.
class BeinSubscriberForm extends ConsumerStatefulWidget {
  final bool enabled;
  final ValueChanged<SubscriberDetails?> onChanged;

  const BeinSubscriberForm({super.key, required this.onChanged, this.enabled = true});

  @override
  ConsumerState<BeinSubscriberForm> createState() => _BeinSubscriberFormState();
}

class _BeinSubscriberFormState extends ConsumerState<BeinSubscriberForm> {
  final _first = TextEditingController();
  final _last = TextEditingController();
  final _phone = TextEditingController();
  String? _province;
  List<BeinProvince>? _provinces;
  bool _loadFailed = false;
  bool _phoneTouched = false;

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';

  @override
  void initState() {
    super.initState();
    _loadProvinces();
  }

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _loadProvinces() async {
    setState(() => _loadFailed = false);
    try {
      final list = await ProductRepository(ref.read(apiClientProvider)).beinProvinces();
      if (mounted) setState(() => _provinces = list);
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  void _changed() {
    final first = _first.text.trim();
    final last = _last.text.trim();
    final phone = e164IraqiMobile(_phone.text);
    final ok = first.isNotEmpty && last.isNotEmpty && first.length <= 100 && last.length <= 100
        && phone != null && _province != null;
    widget.onChanged(ok
        ? SubscriberDetails(firstName: first, lastName: last, phone: phone, beinProvinceId: _province!)
        : null);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final phoneBad = _phoneTouched && _phone.text.trim().isNotEmpty && e164IraqiMobile(_phone.text) == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _ar ? 'بيانات المشترك في BeIN' : 'BeIN subscriber',
          style: IntesharType.codec(size: 13, color: cs.onSurface, w: IntesharWeight.heavy),
        ),
        const SizedBox(height: 2),
        Text(
          _ar ? 'يُفعَّل الاشتراك باسم الزبون ورقم هاتفه عند البيع.'
              : 'The subscription is created in the customer\'s name and number when sold.',
          style: IntesharType.codec(size: 11.5, color: cs.onSurfaceVariant, w: IntesharWeight.semibold, height: 1.35),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _first,
              enabled: widget.enabled,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(labelText: _ar ? 'الاسم الأول' : 'First name', isDense: true),
              onChanged: (_) => _changed(),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _last,
              enabled: widget.enabled,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(labelText: _ar ? 'اسم العائلة' : 'Last name', isDense: true),
              onChanged: (_) => _changed(),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        TextField(
          controller: _phone,
          enabled: widget.enabled,
          keyboardType: TextInputType.phone,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
            labelText: _ar ? 'رقم الهاتف' : 'Mobile number',
            hintText: '07XX XXX XXXX',
            isDense: true,
            errorText: phoneBad ? (_ar ? 'أدخل رقم موبايل عراقي، مثل 07701234567' : 'Enter an Iraqi mobile, e.g. 07701234567') : null,
          ),
          onChanged: (_) => _changed(),
          onEditingComplete: () {
            setState(() => _phoneTouched = true);
            FocusScope.of(context).nextFocus();
          },
          onTapOutside: (_) => setState(() => _phoneTouched = true),
        ),
        const SizedBox(height: 10),
        if (_provinces == null && !_loadFailed)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
          )
        else if (_loadFailed)
          Row(children: [
            Icon(Icons.cloud_off_outlined, size: 18, color: context.status.warn),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _ar ? 'تعذّر تحميل محافظات BeIN.' : 'Could not load the BeIN provinces.',
                style: IntesharType.codec(size: 12, color: cs.onSurface, w: IntesharWeight.semibold),
              ),
            ),
            TextButton(onPressed: widget.enabled ? _loadProvinces : null, child: Text(_ar ? 'إعادة المحاولة' : 'Retry')),
          ])
        else
          DropdownButtonFormField<String>(
            initialValue: _province,
            isExpanded: true,
            decoration: InputDecoration(labelText: _ar ? 'محافظة BeIN' : 'BeIN province', isDense: true),
            items: [
              for (final p in _provinces!) DropdownMenuItem(value: p.id, child: Text(p.name)),
            ],
            onChanged: widget.enabled
                ? (v) {
                    _province = v;
                    _changed();
                  }
                : null,
          ),
      ],
    );
  }
}

/// What became of a BeIN Premium sale's subscription, shown under the sold code.
class BeinStatusBanner extends StatelessWidget {
  final String status; // success | failed | pending

  const BeinStatusBanner({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final cs = Theme.of(context).colorScheme;
    final (Color tint, IconData icon, String headline, String detail) = switch (status) {
      'success' => (
          context.status.success,
          Icons.check_circle_outline,
          ar ? 'تم تفعيل اشتراك BeIN' : 'BeIN subscription active',
          ar ? 'الاشتراك مفعَّل على رقم الزبون.' : 'The subscription is active on the customer\'s number.',
        ),
      'pending' => (
          context.status.warn,
          Icons.hourglass_top_outlined,
          ar ? 'تفعيل BeIN قيد المعالجة' : 'BeIN activation in progress',
          ar ? 'أخبر الزبون أن الاشتراك سيتفعّل خلال دقائق. البطاقة مُباعة.'
              : 'Tell the customer it will be active within minutes. The card is sold.',
        ),
      _ => (
          context.status.danger,
          Icons.error_outline,
          ar ? 'لم يتفعّل اشتراك BeIN' : 'BeIN subscription did not activate',
          ar ? 'البطاقة مُباعة. أُبلغت الإدارة وستتابع مع المورّد — احتفظ بالإيصال.'
              : 'The card is sold. The platform has been told and will follow up with the supplier — keep the receipt.',
        ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(IntesharRadii.md),
        border: Border.all(color: tint.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: tint),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(headline, style: IntesharType.codec(size: 12.5, height: 1.35, w: IntesharWeight.heavy, color: cs.onSurface)),
                const SizedBox(height: 3),
                Text(detail, style: IntesharType.codec(size: 11.5, height: 1.35, w: IntesharWeight.semibold, color: cs.onSurface)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
