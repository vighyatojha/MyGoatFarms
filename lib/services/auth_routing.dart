import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../screens/complete_farm_setup_screen.dart';
import '../screens/farm_approval_pending_screen.dart';
import 'firestore_service.dart';

/// Sends a signed-in user to setup, approval or home.
Future<void> routeSignedInUser(
    BuildContext context,
    void Function(String) showMessage,
    ) async {
  final firestore = FirestoreService.instance;
  final user = FirebaseAuth.instance.currentUser;
  if (user != null) {
    await user.reload();
    final fresh = FirebaseAuth.instance.currentUser ?? user;

    final farm = await firestore
        .getFarmForUser(fresh.uid)
        .timeout(FirestoreService.timeout);
    if (!context.mounted) return;

    if (farm == null) {
      final err = firestore.lastFarmResolutionError ?? '';
      if (err.startsWith('getFarmByAuthUid:') ||
          err.startsWith('getPartnerByAuthUid:')) {
        // The lookup itself failed (network/rules) — don't treat it
        // as "no farm", or we could create a duplicate farm.
        await FirebaseAuth.instance.signOut();
        showMessage(
          'Could not check your account. Check your connection and try again.',
        );
        return;
      }
      // Account exists but its farm was never created (registration
      // was interrupted). Let the user finish setup.
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const CompleteFarmSetupScreen()),
            (route) => false,
      );
      return;
    }

    // Not approved by the admin yet (or rejected / blocked): the
    // approval screen is the ONLY place this user can go.
    if (farm.status == 'Pending' ||
        farm.status == 'Rejected' ||
        farm.status == 'Blocked') {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => FarmApprovalPendingScreen(
            farmId: farm.id,
            farmName: farm.farmName,
            ownerName: farm.ownerName,
          ),
        ),
            (route) => false,
      );
      return;
    }
  }

  Navigator.of(context).pushNamedAndRemoveUntil('/home', (route) => false);
}