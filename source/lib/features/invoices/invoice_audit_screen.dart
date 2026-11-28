import 'package:flutter/material.dart';

import '../../core/data/invoice_repository.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/format.dart';

class InvoiceAuditScreen extends StatelessWidget {
  const InvoiceAuditScreen({
    super.key,
    this.invoiceId,
    this.number,
  });

  final int? invoiceId;
  final String? number;

  String _actionLabel(String action) => switch (action) {
        'created' => 'Invoice created',
        'updated' => 'Invoice edited',
        'deleted' => 'Invoice deleted',
        _ => 'Document event',
      };

  IconData _actionIcon(String action) => switch (action) {
        'created' => Icons.add_circle_outline,
        'updated' => Icons.edit_note_rounded,
        'deleted' => Icons.delete_outline_rounded,
        _ => Icons.history_rounded,
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(number == null ? 'Invoice audit trail' : 'Audit: $number')),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: FutureBuilder<List<Map<String, Object?>>>(
            future: InvoiceRepository.instance.auditHistory(invoiceId: invoiceId),
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('Could not load audit history: ${snapshot.error}'),
                  ),
                );
              }
              final events = snapshot.data ?? const [];
              if (events.isEmpty) {
                return const Center(child: Text('No audit events found.'));
              }
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(
                        '${events.length} recorded event${events.length == 1 ? '' : 's'}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final event in events)
                    Card(
                      child: ListTile(
                        leading: Icon(
                          _actionIcon(event['action'] as String),
                          color: AppColors.cyan,
                        ),
                        title: Text(
                          _actionLabel(event['action'] as String),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${event['document_kind']}  •  ${DateTime.parse(event['created_at'] as String).toLocal()}',
                        ),
                        trailing: Text(
                          inr.format((event['document_total'] as num).toDouble()),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
