import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Returns false if the user closed the account picker.
Future<bool> signInWithGoogle() async {
  final google = GoogleSignIn();
  await google.signOut(); // always show the account picker
  final account = await google.signIn();
  if (account == null) return false;
  final auth = await account.authentication;
  await FirebaseAuth.instance.signInWithCredential(
    GoogleAuthProvider.credential(
      idToken: auth.idToken,
      accessToken: auth.accessToken,
    ),
  );
  return true;
}

/// Turns a Google sign-in error into a message the farm owner can act on.
String googleErrorMessage(Object error) {
  final text = error.toString();
  if (text.contains('network')) {
    return 'No internet connection. Please try again.';
  }
  // Release builds rename ApiException, so match the status code itself.
  if (RegExp(r': 10\b').hasMatch(text)) {
    return 'Google sign-in is not set up for this app build yet.';
  }
  if (text.contains('user-disabled')) return 'This account has been disabled.';
  return 'Google sign-in failed. Please try again.';
}