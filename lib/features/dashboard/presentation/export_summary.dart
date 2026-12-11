import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/logger.dart';
import '../../../shared/widgets/eco_sheet.dart';
import '../../home/data/profile_providers.dart';
import '../../stress/data/stress_repository.dart';
import '../../stress/domain/stress_models.dart';
import '../data/dashboard_repository.dart';
import '../data/visit_export_repository.dart';
import '../domain/visit_summary_pdf.dart';

/// "Export summary" on the Dashboard (FR-13): asks for a period, builds the
/// PDF on the phone and opens the Android share sheet, so the user decides
/// where it goes (for example to a healthcare provider).
class ExportSummaryButton extends ConsumerStatefulWidget {
  const ExportSummaryButton({super.key});

  @override
  ConsumerState<ExportSummaryButton> createState() =>
      _ExportSummaryButtonState();
}

enum _Period {
  days30('Last 30 days', Duration(days: 30)),
  days90('Last 90 days', Duration(days: 90)),
  all('All time', null);

  const _Period(this.label, this.length);
  final String label;
  final Duration? length;
}

class _ExportSummaryButtonState extends ConsumerState<ExportSummaryButton> {
  bool _busy = false;

  Future<void> _export() async {
    final period = await showEcoSheet<_Period>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'Export a PDF summary of',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            for (final p in _Period.values)
              ListTile(
                leading: const Icon(Icons.date_range),
                title: Text(p.label),
                onTap: () => Navigator.pop(ctx, p),
              ),
          ],
        ),
      ),
    );
    if (period == null || !mounted) return;

    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final now = DateTime.now();
      final from = period.length == null ? null : now.subtract(period.length!);
      final rows = await ref
          .read(visitExportRepositoryProvider)
          .finishedVisits(from: from);
      final profile = await ref
          .read(profileProvider.future)
          .catchError((Object _) => <String, dynamic>{});
      final dashboard = await ref.read(dashboardProvider.future);
      // The quick stress checks for "Your stress over time". If they cannot
      // be loaded the PDF is still made, without them.
      final checks = await ref
          .read(stressChecksProvider.future)
          .catchError((Object _) => <StressCheck>[]);
      final bytes = await buildVisitSummaryPdf(
        userName: (profile['full_name'] as String?)?.trim().isNotEmpty == true
            ? (profile['full_name'] as String).trim()
            : 'EcoWell user',
        rangeLabel: period.label,
        visits: rows,
        streakCount: dashboard.streakCount,
        generatedAt: now,
        checks: checks,
        from: from,
      );
      final day = now.toIso8601String().substring(0, 10);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: 'application/pdf')],
          fileNameOverrides: ['EcoWell summary $day.pdf'],
          subject: 'EcoWell wellness summary',
        ),
      );
    } catch (e) {
      logDebug('PDF export failed: $e');
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Could not create the summary. Check your connection and try '
            'again.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: _busy ? null : _export,
      icon: _busy
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.picture_as_pdf_outlined),
      label: Text(_busy ? 'Preparing…' : 'Export summary (PDF)'),
    );
  }
}
