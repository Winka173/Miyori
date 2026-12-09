import 'domain.dart';

const partnerCareKind = 'partner_care';
const privateCareKind = 'private_care';
const partnerCareTitle = 'About me';

enum CareField {
  food('Favourite food'),
  color('Favourite colour'),
  dates('Meaningful dates'),
  gifts('Gift preferences'),
  allergies('Allergies'),
  boundaries('Boundaries'),
  giving('How I like to show affection'),
  receiving('How I like to receive affection');

  const CareField(this.label);
  final String label;
  bool get sensitive => this == allergies || this == boundaries;
}

bool validPartnerCare(Json data, {bool private = false, bool cloud = false}) {
  if (data['title'] != partnerCareTitle) return false;
  for (final item in data.entries) {
    if (item.key == 'title') continue;
    final field = CareField.values
        .where((field) => field.name == item.key)
        .firstOrNull;
    final value = item.value;
    if (field == null ||
        cloud && field.sensitive ||
        value is! String ||
        value.runes.length > 340 ||
        !private && value.trim().isEmpty) {
      return false;
    }
  }
  return private || data.length > 1;
}
