/// Strict rules for the farm details, shared by both registration screens.
class FarmValidators {
  FarmValidators._();

  static const int addressMax = 200;

  /// Trims and collapses repeated spaces and line breaks. Validate and save
  /// this form of the text.
  static String clean(String? value) =>
      (value ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');

  static int _letters(String v) =>
      RegExp(r'\p{L}', unicode: true).allMatches(v).length;

  static String? farmName(String? value) {
    final v = clean(value);
    if (v.isEmpty) return 'Enter your farm name';
    if (v.length < 3) return 'Farm name is too short';
    if (v.length > 50) return 'Farm name must be under 50 characters';
    if (!RegExp(r"^[\p{L}\p{M}0-9 .,&'()-]+$", unicode: true).hasMatch(v)) {
      return 'Remove special symbols from the farm name';
    }
    if (_letters(v) < 2) return 'Farm name must contain letters';
    return null;
  }

  static String? ownerName(String? value) {
    final v = clean(value);
    if (v.isEmpty) return 'Enter owner name';
    if (v.length > 50) return 'Owner name must be under 50 characters';
    if (!RegExp(r"^[a-zA-Z .'-]+$").hasMatch(v)) return 'Use letters only';
    if (_letters(v) < 2) return 'Enter a valid owner name';
    return null;
  }

  /// Indian mobile numbers: 10 digits starting with 6 to 9.
  static String? mobile(String? value) {
    final v = (value ?? '').trim();
    if (v.isEmpty) return 'Enter mobile number';
    if (!RegExp(r'^[6-9][0-9]{9}$').hasMatch(v) ||
        RegExp(r'^(\d)\1{9}$').hasMatch(v)) {
      return 'Enter a valid 10-digit mobile number';
    }
    return null;
  }

  static String? address(String? value) {
    final v = clean(value);
    if (v.isEmpty) return 'Enter your farm address';
    if (v.length < 20) {
      return 'Enter the full address: village or area, city, state, PIN';
    }
    if (v.length > addressMax) {
      return 'Address must be under $addressMax characters';
    }
    if (!RegExp(r"^[\p{L}\p{M}\p{N} .,/#&'():-]+$", unicode: true)
        .hasMatch(v)) {
      return 'Address contains symbols that are not allowed';
    }
    if (_letters(v) < 10 ||
        v.split(RegExp(r'[ ,]+')).where((w) => _letters(w) >= 2).length < 3) {
      return 'Add village or area, city and state';
    }
    if (RegExp(r'(.)\1{4,}').hasMatch(v.replaceAll(RegExp(r'[0-9]'), ''))) {
      return 'Remove the repeated characters';
    }
    if (RegExp(r'\d{7,}').hasMatch(v)) {
      return 'Do not put phone or other long numbers in the address';
    }
    if (!RegExp(r'(?<!\d)[1-9]\d{2} ?\d{3}(?!\d)').hasMatch(v)) {
      return 'Include the 6-digit PIN code';
    }
    return null;
  }
}