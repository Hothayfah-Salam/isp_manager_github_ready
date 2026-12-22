/// Shared labels for the distribution screens.
const placeTypes = <String, String>{
  'house': 'منزل',
  'roof': 'سطح',
  'pole': 'عمود',
  'other': 'موقع آخر',
};
const assetTypes = <String, String>{
  'modem': 'مودم / جهاز تغطية',
  'box': 'صندوق',
  'socket': 'أفياش وملحقات',
  'cable': 'سلك / مادة',
  'switch': 'سويتش',
  'other': 'نوع آخر (اكتب اسمه)',
};

/// Which purchase categories can feed each kind of point content.
const assetCategoryMap = <String, List<String>>{
  'modem': ['broadcastDevice'],
  'box': ['box'],
  'socket': ['other'],
  'cable': ['cable'],
  'other': ['other'],
  'switch': ['networkSwitch'],
};

extension NonEmptyString on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
