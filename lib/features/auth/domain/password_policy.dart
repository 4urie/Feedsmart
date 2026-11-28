const passwordRequirements =
    'Use at least 8 characters with an uppercase letter, a lowercase letter, a number, and a symbol.';

String? validateNewPassword(String? value) {
  final password = value ?? '';
  if (password.runes.length < 8 ||
      !RegExp(r'[A-Z]').hasMatch(password) ||
      !RegExp(r'[a-z]').hasMatch(password) ||
      !RegExp(r'[0-9]').hasMatch(password) ||
      !RegExp(r'[\x21-\x2F\x3A-\x40\x5B-\x60\x7B-\x7E]').hasMatch(password)) {
    return passwordRequirements;
  }
  return null;
}
