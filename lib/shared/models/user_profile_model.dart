class UserProfile {
  const UserProfile({
    required this.id,
    required this.displayName,
    required this.email,
    this.avatarUrl,
    this.isLocalOnly = false,
  });

  final String id;
  final String displayName;
  final String email;
  final String? avatarUrl;
  final bool isLocalOnly;

  static const UserProfile guest = UserProfile(
    id: 'local-guest',
    displayName: 'Journal Author',
    email: 'Offline Notebook Mode',
    isLocalOnly: true,
  );

  UserProfile copyWith({
    String? id,
    String? displayName,
    String? email,
    String? avatarUrl,
    bool? isLocalOnly,
  }) {
    return UserProfile(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      email: email ?? this.email,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      isLocalOnly: isLocalOnly ?? this.isLocalOnly,
    );
  }
}
