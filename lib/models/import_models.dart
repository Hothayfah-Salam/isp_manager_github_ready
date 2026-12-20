import 'device_model.dart';

enum ImportDuplicateMode { skip, update }

/// A validated spreadsheet row ready to be stored.
class ImportCandidate {
  final Device device;
  final bool statusGiven;
  final bool broadcastGiven;
  const ImportCandidate(
    this.device, {
    this.statusGiven = false,
    this.broadcastGiven = false,
  });
}

class ImportSummary {
  final int inserted;
  final int updated;
  final int skipped;
  const ImportSummary(
      {this.inserted = 0, this.updated = 0, this.skipped = 0});
}
