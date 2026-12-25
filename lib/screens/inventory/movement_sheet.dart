import 'package:material_ui/material_ui.dart';

import '../../models/entities.dart';
import '../../services/client_service.dart';
import '../../services/inventory_service.dart';
import '../../utils/app_utils.dart';
import '../../utils/validators.dart' as v;
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

/// Opens the stock movement form. [type] preselects the movement; [purchase],
/// [pointId] and [clientId] pre-fill the source of the movement.
Future<void> showMovementSheet(
  BuildContext context, {
  required int networkId,
  MovementType type = MovementType.issue,
  Purchase? purchase,
  int? pointId,
  int? clientId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: _MovementForm(
        networkId: networkId,
        initialType: type,
        purchase: purchase,
        pointId: pointId,
        clientId: clientId,
      ),
    ),
  );
}

class _MovementForm extends StatefulWidget {
  final int networkId;
  final MovementType initialType;
  final Purchase? purchase;
  final int? pointId;
  final int? clientId;
  const _MovementForm({
    required this.networkId,
    required this.initialType,
    this.purchase,
    this.pointId,
    this.clientId,
  });

  @override
  State<_MovementForm> createState() => _MovementFormState();
}

class _MovementFormState extends State<_MovementForm> {
  final _formKey = GlobalKey<FormState>();
  final _qty = TextEditingController();
  final _note = TextEditingController();
  late MovementType _type = widget.initialType;
  Purchase? _purchase;
  int? _pointId;
  int? _clientId;
  String _clientName = '';
  int? _toPointId;
  bool _target = true; // true = point, false = client
  double? _balance;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _purchase = widget.purchase;
    _pointId = widget.pointId;
    _clientId = widget.clientId;
    if (_clientId != null) _target = false;
    if (_type == MovementType.transferOut || _type == MovementType.transferIn) {
      _type = MovementType.transferOut;
    }
    if (_clientId != null) {
      ClientService.instance.get(_clientId!).then((c) {
        if (c != null && mounted) setState(() => _clientName = c.fullName);
      });
    }
    _loadBalance();
  }

  @override
  void dispose() {
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _loadBalance() async {
    final purchase = _purchase;
    if (purchase == null) return;
    final item = await InventoryService.instance.stockItem(purchase.id!);
    if (mounted) setState(() => _balance = item?.balance);
  }

  Future<void> _pickItem() async {
    final items = await InventoryService.instance.stock(widget.networkId);
    if (!mounted) return;
    final chosen = await showDialog<StockItem>(
      context: context,
      builder: (context) => _ItemPickerDialog(items: items),
    );
    if (chosen != null && mounted) {
      setState(() => _purchase = chosen.purchase);
      await _loadBalance();
    }
  }

  Future<void> _pickClient() async {
    final chosen = await pickClient(context, networkId: widget.networkId, selectedId: _clientId);
    if (chosen != null && mounted) {
      setState(() {
        _clientId = chosen.client.id;
        _clientName = chosen.client.fullName;
      });
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final purchase = _purchase;
    if (purchase == null) {
      showSnack(context, 'اختر الصنف أولًا', error: true);
      return;
    }
    final qty = v.parseDecimal(_qty.text) ?? 0;
    setState(() => _saving = true);
    try {
      final inventory = InventoryService.instance;
      switch (_type) {
        case MovementType.issue:
          await inventory.issue(
            purchaseId: purchase.id!,
            quantity: qty,
            pointId: _target ? _pointId : null,
            clientId: _target ? null : _clientId,
            note: _note.text,
          );
        case MovementType.return_:
          await inventory.returnStock(
            purchaseId: purchase.id!,
            quantity: qty,
            pointId: _pointId,
            clientId: _target ? null : _clientId,
            note: _note.text,
          );
        case MovementType.transferOut:
        case MovementType.transferIn:
          await inventory.transfer(
            purchaseId: purchase.id!,
            quantity: qty,
            fromPointId: _pointId!,
            toPointId: _toPointId!,
            note: _note.text,
          );
        case MovementType.adjustment:
          await inventory.adjust(
            purchaseId: purchase.id!,
            newBalance: qty,
            reason: _note.text,
          );
        default:
          throw StateError('نوع الحركة غير مدعوم من هذه الشاشة.');
      }
      if (mounted) {
        Navigator.pop(context);
        showSnack(context, 'تم تسجيل ${_type.label}');
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isTransfer = _type == MovementType.transferOut;
    final isAdjust = _type == MovementType.adjustment;
    final purchase = _purchase;
    return SafeArea(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('تسجيل حركة مخزون',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                SegmentedButton<MovementType>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: MovementType.issue, label: Text('صرف'), icon: Icon(Icons.outbox_outlined)),
                    ButtonSegment(value: MovementType.return_, label: Text('إرجاع'), icon: Icon(Icons.assignment_return_outlined)),
                    ButtonSegment(value: MovementType.transferOut, label: Text('تحويل'), icon: Icon(Icons.swap_horiz)),
                    ButtonSegment(value: MovementType.adjustment, label: Text('تسوية'), icon: Icon(Icons.tune)),
                  ],
                  selected: {_type == MovementType.transferIn ? MovementType.transferOut : _type},
                  onSelectionChanged: (s) => setState(() => _type = s.first),
                ),
                const SizedBox(height: 14),
                AppCard(
                  onTap: _pickItem,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(children: [
                    const Icon(Icons.inventory_2_outlined, color: AppColors.muted),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        purchase == null
                            ? 'اختر الصنف'
                            : '${purchase.itemName} (${purchase.category}) — ${formatMoney(purchase.unitPrice, purchase.currency)}',
                        style: TextStyle(color: purchase == null ? AppColors.muted : null),
                      ),
                    ),
                    if (_balance != null)
                      Text('المتاح: ${formatQuantity(_balance!)} ${purchase?.unit ?? ''}',
                          style: const TextStyle(color: AppColors.cyan, fontSize: 12)),
                  ]),
                ),
                const SizedBox(height: 12),
                if (!isAdjust) ...[
                  if (isTransfer) ...[
                    PointPicker(
                      networkId: widget.networkId,
                      value: _pointId,
                      onChanged: (v) => setState(() => _pointId = v),
                      allowNone: false,
                      label: 'من نقطة',
                    ),
                    const SizedBox(height: 12),
                    PointPicker(
                      networkId: widget.networkId,
                      value: _toPointId,
                      onChanged: (v) => setState(() => _toPointId = v),
                      allowNone: false,
                      label: 'إلى نقطة',
                    ),
                  ] else ...[
                    SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: true, label: Text('إلى نقطة'), icon: Icon(Icons.location_on_outlined)),
                        ButtonSegment(value: false, label: Text('لعميل'), icon: Icon(Icons.person_outline)),
                      ],
                      selected: {_target},
                      onSelectionChanged: (s) => setState(() => _target = s.first),
                    ),
                    const SizedBox(height: 12),
                    if (_target)
                      PointPicker(
                        networkId: widget.networkId,
                        value: _pointId,
                        onChanged: (v) => setState(() => _pointId = v),
                        allowNone: _type == MovementType.return_,
                        label: _type == MovementType.return_ ? 'النقطة التي تُرجع منها (اختياري)' : 'النقطة',
                      )
                    else
                      AppCard(
                        onTap: _pickClient,
                        child: Row(children: [
                          const Icon(Icons.person_outline, color: AppColors.muted),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(_clientId == null ? 'اختر العميل' : _clientName,
                                style: TextStyle(color: _clientId == null ? AppColors.muted : null)),
                          ),
                          const Icon(Icons.search),
                        ]),
                      ),
                  ],
                  const SizedBox(height: 12),
                  if ((_type == MovementType.issue && !_target && _clientId == null) ||
                      (_type == MovementType.issue && _target && _pointId == null) ||
                      (_type == MovementType.transferOut && (_pointId == null || _toPointId == null)))
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text('كل حركة يجب أن تكون مرتبطة بنقطة أو عميل.',
                          style: TextStyle(color: AppColors.red, fontSize: 12)),
                    ),
                ],
                TextFormField(
                  controller: _qty,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: fieldDecoration(
                    isAdjust ? 'الرصيد الصحيح الجديد' : 'الكمية',
                    icon: Icons.numbers,
                  ),
                  validator: (value) {
                    final n = v.parseDecimal(value ?? '');
                    if (n == null) return 'أدخل كمية صحيحة.';
                    if (isAdjust && n < 0) return 'الرصيد لا يمكن أن يكون سالبًا.';
                    if (!isAdjust && n <= 0) return 'الكمية يجب أن تكون أكبر من صفر.';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _note,
                  maxLines: 2,
                  decoration: fieldDecoration(
                    isAdjust ? 'سبب التسوية (مطلوب: جرد، تلف…)' : 'ملاحظة (ماذا، لمن، أين)',
                    icon: Icons.notes,
                  ),
                  validator: (value) {
                    if (isAdjust && (value == null || value.trim().isEmpty)) {
                      return 'سبب التسوية مطلوب.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(_saving ? 'جارٍ التسجيل…' : 'تسجيل ${isAdjust ? 'التسوية' : _type.label}'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ItemPickerDialog extends StatefulWidget {
  final List<StockItem> items;
  const _ItemPickerDialog({required this.items});

  @override
  State<_ItemPickerDialog> createState() => _ItemPickerDialogState();
}

class _ItemPickerDialogState extends State<_ItemPickerDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final items = widget.items.where((i) {
      final q = _query.trim();
      if (q.isEmpty) return true;
      return i.purchase.itemName.contains(q) || i.purchase.category.contains(q);
    }).toList();
    return AlertDialog(
      title: const Text('اختيار الصنف'),
      content: SizedBox(
        width: 420,
        height: 420,
        child: Column(children: [
          TextField(
            autofocus: true,
            decoration: fieldDecoration('ابحث عن الصنف', icon: Icons.search),
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: items.isEmpty
                ? const EmptyState(icon: Icons.inventory_2_outlined, title: 'لا توجد أصناف')
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return ListTile(
                        leading: Icon(categoryIcon(item.purchase.category)),
                        title: Text(item.purchase.itemName),
                        subtitle: Text('${item.purchase.category} • المتاح ${formatQuantity(item.balance)} ${item.purchase.unit}',
                            style: TextStyle(color: item.isLow ? AppColors.red : AppColors.muted)),
                        onTap: () => Navigator.pop(context, item),
                      );
                    },
                  ),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
      ],
    );
  }
}
