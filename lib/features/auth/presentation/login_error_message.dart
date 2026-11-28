import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/login_failure.dart';

/// Only fixed, user-facing copy may cross the login error boundary.
String loginErrorMessage(Object error) {
  const invalidCredentials =
      'Incorrect username, email, or password. Please check your details and try again.';
  const connectionError =
      'Unable to connect. Check your internet connection and try again.';
  const disabled =
      'This account is disabled. Please contact your administrator.';

  if (error == LoginFailure.invalidCredentials) return invalidCredentials;
  if (error == LoginFailure.accountDisabled) return disabled;
  if (error is TimeoutException || error is http.ClientException) {
    return connectionError;
  }
  if (error is AuthException) {
    switch (error.code) {
      case 'invalid_credentials':
        return invalidCredentials;
      case 'email_not_confirmed':
        return 'Please confirm your email before signing in. Check your inbox and spam folder for the verification code.';
      case 'email_address_invalid':
        return 'Please check your email address and try again.';
      case 'user_banned':
        return disabled;
      case 'over_request_rate_limit':
      case 'over_email_send_rate_limit':
        return 'Too many sign-in attempts. Please wait a few minutes and try again.';
      case 'request_timeout':
        return connectionError;
    }
    if (error.statusCode == '429') {
      return 'Too many sign-in attempts. Please wait a few minutes and try again.';
    }
    if (error is AuthRetryableFetchException) return connectionError;
  }
  return 'We couldn\'t sign you in right now. Please try again. If this continues, contact your administrator.';
}
