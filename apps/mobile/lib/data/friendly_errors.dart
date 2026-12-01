import 'dart:async';
import 'dart:io';

/// Converts low-level network, server and parsing failures into short,
/// customer-friendly messages. Server `detail` messages that are already
/// written for customers (for example "Verify your email address…") are kept.
String friendlyError(
  Object? error, {
  String fallback = 'Something went wrong. Please try again.',
}) {
  if (error is SocketException ||
      error is HandshakeException ||
      error is TimeoutException) {
    return offlineMessage;
  }
  if (error is FormatException) {
    return 'We received an unexpected response. Please try again.';
  }
  if (error is HttpException) return friendlyServerMessage(error.message, fallback: fallback);
  if (error == null) return fallback;
  final text = error.toString();
  if (_looksOffline(text)) return offlineMessage;
  return fallback;
}

const offlineMessage =
    'You seem to be offline or the connection is slow. Check your internet and try again.';
const sessionMessage = 'Your session has expired. Please sign in again.';
const serviceBusyMessage =
    'Our service is temporarily unavailable. Please try again in a few minutes.';

String friendlyServerMessage(String message, {String fallback = 'Something went wrong. Please try again.'}) {
  final text = message.trim();
  if (text.isEmpty) return fallback;
  final lower = text.toLowerCase();
  if (_looksOffline(lower)) return offlineMessage;
  if (lower.contains('token is invalid') ||
      lower.contains('invalid or expired') ||
      lower.contains('sign-in is required')) {
    return sessionMessage;
  }
  if (lower.contains('internal server error') ||
      lower.contains('temporarily unavailable') ||
      lower.contains('not configured') ||
      RegExp(r'\((5\d\d)\)').hasMatch(lower)) {
    return serviceBusyMessage;
  }
  if (RegExp(r'\((4\d\d)\)').hasMatch(lower) ||
      lower.contains('exception') ||
      lower.contains('httpexception')) {
    return fallback;
  }
  return text;
}

bool _looksOffline(String value) {
  final lower = value.toLowerCase();
  return lower.contains('socketexception') ||
      lower.contains('failed host lookup') ||
      lower.contains('connection refused') ||
      lower.contains('connection closed') ||
      lower.contains('network is unreachable') ||
      lower.contains('timeoutexception') ||
      lower.contains('timed out');
}
