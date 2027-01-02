/// PROD-212: whether an upload's "Export TXT", "Withdraw" and "Delete" ask for a code, and whose: the signed-in user's
/// own ([mine]), else that of the HQ user whose number ends in [ending]. The server decides; this only says whom to ask.
class BatchLock {
  final bool on;
  final bool mine;
  final String ending;

  const BatchLock({required this.on, required this.mine, required this.ending});

  factory BatchLock.fromJson(Map<String, dynamic> json) => BatchLock(
        on: json['on'] == true,
        mine: json['mine'] == true,
        ending: json['ending']?.toString() ?? '',
      );
}
