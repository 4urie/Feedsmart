import 'package:supabase_flutter/supabase_flutter.dart';

String registrationErrorMessage(Object error) {
  if (error is AuthException) {
    switch (error.code) {
      case 'signup_confirmation_required':
        return 'Email verification is unavailable. Please contact your administrator.';
      case 'otp_expired':
      case 'invalid_credentials':
        return 'This code is invalid or has expired. Check it or request a new code.';
      case 'email_address_invalid':
        return 'Enter a valid email address.';
      case 'weak_password':
        return 'Choose a stronger password and try again.';
      case 'user_banned':
        return 'This account is disabled. Please contact your administrator.';
      case 'over_email_send_rate_limit':
        return 'The app has reached its email sending limit. Try again later.';
      case 'email_address_not_authorized':
        return 'Email delivery to this address is unavailable. Please contact your administrator.';
      case 'over_request_rate_limit':
        return 'Too many attempts. Wait a few minutes and try again.';
    }
    if (error.statusCode == '429') {
      return 'Too many attempts. Wait a few minutes and try again.';
    }
  }
  return 'We could not complete this request. Check your connection and try again.';
}
