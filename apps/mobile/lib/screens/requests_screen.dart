import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../data/customer_requests_repository.dart';
import '../data/friendly_errors.dart';
import '../data/request_display.dart';
import '../theme/app_theme.dart';
import '../widgets/app_components.dart';
import 'solution_finder_screen.dart';

class RequestsScreen extends StatefulWidget {
  const RequestsScreen({super.key, required this.onNavigate});
  final ValueChanged<int> onNavigate;

  @override
  State<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends State<RequestsScreen> {
  final _repository = CustomerRequestsRepository();
  late Future<List<CustomerRequestRecord>> _requests = _repository.loadMine();

  Future<void> _reload() async {
    final next = _repository.loadMine();
    setState(() => _requests = next);
    try {
      await next;
    } catch (_) {}
  }

  void _openPhotoPreview(String url) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Container(
              color: Colors.black,
              constraints: const BoxConstraints(maxHeight: 520),
              child: InteractiveViewer(
                child: Center(
                  child: Image.network(
                    url,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Padding(
                      padding: EdgeInsets.all(24),
                      child: Icon(
                        Icons.broken_image_outlined,
                        color: Colors.white70,
                        size: 40,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton.filled(
                style: IconButton.styleFrom(backgroundColor: Colors.black54),
                onPressed: () => Navigator.of(ctx).pop(),
                icon: const Icon(Icons.close_rounded, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _reload,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 28),
      children: [
        const Text(
          'My requests',
          style: TextStyle(
            color: AppColors.ink,
            fontSize: 24,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 5),
        const Text(
          'Enquiries, service, warranty and AMC updates in one place.',
          style: TextStyle(color: AppColors.muted, fontSize: 13),
        ),
        const SizedBox(height: 18),
        FutureBuilder<List<CustomerRequestRecord>>(
          future: _requests,
          builder: (context, snapshot) {
            if (FirebaseAuth.instance.currentUser == null) {
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      const NoticeCard(
                        message: 'Sign in to view your requests and updates.',
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () => widget.onNavigate(4),
                        child: const Text('Go to account'),
                      ),
                    ],
                  ),
                ),
              );
            }
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
              );
            }
            if (snapshot.hasError) {
              return EmptyState(
                icon: Icons.wifi_off_rounded,
                title: 'Requests unavailable',
                message: friendlyError(
                  snapshot.error,
                  fallback: 'Could not load your requests. Please try again.',
                ),
                actionLabel: 'Retry',
                onAction: _reload,
              );
            }
            final rows = snapshot.data ?? const <CustomerRequestRecord>[];
            if (rows.isEmpty) {
              return Card(
                child: EmptyState(
                  icon: Icons.inbox_outlined,
                  title: 'No requests yet',
                  message: 'Start a guided enquiry or service request. Your updates will appear here.',
                  actionLabel: 'Find a solution',
                  onAction: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const SolutionFinderScreen(),
                    ),
                  ),
                ),
              );
            }
            return Column(
              children: [
                for (final request in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _RequestCard(
                      request: request,
                      summary: _summary(request),
                      attachments: _attachments(request),
                      onOpenPhoto: _openPhotoPreview,
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _reload,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Refresh requests'),
        ),
      ],
    ),
  );

  List<String> _attachments(CustomerRequestRecord request) =>
      (request.payload['attachments'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .where((url) => url.startsWith('https://'))
          .toList(growable: false);

  String _summary(CustomerRequestRecord request) => switch (request.kind) {
    'service' =>
      '${request.payload['product_model'] ?? 'Equipment'} · ${problemCategoryLabel(request.payload['problem_category'])}',
    'warranty' =>
      '${request.payload['product_type'] ?? 'Product'} · ${request.payload['product_model'] ?? 'Model not provided'} · Serial ${request.payload['serial_number'] ?? '—'} · Purchased ${request.payload['purchase_date'] ?? '—'}',
    'amc' =>
      '${request.payload['product_type'] ?? 'Product'} · ${request.payload['product_model'] ?? 'Model not provided'} · Serial ${request.payload['serial_number'] ?? '—'} · ${request.payload['location'] ?? 'Location'}',
    _ =>
      '${request.payload['application'] ?? 'Application'} · Qty ${request.payload['quantity'] ?? 1}',
  };
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({
    required this.request,
    required this.summary,
    required this.attachments,
    required this.onOpenPhoto,
  });

  final CustomerRequestRecord request;
  final String summary;
  final List<String> attachments;
  final ValueChanged<String> onOpenPhoto;

  @override
  Widget build(BuildContext context) {
    final status = requestStatusStyle(request.status);
    final reference = requestReference(request.kind, request.id);
    final nextStep = requestNextStep(request.kind, request.status);
    final needsAction = request.status == 'waiting_for_customer';
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 15, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FC),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    requestKindIcon(request.kind),
                    color: AppColors.blue,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        requestKindLabel(request.kind),
                        style: const TextStyle(
                          color: AppColors.ink,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      SelectableText(
                        reference,
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: .3,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Semantics(
                  label: 'Status: ${status.label}',
                  excludeSemantics: true,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(8, 5, 10, 5),
                    decoration: BoxDecoration(
                      color: status.background,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: status.foreground.withValues(alpha: .18),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(status.icon, size: 14, color: status.foreground),
                        const SizedBox(width: 4),
                        Text(
                          status.label,
                          style: TextStyle(
                            color: status.foreground,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              summary,
              style: const TextStyle(
                color: AppColors.ink,
                fontSize: 13,
                height: 1.4,
              ),
            ),
            if (nextStep.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                nextStep,
                style: TextStyle(
                  color: needsAction ? status.foreground : AppColors.muted,
                  fontSize: 12,
                  height: 1.4,
                  fontWeight: needsAction ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
            if (request.resolutionNote?.isNotEmpty == true) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7F9FC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Note from EnerTech',
                      style: TextStyle(
                        color: AppColors.muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      request.resolutionNote!,
                      style: const TextStyle(
                        color: AppColors.ink,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(
                  Icons.event_outlined,
                  size: 14,
                  color: AppColors.muted,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    formatRequestDate(request.createdAt),
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 12,
                    ),
                  ),
                ),
                if (attachments.isNotEmpty)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () => onOpenPhoto(attachments.first),
                    icon: const Icon(Icons.photo_outlined, size: 16),
                    label: Text(
                      attachments.length == 1
                          ? '1 photo'
                          : '${attachments.length} photos',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
