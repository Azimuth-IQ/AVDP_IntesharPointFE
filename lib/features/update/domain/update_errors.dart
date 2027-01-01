/// Thrown when the OS "install unknown apps" permission is not granted. The
/// caller routes the user to the system setting, then they retry the update.
class InstallPermissionDenied implements Exception {
  const InstallPermissionDenied();
  @override
  String toString() => 'Install permission not granted';
}

/// PROD-143 §3c: the phone refused to save the update, in its shared folder and in the app's own. [reason] is in the
/// phone's own words.
class UpdateNotSaved implements Exception {
  final String reason;
  const UpdateNotSaved(this.reason);
  @override
  String toString() => 'The phone did not let the app save the update: $reason';
}
