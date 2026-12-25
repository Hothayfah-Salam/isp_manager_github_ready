import 'package:material_ui/material_ui.dart';

import '../../services/inventory_service.dart';
import '../../utils/app_utils.dart';

class MovementTile extends StatelessWidget {
  final MovementRow row;
  final bool showItem;
  const MovementTile({super.key, required this.row, this.showItem = true});

  @override
  Widget build(BuildContext context) {
    final m = row.movement;
    final target = [
      if (row.pointName.isNotEmpty) 'نقطة: ${row.pointName}',
      if (row.clientName.isNotEmpty) 'عميل: ${row.clientName}',
      if (row.deviceName.isNotEmpty) 'جهاز: ${row.deviceName}',
      if (m.pointId == null && m.clientId == null && row.pointName.isEmpty) 'المخزن',
    ].join(' • ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: movementColor(m.type).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(movementIcon(m.type), color: movementColor(m.type), size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(showItem ? '${m.type.label} — ${row.itemName}' : m.type.label,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              if (target.isNotEmpty)
                Text(target, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
              Text(
                [
                  formatIsoDateTime(m.createdAt),
                  if (m.note.isNotEmpty) m.note,
                ].join(' • '),
                style: const TextStyle(color: AppColors.muted, fontSize: 11),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ]),
          ),
          const SizedBox(width: 8),
          Text(
            '${m.quantity > 0 ? '+' : ''}${formatQuantity(m.quantity)}',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: m.quantity > 0 ? AppColors.green : AppColors.orange,
            ),
          ),
        ]),
      ),
    );
  }
}
