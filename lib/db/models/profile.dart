/// The user's profile, shared by every Super app (`public.profiles`).
class Profile {
  final String id;
  final String? username;
  final String? displayName;
  final String? avatarUrl;

  const Profile({required this.id, this.username, this.displayName, this.avatarUrl});

  factory Profile.fromJson(Map<String, dynamic> json) => Profile(
    id: json['id'] as String,
    username: json['username'] as String?,
    displayName: json['display_name'] as String?,
    avatarUrl: json['avatar_url'] as String?,
  );

  /// The name to show: display name, then username, then the part of the email before the "@".
  String nameOr(String? email) {
    if (displayName?.trim().isNotEmpty ?? false) return displayName!.trim();
    if (username?.isNotEmpty ?? false) return username!;
    return fallbackName(email);
  }

  static String fallbackName(String? email) {
    final local = email?.split('@').first ?? '';
    return local.isEmpty ? 'You' : local;
  }

  /// Up to two initials for avatar placeholders ("Alice Builder" → "AB").
  static String initials(String name) {
    final words = name.trim().split(RegExp(r'[\s._-]+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '?';
    final letters = words.length == 1 ? words.first[0] : '${words.first[0]}${words.last[0]}';
    return letters.toUpperCase();
  }
}

/// Usernames: 3–30 lowercase letters, digits, "_" or "." (enforced by the database too).
final usernamePattern = RegExp(r'^[a-z0-9_.]{3,30}$');

/// Returns an error message for an invalid [username], or null if it's fine (empty means "no username").
String? validateUsername(String username) {
  if (username.isEmpty) return null;
  if (username.length < 3 || username.length > 30) return 'Use 3–30 characters.';
  if (!usernamePattern.hasMatch(username)) return 'Only lowercase letters, numbers, "_" and ".".';
  return null;
}
