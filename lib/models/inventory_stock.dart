/// Shared stock arithmetic for whole devices and measured consumables.
class InventoryStock {
  const InventoryStock._();

  static const double tolerance = 0.000001;

  static double remaining({required double purchased, required double used}) =>
      (purchased - used).clamp(0, double.infinity);

  static bool isLow({required double available, required double minimum}) =>
      minimum > 0 && available <= minimum + tolerance;

  static bool canConsume({
    required double purchased,
    required double used,
    required double requested,
  }) {
    if (requested <= 0) return false;
    return requested <= remaining(purchased: purchased, used: used) + tolerance;
  }
}
