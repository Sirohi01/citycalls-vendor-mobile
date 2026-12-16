import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/vendor_models.dart';
import '../providers/vendor_management_providers.dart';
import '../theme/app_theme.dart';
import '../widgets/app_bottom_nav.dart';
import '../widgets/state_views.dart';
import '../widgets/ui_kit.dart';

// The vendor's team: add a technician (creates their OTP login), call them,
// and switch them active/inactive. Inactive technicians can't be assigned.
class VendorRosterScreen extends ConsumerWidget {
  const VendorRosterScreen({super.key});

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final added = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _AddTechnicianSheet(),
    );
    if (added != null && context.mounted) {
      ref.invalidate(vendorTechniciansProvider);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('$added added. They can now sign in with OTP.')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final techniciansAsync = ref.watch(vendorTechniciansProvider);
    final addButton = Padding(
      padding: EdgeInsets.only(bottom: bottomNavClearance(context) - 8),
      child: FloatingActionButton.extended(
        heroTag: 'add-technician',
        backgroundColor: AppColors.ink,
        foregroundColor: Colors.white,
        onPressed: () => _add(context, ref),
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Add technician'),
      ),
    );
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: addButton,
      body: RefreshIndicator(
        color: AppColors.green,
        onRefresh: () async {
          ref.invalidate(vendorTechniciansProvider);
          await ref
              .read(vendorTechniciansProvider.future)
              .catchError((_) => <VendorTechnicianEntry>[]);
        },
        child: techniciansAsync.when(
          skipLoadingOnRefresh: true,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, __) => ListView(
            children: [
              const SizedBox(height: 80),
              AppErrorView(
                  error: err,
                  onRetry: () => ref.invalidate(vendorTechniciansProvider)),
            ],
          ),
          data: (technicians) {
            if (technicians.isEmpty) {
              return ListView(
                children: [
                  const SizedBox(height: 100),
                  const UiEmptyState(
                    icon: Icons.groups_outlined,
                    title: 'No technicians yet',
                    message:
                        'Add your first technician. They sign in to this app with OTP on their mobile.',
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: FilledButton.icon(
                      onPressed: () => _add(context, ref),
                      icon: const Icon(Icons.person_add_alt_1_rounded),
                      label: const Text('Add technician'),
                    ),
                  ),
                ],
              );
            }
            final active = technicians.where((t) => t.active).length;
            return ListView(
              padding: EdgeInsets.fromLTRB(
                  16, 8, 16, bottomNavClearance(context) + 72),
              children: [
                UiSectionLabel(
                    '$active active • ${technicians.length - active} inactive'),
                for (final t in technicians)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _TechnicianCard(technician: t),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _AddTechnicianSheet extends ConsumerStatefulWidget {
  const _AddTechnicianSheet();

  @override
  ConsumerState<_AddTechnicianSheet> createState() =>
      _AddTechnicianSheetState();
}

class _AddTechnicianSheetState extends ConsumerState<_AddTechnicianSheet> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  final _skills = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _mobile.dispose();
    _skills.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    final vendorId = ref.read(ownVendorIdProvider);
    if (vendorId == null) {
      setState(() => _error = 'No vendor company is linked to this account.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final skills = _skills.text
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      await ref.read(vendorManagementRepositoryProvider).inviteTechnician(
            vendorId,
            name: _name.text.trim(),
            mobile: _mobile.text.trim(),
            skills: skills,
          );
      if (mounted) Navigator.pop(context, _name.text.trim());
    } catch (e) {
      if (mounted) setState(() => _error = describeError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Add technician',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const Text(
              'They sign in to CityCalls Field with an OTP on this number.',
              style: TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 18),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                  labelText: 'Full name',
                  prefixIcon: Icon(Icons.person_outline_rounded)),
              validator: (v) =>
                  (v ?? '').trim().length < 2 ? 'Enter the full name' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _mobile,
              keyboardType: TextInputType.phone,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(10),
              ],
              decoration: const InputDecoration(
                  labelText: 'Mobile number',
                  prefixText: '+91 ',
                  prefixIcon: Icon(Icons.phone_iphone_rounded)),
              validator: (v) => RegExp(r'^[6-9]\d{9}$').hasMatch(v ?? '')
                  ? null
                  : 'Enter a valid 10-digit mobile number',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _skills,
              decoration: const InputDecoration(
                  labelText: 'Skills (optional)',
                  hintText: 'AC, Washing machine, RO',
                  prefixIcon: Icon(Icons.handyman_outlined)),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: AppColors.urgent)),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Add to team'),
            ),
          ],
        ),
      ),
    );
  }
}

class _TechnicianCard extends ConsumerStatefulWidget {
  final VendorTechnicianEntry technician;
  const _TechnicianCard({required this.technician});

  @override
  ConsumerState<_TechnicianCard> createState() => _TechnicianCardState();
}

class _TechnicianCardState extends ConsumerState<_TechnicianCard> {
  bool _busy = false;

  Future<void> _toggle() async {
    final t = widget.technician;
    final vendorId = ref.read(ownVendorIdProvider);
    if (vendorId == null || _busy) return;
    if (t.active) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Mark ${t.name ?? 'technician'} inactive?'),
          content: const Text(
              'They stay in your team but can no longer be assigned new jobs.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Mark inactive')),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _busy = true);
    try {
      await ref
          .read(vendorManagementRepositoryProvider)
          .setTechnicianActive(vendorId, t.id, !t.active);
      ref.invalidate(vendorTechniciansProvider);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(describeError(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.technician;
    final initials = (t.name ?? 'T')
        .trim()
        .split(RegExp(r'\s+'))
        .take(2)
        .map((w) => w.isEmpty ? '' : w[0].toUpperCase())
        .join();
    return UiCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: (t.active ? AppColors.green : AppColors.faint)
                .withValues(alpha: 0.15),
            child: Text(initials,
                style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: t.active ? AppColors.greenDark : AppColors.muted)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.name ?? 'Technician',
                    style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                        color: AppColors.ink)),
                if (t.mobile != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text('+91 ${t.mobile}',
                        style: const TextStyle(
                            fontSize: 12.5, color: AppColors.muted)),
                  ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    UiPill(
                        text: t.active ? 'Active' : 'Inactive',
                        color: t.active ? AppColors.success : AppColors.muted),
                    for (final s in t.skills)
                      UiPill(text: s, color: AppColors.info),
                  ],
                ),
              ],
            ),
          ),
          if (t.mobile != null)
            IconButton(
              tooltip: 'Call',
              onPressed: () => launchUrl(
                      Uri(scheme: 'tel', path: '+91${t.mobile}'),
                      mode: LaunchMode.externalApplication)
                  .catchError((_) => false),
              style: IconButton.styleFrom(
                  backgroundColor: AppColors.green.withValues(alpha: 0.1)),
              icon: const Icon(Icons.call_rounded,
                  size: 20, color: AppColors.green),
            ),
          _busy
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2)))
              : PopupMenuButton<String>(
                  tooltip: 'More',
                  onSelected: (_) => _toggle(),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'toggle',
                      child: Text(t.active ? 'Mark inactive' : 'Mark active'),
                    ),
                  ],
                ),
        ],
      ),
    );
  }
}
