import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Customer-facing reference for a request, derived from its server UUID so
/// the app and CMS show the same value (for example `SR-1A2B3C4D`). The CMS
/// request search matches the same characters.
String requestReference(String kind, String id) {
  final prefix = switch (kind) {
    'service' => 'SR',
    'warranty' => 'WR',
    'amc' => 'AMC',
    _ => 'QT',
  };
  final compact = id.replaceAll('-', '').toUpperCase();
  final code = compact.length >= 8 ? compact.substring(0, 8) : compact;
  return '$prefix-$code';
}

String requestKindLabel(String kind) => switch (kind) {
  'service' => 'Service request',
  'warranty' => 'Warranty registration',
  'amc' => 'AMC request',
  _ => 'Quote enquiry',
};

IconData requestKindIcon(String kind) => switch (kind) {
  'service' => Icons.build_circle_outlined,
  'warranty' => Icons.verified_outlined,
  'amc' => Icons.event_repeat_rounded,
  _ => Icons.request_quote_outlined,
};

class RequestStatusStyle {
  const RequestStatusStyle(this.label, this.foreground, this.background, this.icon);
  final String label;
  final Color foreground;
  final Color background;
  final IconData icon;
}

RequestStatusStyle requestStatusStyle(String status) => switch (status) {
  'submitted' => const RequestStatusStyle('Submitted', Color(0xFF475467), Color(0xFFF2F4F7), Icons.schedule_rounded),
  'in_review' => const RequestStatusStyle('In review', Color(0xFF175CD3), Color(0xFFEFF8FF), Icons.manage_search_rounded),
  'assigned' => const RequestStatusStyle('Assigned', Color(0xFF5925DC), Color(0xFFF4F3FF), Icons.person_pin_circle_outlined),
  'waiting_for_customer' => const RequestStatusStyle('Action needed', Color(0xFFB54708), Color(0xFFFFFAEB), Icons.error_outline_rounded),
  'quote_preparing' => const RequestStatusStyle('Preparing quote', Color(0xFF175CD3), Color(0xFFEFF8FF), Icons.edit_note_rounded),
  'quote_sent' => const RequestStatusStyle('Quote sent', Color(0xFF067647), Color(0xFFECFDF3), Icons.mark_email_read_outlined),
  'resolved' => const RequestStatusStyle('Resolved', Color(0xFF067647), Color(0xFFECFDF3), Icons.check_circle_outline_rounded),
  'closed' => const RequestStatusStyle('Closed', Color(0xFF344054), Color(0xFFEAECF0), Icons.task_alt_rounded),
  _ => RequestStatusStyle(_titleCase(status), const Color(0xFF475467), const Color(0xFFF2F4F7), Icons.info_outline_rounded),
};

/// Plain-language next step for the customer.
String requestNextStep(String kind, String status) => switch (status) {
  'submitted' => 'Received. Our team will review it shortly.',
  'in_review' => 'Our team is reviewing the details.',
  'assigned' => kind == 'quote' ? 'A sales specialist is handling your enquiry.' : 'An engineer has been assigned.',
  'waiting_for_customer' => 'We need more information from you. Please check the note or contact support.',
  'quote_preparing' => 'Your quotation is being prepared.',
  'quote_sent' => 'Your quotation has been sent. Check your email.',
  'resolved' => 'Resolved. Contact support if the issue returns.',
  'closed' => 'This request is closed.',
  _ => '',
};

String problemCategoryLabel(Object? value) => switch (value?.toString()) {
  'alarm' => 'Alarm or error code',
  'battery' => 'Battery issue',
  'performance' => 'Performance issue',
  'installation' => 'Installation',
  'other' => 'Other issue',
  null || '' => 'Issue',
  final other => _titleCase(other),
};

/// "Today, 10:07 pm", "Yesterday, 9:15 am" or "26 Nov 2026, 10:07 pm".
String formatRequestDate(DateTime value, {DateTime? now}) {
  final local = value.toLocal();
  final current = (now ?? DateTime.now()).toLocal();
  final today = DateTime(current.year, current.month, current.day);
  final day = DateTime(local.year, local.month, local.day);
  final time = DateFormat('h:mm a').format(local).toLowerCase();
  final difference = today.difference(day).inDays;
  if (difference == 0) return 'Today, $time';
  if (difference == 1) return 'Yesterday, $time';
  return '${DateFormat('d MMM yyyy').format(local)}, $time';
}

String _titleCase(String value) {
  final words = value.replaceAll('_', ' ').trim().split(RegExp(r'\s+'));
  final text = words.where((word) => word.isNotEmpty).join(' ').toLowerCase();
  return text.isEmpty ? '' : '${text[0].toUpperCase()}${text.substring(1)}';
}
