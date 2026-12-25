import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../app_theme.dart';
import '../../../models/partner_permission_keys.dart';
import '../../../models/trading_purchase_model.dart';
import '../../../services/firestore_service.dart';
import '../../../services/partner_access_service.dart';

/// Weighings of a lot over time. They are a record of growth only: the
/// purchase weight, rate and cost of the lot are never changed.
class LotWeightCard extends StatefulWidget {
  const LotWeightCard({super.key, required this.farmId, required this.lot});

  final String farmId;
  final TradingPurchase lot;

  @override
  State<LotWeightCard> createState() => _LotWeightCardState();
}

class _LotWeightCardState extends State<LotWeightCard> {
  late final DocumentReference<Map<String, dynamic>> _ref = FirebaseFirestore
      .instance
      .collection('farms')
      .doc(widget.farmId)
      .collection('tradingPurchases')
      .doc(widget.lot.id);

  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _stream =
  _ref.snapshots();

  bool _saving = false;

  static String _kg(double v) => '${v.toStringAsFixed(1)} kg';

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _write(Object value) async {
    setState(() => _saving = true);
    try {
      await _ref
          .update({'weightHistory': value})
          .timeout(FirestoreService.timeout);
    } catch (e) {
      _message(FirestoreService.instance.describeError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _add() async {
    final lot = widget.lot;
    final formKey = GlobalKey<FormState>();
    var goats = '${lot.remainingQty}';
    var weight = '';

    final entry = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Update lot weight', style: AppTheme.heading(size: 16)),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: goats,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(labelText: 'Goats weighed'),
                onChanged: (v) => goats = v,
                validator: (v) {
                  final n = int.tryParse(v ?? '') ?? 0;
                  return n < 1 || n > lot.remainingQty
                      ? 'Enter 1 to ${lot.remainingQty}'
                      : null;
                },
              ),
              TextFormField(
                autofocus: true,
                keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(
                      RegExp(r'^\d*\.?\d{0,2}')),
                ],
                decoration: const InputDecoration(
                  labelText: 'Total weight of these goats',
                  suffixText: 'kg',
                ),
                onChanged: (v) => weight = v,
                validator: (v) {
                  final total = double.tryParse(v ?? '') ?? 0;
                  final n = int.tryParse(goats) ?? 0;
                  if (total <= 0) return 'Enter the weight';
                  if (n > 0 && (total / n < 2 || total / n > 200)) {
                    return 'That is ${_kg(total / n)} per goat. Check it.';
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.of(dialogContext).pop(<String, dynamic>{
                'goats': int.parse(goats),
                'totalWeight': double.parse(weight),
                'date': Timestamp.now(),
              });
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (entry != null && mounted) {
      await _write(FieldValue.arrayUnion([entry]));
    }
  }

  Future<void> _removeLast(List<dynamic> raw) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove the last weighing?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (sure == true && mounted) {
      await _write(FieldValue.arrayRemove([raw.last]));
    }
  }

  @override
  Widget build(BuildContext context) {
    final lot = widget.lot;
    final canEdit = PartnerAccessService.instance
        .allows(PartnerPermissionKeys.tradingManageStock);
    final purchaseAverage = lot.totalGoats > 0
        ? lot.totalWeightAtPurchase / lot.totalGoats
        : 0.0;

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: (context, snapshot) {
        final raw =
            (snapshot.data?.data()?['weightHistory'] as List?) ?? const [];

        final rows = <Widget>[];
        var previous = purchaseAverage;

        for (final item in raw) {
          final entry = item as Map;
          final goats = (entry['goats'] as num).toInt();
          final total = (entry['totalWeight'] as num).toDouble();
          final average = total / goats;
          final change = average - previous;
          previous = average;

          final date = (entry['date'] as Timestamp).toDate();

          rows.insert(
            0,
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${_kg(total)} · $goats goats',
                style: AppTheme.heading(size: 13),
              ),
              subtitle: Text(
                '${DateFormat('d MMM yyyy').format(date)} · '
                    '${_kg(average)} per goat',
                style: AppTheme.body(size: 11),
              ),
              trailing: Text(
                '${change >= 0 ? '+' : ''}${_kg(change)}',
                style: AppTheme.heading(
                  size: 12,
                  color: change >= 0 ? AppColors.success : AppColors.error,
                ),
              ),
            ),
          );
        }

        return Container(
          padding: const EdgeInsets.all(14),
          decoration: AppTheme.card(radius: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Lot weight', style: AppTheme.heading(size: 14)),
              const SizedBox(height: 4),
              Text(
                'At purchase: ${_kg(lot.totalWeightAtPurchase)} · '
                    '${_kg(purchaseAverage)} per goat',
                style: AppTheme.body(size: 12),
              ),
              if (snapshot.hasError)
                Text(
                  FirestoreService.instance.describeError(snapshot.error!),
                  style: AppTheme.body(size: 12, color: AppColors.error),
                ),
              ...rows,
              if (canEdit)
                Row(
                  children: [
                    TextButton.icon(
                      onPressed:
                      _saving || lot.remainingQty <= 0 ? null : _add,
                      icon: const Icon(Icons.monitor_weight_outlined, size: 18),
                      label: const Text('Update weight'),
                    ),
                    const Spacer(),
                    if (raw.isNotEmpty)
                      TextButton(
                        onPressed: _saving ? null : () => _removeLast(raw),
                        child: const Text('Remove last'),
                      ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}