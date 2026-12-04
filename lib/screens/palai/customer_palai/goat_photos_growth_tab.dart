import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app_theme.dart';
import '../../../models/palai_models.dart';
import '../../../services/firestore_service.dart';
import '../../../services/goat_weight_service.dart';
import '../../../services/image_service.dart';

class _TimelineEntry {
  final DateTime date;
  final Uint8List bytes;
  final String label;
  final double? weight;
  final bool deletable;
  final String? photoId;

  /// Weight gain vs. the chronologically previous entry. Computed once
  /// while the list is still in ascending (oldest-first) order, then
  /// carried along when the list is reversed for display — so display
  /// order can be flipped without breaking the gain math.
  final double? gain;

  const _TimelineEntry({
    required this.date,
    required this.bytes,
    required this.label,
    required this.weight,
    this.deletable = false,
    this.photoId,
    this.gain,
  });

  _TimelineEntry withGain(double? gain) => _TimelineEntry(
    date: date,
    bytes: bytes,
    label: label,
    weight: weight,
    deletable: deletable,
    photoId: photoId,
    gain: gain,
  );
}

/// Photos & Growth tab — a real visual timeline: arrival photo, every
/// monthly photo captured since, and (if checked out) the check-out
/// photo, each paired with that entry's weight and its gain over the
/// previous entry.
class GoatPhotosGrowthTab extends StatefulWidget {
  final String farmId;
  final String customerId;
  final PalaiGoat goat;

  const GoatPhotosGrowthTab({
    super.key,
    required this.farmId,
    required this.customerId,
    required this.goat,
  });

  @override
  State<GoatPhotosGrowthTab> createState() => _GoatPhotosGrowthTabState();
}

class _GoatPhotosGrowthTabState extends State<GoatPhotosGrowthTab> {
  late Stream<List<MonthlyPhoto>> _stream;

  /// Latest photos seen by the stream; used to recompute the goat's
  /// current weight after a delete.
  List<MonthlyPhoto> _latestPhotos = const [];

  @override
  void initState() {
    super.initState();
    _stream = FirestoreService.instance.monthlyPhotosStream(
      widget.farmId,
      widget.customerId,
      widget.goat.id,
    );
  }

  Future<void> _openPhotoViewer(_TimelineEntry entry) async {
    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.black,
        pageBuilder: (_, __, ___) => _PhotoZoomView(
          bytes: entry.bytes,
          title: entry.label,
          subtitle: DateFormat('d MMM yyyy').format(entry.date),
        ),
      ),
    );
  }

  Future<void> _addPhoto() async {
    final weightController = TextEditingController(
      text: (widget.goat.currentWeight ?? widget.goat.weightAtCheckIn).toStringAsFixed(1),
    );

    try {
      final picked = await ImageService.instance.pickFromCamera(
        maxStoredBytes: 300 * 1024,
        maxDimension: 720,
      );
      if (picked == null || !mounted) return;

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Add this photo'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.memory(picked.bytes, height: 140, fit: BoxFit.cover),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: weightController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Weight (kg)', isDense: true, border: OutlineInputBorder()),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Save')),
          ],
        ),
      );

      if (confirmed != true || !mounted) return;

      final now = DateTime.now();
      final enteredWeight = double.tryParse(weightController.text.trim());
      await FirestoreService.instance.addMonthlyPhoto(
        widget.farmId,
        widget.customerId,
        widget.goat.id,
        MonthlyPhoto(
          id: '',
          month: DateTime(now.year, now.month),
          image: picked.bytes,
          imageContentType: picked.contentType,
          weightKg: enteredWeight,
          capturedAt: now,
        ),
      );

      // The new weigh-in is the newest one, so it becomes the goat's
      // current weight (header, Overview, Progress and reports read it).
      if (enteredWeight != null && !widget.goat.isCheckedOut) {
        await GoatWeightService.instance.setCurrentWeight(
          widget.farmId,
          widget.customerId,
          widget.goat.id,
          enteredWeight,
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not add photo: $e')),
      );
    }
  }

  Future<void> _deletePhoto(String photoId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this photo?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text('Delete', style: TextStyle(color: AppColors.error))),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await FirestoreService.instance.deleteMonthlyPhoto(
        widget.farmId,
        widget.customerId,
        widget.goat.id,
        photoId,
      );

      // Current weight must not keep pointing at the deleted entry.
      if (!widget.goat.isCheckedOut) {
        await GoatWeightService.instance.refreshCurrentWeight(
          widget.farmId,
          widget.customerId,
          widget.goat.id,
          photos: _latestPhotos.where((p) => p.id != photoId).toList(),
          arrivalWeight: widget.goat.weightAtCheckIn,
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete photo: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<MonthlyPhoto>>(
      stream: _stream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator(color: AppColors.primaryGreen));
        }

        final photos = (snapshot.data ?? []).toList()
          ..sort((a, b) => a.capturedAt.compareTo(b.capturedAt));

        _latestPhotos = photos;

        final goat = widget.goat;

        // Built oldest-first so each entry's gain can be computed against
        // the entry immediately before it chronologically.
        final chronological = <_TimelineEntry>[
          _TimelineEntry(
            date: goat.farmArrivalDate ?? goat.checkInDate,
            bytes: goat.beforeImage ?? Uint8List(0),
            label: 'Arrival',
            weight: goat.weightAtCheckIn,
          ),
          for (final photo in photos)
            _TimelineEntry(
              date: photo.capturedAt,
              bytes: photo.image,
              label: DateFormat('MMMM yyyy').format(photo.month),
              weight: photo.weightKg,
              deletable: true,
              photoId: photo.id,
            ),
          if (goat.isCheckedOut && goat.afterImage != null)
            _TimelineEntry(
              date: goat.checkOutDate ?? DateTime.now(),
              bytes: goat.afterImage!,
              label: 'Check-Out',
              weight: goat.currentWeight,
            ),
        ];

        for (int i = 0; i < chronological.length; i++) {
          final entry = chronological[i];
          final previousWeight = i > 0 ? chronological[i - 1].weight : null;
          final gain = (entry.weight != null && previousWeight != null)
              ? entry.weight! - previousWeight
              : null;
          chronological[i] = entry.withGain(gain);
        }

        // Newest first for display: most recent month at the top, Arrival
        // at the bottom. Gains stay correct since they were computed above
        // while the list was still in chronological order.
        final entries = chronological.reversed.toList();

        return ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 90),
          children: [
            Row(
              children: [
                Expanded(child: Text('Photos & Growth', style: AppTheme.heading(size: 13))),
                OutlinedButton.icon(
                  onPressed: _addPhoto,
                  icon: const Icon(Icons.add_a_photo_outlined, size: 15),
                  label: const Text('Add Photo'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    side: const BorderSide(color: AppColors.primaryGreen),
                    foregroundColor: AppColors.primaryGreen,
                    textStyle: AppTheme.body(size: 11.5),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (final entry in entries) _timelineCard(entry),
          ],
        );
      },
    );
  }

  Widget _timelineCard(_TimelineEntry entry) {
    final gain = entry.gain;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: AppTheme.card(radius: 14),
      padding: const EdgeInsets.all(10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: entry.bytes.isNotEmpty ? () => _openPhotoViewer(entry) : null,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: entry.bytes.isNotEmpty
                  ? Image.memory(entry.bytes, width: 84, height: 84, fit: BoxFit.cover)
                  : Container(
                width: 84,
                height: 84,
                color: AppColors.lightGreen,
                child: const Icon(Icons.image_not_supported_outlined, color: AppColors.textMuted),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(entry.label, style: AppTheme.heading(size: 13))),
                    if (entry.deletable && entry.photoId != null)
                      GestureDetector(
                        onTap: () => _deletePhoto(entry.photoId!),
                        child: Icon(Icons.delete_outline, size: 17, color: AppColors.textMuted.withValues(alpha: 0.7)),
                      ),
                  ],
                ),
                Text(DateFormat('d MMM yyyy').format(entry.date), style: AppTheme.body(size: 11, color: AppColors.textMuted)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      entry.weight != null ? '${entry.weight!.toStringAsFixed(1)} kg' : 'No weight recorded',
                      style: AppTheme.heading(size: 12.5),
                    ),
                    if (gain != null) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: (gain >= 0 ? AppColors.success : AppColors.error).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${gain >= 0 ? '+' : ''}${gain.toStringAsFixed(1)} kg',
                          style: AppTheme.body(size: 10.5, color: gain >= 0 ? AppColors.success : AppColors.error, weight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Full-screen photo viewer with pinch-to-zoom and double-tap-to-zoom,
/// opened when a Photos & Growth timeline entry is tapped. Dark
/// backdrop, tap-outside-the-image or the close button to dismiss.
class _PhotoZoomView extends StatefulWidget {
  final Uint8List bytes;
  final String title;
  final String subtitle;

  const _PhotoZoomView({
    required this.bytes,
    required this.title,
    required this.subtitle,
  });

  @override
  State<_PhotoZoomView> createState() => _PhotoZoomViewState();
}

class _PhotoZoomViewState extends State<_PhotoZoomView> {
  final TransformationController _transformationController = TransformationController();
  TapDownDetails? _doubleTapDetails;

  @override
  void dispose() {
    _transformationController.dispose();
    super.dispose();
  }

  void _handleDoubleTap() {
    final position = _doubleTapDetails?.localPosition;
    if (position == null) return;

    if (_transformationController.value != Matrix4.identity()) {
      _transformationController.value = Matrix4.identity();
    } else {
      _transformationController.value = Matrix4.identity()
        ..translate(-position.dx * 1.5, -position.dy * 1.5)
        ..scale(2.5);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                onDoubleTapDown: (details) => _doubleTapDetails = details,
                onDoubleTap: _handleDoubleTap,
                child: InteractiveViewer(
                  transformationController: _transformationController,
                  minScale: 1,
                  maxScale: 5,
                  child: Center(
                    child: Image.memory(widget.bytes, fit: BoxFit.contain),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 6,
              left: 6,
              right: 6,
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white, size: 26),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          widget.title,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14),
                        ),
                        Text(
                          widget.subtitle,
                          style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 42),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}