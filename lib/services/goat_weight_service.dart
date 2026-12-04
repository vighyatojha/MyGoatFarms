import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/palai_models.dart';

/// Keeps a Customer-Palai goat's live `currentWeight` in step with the
/// weights recorded on Photos & Growth, and exposes a live stream of the
/// goat document so the profile header updates the moment it changes.
///
/// Path: farms/{farmId}/palaiCustomers/{customerId}/goats/{goatId}
/// (the same path FirestoreService._goats uses).
class GoatWeightService {
  GoatWeightService._();

  static final GoatWeightService instance = GoatWeightService._();

  static const Duration _timeout = Duration(seconds: 15);

  DocumentReference<Map<String, dynamic>> _goatRef(
      String farmId,
      String customerId,
      String goatId,
      ) =>
      FirebaseFirestore.instance
          .collection('farms')
          .doc(farmId)
          .collection('palaiCustomers')
          .doc(customerId)
          .collection('goats')
          .doc(goatId);

  /// Live copy of the goat document (null if it no longer exists).
  Stream<PalaiGoat?> goatStream(
      String farmId,
      String customerId,
      String goatId,
      ) {
    return _goatRef(farmId, customerId, goatId)
        .snapshots()
        .map((doc) => doc.exists ? PalaiGoat.fromDoc(doc) : null);
  }

  /// Writes [weightKg] as the goat's current weight. Call right after a
  /// photo with a weight has been saved — it is the newest weigh-in.
  Future<void> setCurrentWeight(
      String farmId,
      String customerId,
      String goatId,
      double weightKg,
      ) {
    return _goatRef(farmId, customerId, goatId)
        .update({'currentWeight': weightKg}).timeout(_timeout);
  }

  /// Recomputes the current weight after a photo was deleted.
  ///
  /// [photos] are the photos that REMAIN. The newest weigh-in wins between
  /// the latest remaining photo weight and the latest Health record weight;
  /// if neither exists the goat falls back to its arrival weight.
  Future<void> refreshCurrentWeight(
      String farmId,
      String customerId,
      String goatId, {
        required List<MonthlyPhoto> photos,
        required double arrivalWeight,
      }) async {
    DateTime? bestDate;
    double? bestWeight;

    for (final p in photos) {
      final w = p.weightKg;
      if (w == null) continue;
      if (bestDate == null || p.capturedAt.isAfter(bestDate)) {
        bestDate = p.capturedAt;
        bestWeight = w;
      }
    }

    final healthSnap = await _goatRef(farmId, customerId, goatId)
        .collection('healthRecords')
        .orderBy('recordedAt', descending: true)
        .limit(1)
        .get()
        .timeout(_timeout);

    if (healthSnap.docs.isNotEmpty) {
      final h = HealthRecordEntry.fromDoc(healthSnap.docs.first);
      if (bestDate == null || h.recordedAt.isAfter(bestDate)) {
        bestDate = h.recordedAt;
        bestWeight = h.weight;
      }
    }

    await _goatRef(farmId, customerId, goatId)
        .update({'currentWeight': bestWeight ?? arrivalWeight}).timeout(_timeout);
  }
}