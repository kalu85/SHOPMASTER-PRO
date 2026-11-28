import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/data/invoice_repository.dart';
import '../../core/models/invoice.dart';
import '../../core/theme/app_colors.dart';
import '../../core/models/serial.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/utils/format.dart';
import 'invoice_detail_screen.dart';
import 'invoice_form_screen.dart';
import 'invoice_audit_screen.dart';

/// Sale Counter (green) and Purchase Counter (purple): history plus "New".
class InvoicesScreen extends StatefulWidget {
  const InvoicesScreen({super.key, required this.kind});

  final InvoiceKind kind;

  @override
  State<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends State<InvoicesScreen> {
  final _repo = InvoiceRepository.instance;
  final _search = TextEditingController();
  DocType _doc = DocType.invoice;
  List<Invoice> _items = [];
  bool _loading = true;
  bool _hasMore = false;
  bool _loadingMore = false;
  String? _error;
  Timer? _searchDebounce;
  int _loadGeneration = 0;

  static const int _pageSize = 100;

  bool get _isSale => widget.kind == InvoiceKind.sale;
  Color get _color => _isSale ? AppColors.sales : AppColors.purchases;

  List<DocType> get _docTypes => _isSale
      ? const [DocType.invoice, DocType.quotation, DocType.returnNote]
      : const [DocType.invoice, DocType.returnNote];

  String _tabLabel(DocType t) => switch (t) {
        DocType.invoice => 'Invoices',
        DocType.quotation => 'Quotations',
        DocType.returnNote => 'Returns',
      };

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _scheduleLoad({bool immediate = false}) {
    _searchDebounce?.cancel();
    final generation = ++_loadGeneration;
    if (mounted) setState(() => _loading = true);
    void run() => _load(generation);
    if (immediate) {
      run();
    } else {
      _searchDebounce = Timer(const Duration(milliseconds: 300), run);
    }
  }

  Future<void> _load([int? requestedGeneration]) async {
    final generation = requestedGeneration ?? ++_loadGeneration;
    if (mounted) setState(() => _loading = true);
    try {
      final page = await _repo.list(
        widget.kind,
        _doc,
        query: _search.text,
        limit: _pageSize + 1,
      );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loadingMore = false;
        _hasMore = page.length > _pageSize;
        _items = page.take(_pageSize).toList();
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = 'Could not load: $e';
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    final generation = _loadGeneration;
    setState(() => _loadingMore = true);
    try {
      final page = await _repo.list(
        widget.kind,
        _doc,
        query: _search.text,
        limit: _pageSize + 1,
        offset: _items.length,
      );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _hasMore = page.length > _pageSize;
        _items.addAll(page.take(_pageSize));
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() => _loadingMore = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load older documents: $e')),
      );
    }
  }

  Future<void> _new() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => InvoiceFormScreen(kind: widget.kind, docType: _doc),
      ),
    );
    if (saved == true) _load();
  }

  Future<void> _open(Invoice inv) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => InvoiceDetailScreen(invoice: inv)),
    );
    if (changed == true) _load();
  }

  /// Edit directly from the history list; the document number is preserved.
  Future<void> _edit(Invoice inv) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => InvoiceFormScreen(
          kind: inv.kind,
          docType: inv.docType,
          existing: inv,
        ),
      ),
    );
    if (changed == true) await _load();
  }

  /// Delete from history only after confirmation. Repository reverses stock,
  /// serial, party-ledger and cash/bank effects in the same database transaction.
  Future<void> _delete(Invoice inv) async {
    final ok = await confirmDialog(
      context,
      title: 'Delete ${inv.number}?',
      message: 'This permanently deletes this document and reverses its '
          'stock, serial, party balance and cash/bank effects. '
          'The document number will not be reused.',
      confirmLabel: 'Delete',
    );
    if (!ok || !mounted) return;
    try {
      await _repo.delete(inv.id!);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Deleted ${inv.number}')),
      );
      await _load();
    } on SerialException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete ${inv.number}: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: _color,
        foregroundColor: AppColors.navy,
        onPressed: _new,
        icon: const Icon(Icons.add_rounded),
        label: Text('New ${docTitle(widget.kind, _doc)}'),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<DocType>(
                    segments: [
                      for (final t in _docTypes)
                        ButtonSegment(value: t, label: Text(_tabLabel(t))),
                    ],
                    selected: {_doc},
                    onSelectionChanged: (s) {
                      setState(() => _doc = s.first);
                      _scheduleLoad(immediate: true);
                    },
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _search,
                        onChanged: (_) => _scheduleLoad(),
                        decoration: InputDecoration(
                          hintText: 'Search number, name or phone',
                          prefixIcon: const Icon(Icons.search_rounded),
                          filled: true,
                          fillColor: AppColors.white,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Invoice audit trail',
                      icon: const Icon(Icons.history_rounded),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const InvoiceAuditScreen(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(child: _content()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _content() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center),
        ),
      );
    }
    if (_items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _search.text.isEmpty
                ? 'Nothing here yet. Tap "New ${docTitle(widget.kind, _doc)}".'
                : 'No results for your search.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textMuted),
          ),
        ),
      );
    }
    final totalValue = _items.fold<double>(
      0,
      (sum, inv) => sum + inv.grandTotal,
    );
    final totalDue = _items.fold<double>(
      0,
      (sum, inv) => sum + (inv.docType == DocType.quotation ? 0 : inv.due),
    );
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      itemCount: _items.length + 1 + (_hasMore ? 1 : 0),
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        if (i == 0) {
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_items.length} ${_tabLabel(_doc).toLowerCase()} found',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Total document value'),
                            const SizedBox(height: 3),
                            Text(
                              inr.format(totalValue),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 18,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_doc != DocType.quotation)
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              const Text('Outstanding due'),
                              const SizedBox(height: 3),
                              Text(
                                inr.format(totalDue),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 18,
                                  color: AppColors.reports,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  if (_search.text.isNotEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text(
                        'Totals reflect the current search results.',
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 12,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        }
        if (i > _items.length) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: OutlinedButton.icon(
                onPressed: _loadingMore ? null : _loadMore,
                icon: _loadingMore
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.expand_more_rounded),
                label: Text(_loadingMore ? 'Loading…' : 'Load older documents'),
              ),
            ),
          );
        }
        final inv = _items[i - 1];
        final party = inv.partyName.isEmpty
            ? (_isSale ? 'Walk-in customer' : 'No supplier')
            : inv.partyName;
        final hasDue = inv.docType != DocType.quotation && inv.due > 0;
        return Card(
          child: ListTile(
            onTap: () => _open(inv),
            title: Text(
              inv.number,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            subtitle: Text(
              '$party  •  ${prettyDate(inv.invoiceDate)}'
              '  •  ${inv.isGst ? 'GST' : 'NON-GST'}',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      inr.format(inv.grandTotal),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    if (hasDue)
                      Text(
                        'Due ${inr.format(inv.due)}',
                        style: const TextStyle(
                          color: AppColors.reports,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
                PopupMenuButton<String>(
                  tooltip: 'Invoice actions',
                  onSelected: (action) {
                    if (action == 'edit') _edit(inv);
                    if (action == 'delete') _delete(inv);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'edit',
                      child: ListTile(
                        dense: true,
                        leading: Icon(Icons.edit_outlined),
                        title: Text('Edit'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: ListTile(
                        dense: true,
                        leading: Icon(Icons.delete_outline, color: Colors.red),
                        title: Text('Delete'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
