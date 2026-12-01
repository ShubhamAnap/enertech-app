import 'dart:async';
import 'dart:io';

import 'package:enertech_customer/data/friendly_errors.dart';
import 'package:enertech_customer/data/request_display.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('request reference is stable and prefixed by kind', () {
    const id = '1a2b3c4d-5e6f-7a8b-9c0d-112233445566';
    expect(requestReference('service', id), 'SR-1A2B3C4D');
    expect(requestReference('quote', id), 'QT-1A2B3C4D');
    expect(requestReference('warranty', id), 'WR-1A2B3C4D');
    expect(requestReference('amc', id), 'AMC-1A2B3C4D');
  });

  test('statuses have distinct, readable styles', () {
    expect(requestStatusStyle('waiting_for_customer').label, 'Action needed');
    expect(requestStatusStyle('in_review').label, 'In review');
    expect(
      requestStatusStyle('closed').background,
      isNot(requestStatusStyle('submitted').background),
    );
    expect(requestStatusStyle('some_new_state').label, 'Some new state');
  });

  test('dates are human readable', () {
    final now = DateTime(2026, 12, 1, 18);
    expect(formatRequestDate(DateTime(2026, 12, 1, 9, 5), now: now), 'Today, 9:05 am');
    expect(formatRequestDate(DateTime(2026, 11, 30, 22, 7), now: now), 'Yesterday, 10:07 pm');
    expect(formatRequestDate(DateTime(2026, 11, 26, 22, 7), now: now), '26 Nov 2026, 10:07 pm');
  });

  test('problem categories are labelled', () {
    expect(problemCategoryLabel('performance'), 'Performance issue');
    expect(problemCategoryLabel(null), 'Issue');
  });

  group('friendlyError', () {
    test('network failures become an offline message', () {
      expect(friendlyError(const SocketException('Failed host lookup')), offlineMessage);
      expect(friendlyError(TimeoutException('x')), offlineMessage);
    });

    test('technical server errors are hidden', () {
      expect(friendlyServerMessage('Internal server error.'), serviceBusyMessage);
      expect(friendlyServerMessage('The request could not be completed (502).'), serviceBusyMessage);
      expect(friendlyServerMessage('The sign-in token is invalid or expired'), sessionMessage);
    });

    test('customer-facing server messages are kept', () {
      const message = 'Verify your email address before submitting a request';
      expect(friendlyError(const HttpException(message)), message);
    });
  });
}
