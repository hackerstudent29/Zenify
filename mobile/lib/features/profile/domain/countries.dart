/// ISO 3166-1 alpha-2 countries offered in the profile editor.
class Country {
  const Country(this.code, this.name);
  final String code;
  final String name;

  /// Flag emoji built from regional-indicator symbols.
  String get flag => flagFor(code);

  static String flagFor(String code) {
    final c = code.toUpperCase();
    if (c.length != 2) return '🌐';
    return String.fromCharCodes([for (final u in c.codeUnits) 0x1F1E6 + (u - 0x41)]);
  }
}

const List<Country> kCountries = [
  Country('IN', 'India'), Country('US', 'United States'), Country('GB', 'United Kingdom'), Country('CA', 'Canada'),
  Country('AU', 'Australia'), Country('NZ', 'New Zealand'), Country('SG', 'Singapore'), Country('MY', 'Malaysia'),
  Country('LK', 'Sri Lanka'), Country('NP', 'Nepal'), Country('BD', 'Bangladesh'), Country('PK', 'Pakistan'),
  Country('AE', 'United Arab Emirates'), Country('SA', 'Saudi Arabia'), Country('QA', 'Qatar'), Country('KW', 'Kuwait'),
  Country('OM', 'Oman'), Country('BH', 'Bahrain'), Country('DE', 'Germany'), Country('FR', 'France'),
  Country('ES', 'Spain'), Country('IT', 'Italy'), Country('NL', 'Netherlands'), Country('SE', 'Sweden'),
  Country('NO', 'Norway'), Country('DK', 'Denmark'), Country('FI', 'Finland'), Country('IE', 'Ireland'),
  Country('CH', 'Switzerland'), Country('AT', 'Austria'), Country('BE', 'Belgium'), Country('PT', 'Portugal'),
  Country('PL', 'Poland'), Country('RU', 'Russia'), Country('UA', 'Ukraine'), Country('TR', 'Turkey'),
  Country('JP', 'Japan'), Country('KR', 'South Korea'), Country('CN', 'China'), Country('HK', 'Hong Kong'),
  Country('TW', 'Taiwan'), Country('TH', 'Thailand'), Country('VN', 'Vietnam'), Country('ID', 'Indonesia'),
  Country('PH', 'Philippines'), Country('BR', 'Brazil'), Country('AR', 'Argentina'), Country('MX', 'Mexico'),
  Country('CL', 'Chile'), Country('CO', 'Colombia'), Country('PE', 'Peru'), Country('ZA', 'South Africa'),
  Country('NG', 'Nigeria'), Country('KE', 'Kenya'), Country('EG', 'Egypt'), Country('GH', 'Ghana'),
  Country('IL', 'Israel'), Country('IR', 'Iran'), Country('MU', 'Mauritius'), Country('FJ', 'Fiji'),
];

Country? countryByCode(String? code) {
  if (code == null) return null;
  final u = code.toUpperCase();
  for (final c in kCountries) {
    if (c.code == u) return c;
  }
  return null;
}

const List<String> kLanguagePresets = ['Tamil', 'Hindi', 'Telugu', 'Malayalam', 'Kannada', 'Punjabi', 'Bengali', 'Marathi', 'English', 'Korean', 'Japanese', 'Spanish', 'Arabic', 'French'];
const List<String> kGenrePresets = ['Film', 'Pop', 'Hip-hop', 'Rock', 'Indie', 'Classical', 'Carnatic', 'Folk', 'EDM', 'Lo-fi', 'Jazz', 'Devotional', 'Melody', 'Retro'];
