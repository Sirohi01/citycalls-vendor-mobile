import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers/auth_providers.dart';
import '../theme/app_theme.dart';
import 'ui_kit.dart';

final gateAccessProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, jobId) async {
      final response = await ref
          .watch(apiClientProvider)
          .dio
          .get('/service-requests/$jobId/gate-access');
      return Map<String, dynamic>.from(response.data['data'] as Map);
    });

class GateAccessCard extends ConsumerStatefulWidget {
  const GateAccessCard({
    super.key,
    required this.jobId,
    this.managerView = false,
  });

  final String jobId;
  final bool managerView;

  @override
  ConsumerState<GateAccessCard> createState() => _GateAccessCardState();
}

class _GateAccessCardState extends ConsumerState<GateAccessCard> {
  bool _saving = false;
  String? _error;

  Future<void> _report(String arrival) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(apiClientProvider)
          .dio
          .patch(
            '/service-requests/${widget.jobId}/gate-access',
            data: {'arrival': arrival},
          );
      if (mounted) ref.invalidate(gateAccessProvider(widget.jobId));
    } on DioException catch (error) {
      final body = error.response?.data;
      if (mounted) {
        setState(
          () => _error = body is Map && body['message'] is String
              ? body['message'] as String
              : 'Could not send the gate update. Try again when online.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final gate = ref.watch(gateAccessProvider(widget.jobId));
    return gate.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => TextButton.icon(
        onPressed: () => ref.invalidate(gateAccessProvider(widget.jobId)),
        icon: const Icon(Icons.refresh),
        label: const Text('Retry loading gate access'),
      ),
      data: (info) {
        if (info['eligible'] != true) return const SizedBox.shrink();
        final code = info['inviteCode'] as String?;
        final shared = info['status'] == 'INVITE_SHARED';
        final arrival = info['arrival'] as String?;
        final blocked = arrival == 'BLOCKED';
        final accent = blocked ? AppColors.urgent : AppColors.greenDark;
        final place = [
          info['society'],
          info['tower'],
          info['flat'],
        ].whereType<String>().where((part) => part.isNotEmpty).join(' · ');
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: UiCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    UiIconTile(
                      icon: Icons.domain_outlined,
                      color: accent,
                      size: 42,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Gate access',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            blocked
                                ? 'Entry blocked'
                                : arrival == 'AT_GATE'
                                ? 'Arrival reported'
                                : shared
                                ? 'Mygate invite shared'
                                : 'No invite shared',
                            style: TextStyle(
                              color: shared ? accent : AppColors.muted,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (shared)
                  Text(place)
                else
                  const Text(
                    'If the site requires a pass, contact the resident before arrival.',
                  ),
                if (code != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.greenSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            code,
                            style: const TextStyle(
                              fontSize: 23,
                              letterSpacing: 4,
                              fontWeight: FontWeight.w800,
                              color: AppColors.ink,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Copy Mygate invite code',
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: code));
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Invite code copied'),
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.copy_rounded),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Show this code to society security at the gate.',
                    style: TextStyle(color: AppColors.muted),
                  ),
                ],
                if (info['canReportArrival'] == true && !widget.managerView) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.tonal(
                        onPressed: _saving || arrival == 'AT_GATE'
                            ? null
                            : () => _report('AT_GATE'),
                        child: const Text('At the gate'),
                      ),
                      OutlinedButton(
                        onPressed: _saving || blocked
                            ? null
                            : () => _report('BLOCKED'),
                        child: const Text('Report blocked entry'),
                      ),
                    ],
                  ),
                ],
                if (_error != null)
                  Text(
                    _error!,
                    style: const TextStyle(color: AppColors.urgent),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
