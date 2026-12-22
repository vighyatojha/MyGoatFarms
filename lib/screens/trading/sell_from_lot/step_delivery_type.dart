import 'package:flutter/material.dart';

import '../../../app_theme.dart';
import '../../../models/sale_model.dart';

/// Sell From Lot, Step 1: how are the goats leaving? Tapping a card moves
/// to the next step.
class StepDeliveryType extends StatelessWidget {
  final String selected;
  final ValueChanged<String> onSelected;

  const StepDeliveryType({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  static const List<(String, String, String, IconData)> _options = [
    (
    Sale.deliveryTypeDeliverNow,
    'Deliver Now',
    'Handed over today',
    Icons.local_shipping_outlined,
    ),
    (
    Sale.deliveryTypeBooking,
    'Booking / Holding',
    'Reserved now, handed over later',
    Icons.bookmark_outline_rounded,
    ),
    (
    Sale.deliveryTypeWaitForDelivery,
    'Wait for Delivery',
    'Booked now at today\'s rate, weighed at pickup',
    Icons.schedule_outlined,
    ),
    (
    Sale.deliveryTypePalai,
    'Transfer to Palai',
    'Customer keeps boarding the goats here',
    Icons.holiday_village_outlined,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        Text(
          'How are these goats leaving?',
          style: AppTheme.heading(size: 14, color: AppColors.textDark),
        ),
        const SizedBox(height: 12),
        for (final (type, title, subtitle, icon) in _options)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: selected == type
                      ? AppColors.primaryGreen
                      : AppColors.divider,
                  width: selected == type ? 1.5 : 1,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                onTap: () => onSelected(type),
                leading: Icon(
                  icon,
                  color: selected == type
                      ? AppColors.primaryGreen
                      : AppColors.textGrey,
                ),
                title: Text(title, style: AppTheme.heading(size: 13)),
                subtitle: Text(subtitle, style: AppTheme.body(size: 11)),
                trailing: const Icon(Icons.chevron_right_rounded),
              ),
            ),
          ),
      ],
    );
  }
}