import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/network_model.dart';
import '../services/db_helper.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';

const _palette = [
  '#0D9488',
  '#F97316',
  '#EF4444',
  '#8B5CF6',
  '#3B82F6',
  '#10B981',
  '#EAB308',
  '#EC4899',
  '#06B6D4',
  '#64748B',
];

/// Add or edit a network: name, short code, status, identifying colour and
/// contact details.
class NetworkFormScreen extends StatefulWidget {
  final Network? network;
  const NetworkFormScreen({super.key, this.network});
  @override
  State<NetworkFormScreen> createState() => _NetworkFormScreenState();
}

class _NetworkFormScreenState extends State<NetworkFormScreen> {
  final _key = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _code;
  late final TextEditingController _hex;
  late final TextEditingController _area;
  late final TextEditingController _phone;
  late final TextEditingController _notes;
  bool _active = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final n = widget.network;
    _name = TextEditingController(text: n?.name ?? '');
    _code = TextEditingController(text: n?.code ?? '');
    _hex = TextEditingController(text: (n?.colorHex ?? _palette.first).toUpperCase());
    _area = TextEditingController(text: n?.area ?? '');
    _phone = TextEditingController(text: n?.phone ?? '');
    _notes = TextEditingController(text: n?.notes ?? '');
    _active = n?.isActive ?? true;
  }

  @override
  void dispose() {
    for (final c in [_name, _code, _hex, _area, _phone, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_key.currentState!.validate()) return;
    setState(() => _saving = true);
    final network = Network(
      id: widget.network?.id,
      name: _name.text,
      code: _code.text,
      colorHex: _hex.text,
      isActive: _active,
      area: _area.text,
      phone: _phone.text,
      notes: _notes.text,
    );
    try {
      if (network.id == null) {
        await DbHelper.instance.insertNetwork(network);
      } else {
        await DbHelper.instance.updateNetwork(network);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showSnack(context, 'تعذر حفظ الشبكة: ${friendlyError(e)}', error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = parseHexColor(_hex.text);
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.network == null ? 'إضافة شبكة جديدة' : 'تعديل الشبكة')),
      body: Form(
        key: _key,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          const Text('بيانات الشبكة الأساسية',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          TextFormField(
              controller: _name,
              maxLength: 60,
              decoration: fieldDecoration('اسم الشبكة *', icon: Icons.wifi_tethering),
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'اسم الشبكة مطلوب' : null),
          TextFormField(
              controller: _code,
              maxLength: 4,
              textCapitalization: TextCapitalization.characters,
              textDirection: TextDirection.ltr,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[A-Za-z]'))],
              decoration: fieldDecoration('الرمز المختصر * (3 إلى 4 أحرف إنجليزية)',
                  icon: Icons.tag, hint: 'مثل: MKR'),
              validator: (v) => RegExp(r'^[A-Za-z]{3,4}$').hasMatch((v ?? '').trim())
                  ? null
                  : 'أدخل من 3 إلى 4 أحرف إنجليزية'),
          const Text('يُستخدم في ترقيم نقاط البث والأجهزة، ويجب ألا يتكرر.',
              style: TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(height: 14),
          const Text('حالة الشبكة عند الإنشاء'),
          const SizedBox(height: 6),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('نشطة (تعمل حاليًا)')),
              ButtonSegment(value: false, label: Text('غير نشطة / تحت التأسيس')),
            ],
            selected: {_active},
            onSelectionChanged: (v) => setState(() => _active = v.first),
          ),
          const SizedBox(height: 18),
          const Text('اللون المميز للشبكة',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text('يظهر في بطاقة الشبكة وشريط الأجهزة لتمييزها بصريًا.',
              style: TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final hex in _palette)
              InkWell(
                  onTap: () => setState(() => _hex.text = hex),
                  child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                          color: parseHexColor(hex),
                          shape: BoxShape.circle,
                          border: Border.all(
                              color: _hex.text.toUpperCase() == hex
                                  ? Colors.white
                                  : Colors.transparent,
                              width: 3)))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                    color: preview, borderRadius: BorderRadius.circular(8))),
            const SizedBox(width: 10),
            Expanded(
                child: TextFormField(
                    controller: _hex,
                    textDirection: TextDirection.ltr,
                    onChanged: (_) => setState(() {}),
                    decoration: fieldDecoration('كود اللون'),
                    validator: (v) => RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch((v ?? '').trim())
                        ? null
                        : 'مثل #0D9488')),
          ]),
          const SizedBox(height: 18),
          const Text('معلومات إضافية والمسؤول',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          TextFormField(
              controller: _area,
              decoration: fieldDecoration('المنطقة / القطاع الرئيسي',
                  icon: Icons.map_outlined)),
          const SizedBox(height: 10),
          TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: fieldDecoration('رقم هاتف الدعم / المسؤول',
                  icon: Icons.phone_outlined)),
          const SizedBox(height: 10),
          TextFormField(
              controller: _notes,
              maxLines: 3,
              decoration: fieldDecoration('ملاحظات وتفاصيل')),
          const SizedBox(height: 20),
          SizedBox(
              height: 50,
              child: FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.check),
                  label: const Text('حفظ وإنشاء الشبكة'))),
          const SizedBox(height: 8),
          OutlinedButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('إلغاء')),
        ]),
      ),
    );
  }
}
