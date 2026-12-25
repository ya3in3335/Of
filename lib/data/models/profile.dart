/// Where an account stands at the door. Accounts an administrator creates
/// start approved; someone who signs up with their own email starts pending
/// and sees nothing at all until an administrator reviews them.
enum ApprovalStatus {
  pending,
  approved,
  rejected;

  static ApprovalStatus parse(String? value) => switch (value) {
    'pending' => pending,
    'rejected' => rejected,
    _ => approved,
  };
}

enum UserRole {
  admin,
  employee;

  static UserRole parse(String? value) => value == 'admin' ? admin : employee;
}

class Profile {
  const Profile({
    required this.id,
    required this.fullName,
    required this.username,
    required this.role,
    required this.isActive,
    this.approvalStatus = ApprovalStatus.approved,
    this.phone,
    required this.createdAt,
    this.lastLoginAt,
  });

  final String id;
  final String fullName;
  final String username;
  final UserRole role;
  final bool isActive;
  final ApprovalStatus approvalStatus;
  final String? phone;
  final DateTime createdAt;
  final DateTime? lastLoginAt;

  bool get isAdmin => role == UserRole.admin;

  /// Waiting for an administrator to approve or refuse the sign-up.
  bool get isPending => approvalStatus == ApprovalStatus.pending;

  String get initials {
    final letters = initialLetters(fullName);
    if (letters.isEmpty) return '?';
    return (letters.first + (letters.length > 1 ? letters.last : '')).toUpperCase();
  }

  factory Profile.fromJson(Map<String, dynamic> json) => Profile(
    id: json['id'] as String,
    fullName: json['full_name'] as String,
    username: json['username'] as String,
    role: UserRole.parse(json['role'] as String?),
    isActive: json['is_active'] as bool? ?? false,
    approvalStatus: ApprovalStatus.parse(json['approval_status'] as String?),
    phone: json['phone'] as String?,
    createdAt: DateTime.parse(json['created_at'] as String),
    lastLoginAt: json['last_login_at'] == null ? null : DateTime.parse(json['last_login_at'] as String),
  );
}

/// What someone waiting at the door is allowed to know about themselves.
/// Deliberately thin: no directory data, no other people.
class AccountStatus {
  const AccountStatus({
    required this.approvalStatus,
    required this.isActive,
    required this.fullName,
    required this.username,
    required this.role,
    required this.createdAt,
    this.adminContactEmail,
  });

  final ApprovalStatus approvalStatus;
  final bool isActive;
  final String fullName;
  final String username;
  final UserRole role;
  final DateTime createdAt;

  /// Who to ask about the wait, when an administrator filled it in.
  final String? adminContactEmail;

  bool get isPending => approvalStatus == ApprovalStatus.pending;
  bool get isRejected => approvalStatus == ApprovalStatus.rejected;

  /// Approved and switched on: the app can let this person in.
  bool get canEnter => approvalStatus == ApprovalStatus.approved && isActive;

  factory AccountStatus.fromJson(Map<String, dynamic> json) => AccountStatus(
    approvalStatus: ApprovalStatus.parse(json['approval_status'] as String?),
    isActive: json['is_active'] as bool? ?? false,
    fullName: json['full_name'] as String? ?? '',
    username: json['username'] as String? ?? '',
    role: UserRole.parse(json['role'] as String?),
    createdAt: json['created_at'] == null
        ? DateTime.now().toUtc()
        : DateTime.parse(json['created_at'] as String),
    adminContactEmail: json['admin_contact_email'] as String?,
  );
}

final _letter = RegExp(r'\p{L}', unicode: true);

/// First letter of each word that contains a letter, so "(démo)", "&" or
/// numbers never end up in an avatar.
List<String> initialLetters(String text) => [
  for (final word in text.trim().split(RegExp(r'\s+')))
    if (_letter.firstMatch(word) case final m?) m.group(0)!,
];
