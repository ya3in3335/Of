import 'text_normalizer.dart';

/// The 58 wilayas of Algeria (code order), as suggestions in the customer
/// form. Free text is still accepted, so administrative changes do not
/// require an app update.
const algerianWilayas = <String>[
  'Adrar',
  'Chlef',
  'Laghouat',
  'Oum El Bouaghi',
  'Batna',
  'Béjaïa',
  'Biskra',
  'Béchar',
  'Blida',
  'Bouira',
  'Tamanrasset',
  'Tébessa',
  'Tlemcen',
  'Tiaret',
  'Tizi Ouzou',
  'Alger',
  'Djelfa',
  'Jijel',
  'Sétif',
  'Saïda',
  'Skikda',
  'Sidi Bel Abbès',
  'Annaba',
  'Guelma',
  'Constantine',
  'Médéa',
  'Mostaganem',
  "M'Sila",
  'Mascara',
  'Ouargla',
  'Oran',
  'El Bayadh',
  'Illizi',
  'Bordj Bou Arréridj',
  'Boumerdès',
  'El Tarf',
  'Tindouf',
  'Tissemsilt',
  'El Oued',
  'Khenchela',
  'Souk Ahras',
  'Tipaza',
  'Mila',
  'Aïn Defla',
  'Naâma',
  'Aïn Témouchent',
  'Ghardaïa',
  'Relizane',
  'Timimoun',
  'Bordj Badji Mokhtar',
  'Ouled Djellal',
  'Béni Abbès',
  'In Salah',
  'In Guezzam',
  'Touggourt',
  'Djanet',
  "El M'Ghair",
  'El Meniaa',
];

/// The canonical wilaya whose name matches [raw], or null when none does.
///
/// Geocoders answer with their own wording — "Ghardaïa Province", "Wilaya de
/// Blida", "الجزائر" — and the form should still land on the entry the rest of
/// the app filters by. The caller keeps the raw text when this returns null,
/// so an administrative change never loses what the geocoder said.
String? matchWilaya(String raw) {
  final needle = TextNormalizer.normalize(
    raw.replaceAll(RegExp(r'\b(province|wilaya|de|d)\b', caseSensitive: false), ' '),
  );
  if (needle.isEmpty) return null;
  for (final w in algerianWilayas) {
    if (TextNormalizer.normalize(w) == needle) return w;
  }
  for (final w in algerianWilayas) {
    final n = TextNormalizer.normalize(w);
    if (n.isNotEmpty && (needle.contains(n) || n.contains(needle))) return w;
  }
  return null;
}
