enum PersistedAccountStatus { active, suspended, unknown }

class PersistedAccountInfo {
  const PersistedAccountInfo({
    required this.accountId,
    this.expireDate,
    this.accountStatus,
    this.accountBalance,
    this.tariffName,
    this.tariffPlan,
    this.defaultTimezone,
    this.profileJson,
    this.passHash,
    this.parentPasswordHash,
    this.passwordHash,
    this.settingsPasswordHash,
    this.accountPagePasswordHash,
    this.allowedStbTypesJson,
    this.allowedStbTypesForLocalRecordingJson,
    this.preferredStbType,
  });

  final String accountId;
  final String? expireDate;
  final PersistedAccountStatus? accountStatus;
  final String? accountBalance;
  final String? tariffName;
  final String? tariffPlan;
  final String? defaultTimezone;
  final String? profileJson;
  final String? passHash;
  final String? parentPasswordHash;
  final String? passwordHash;
  final String? settingsPasswordHash;
  final String? accountPagePasswordHash;
  final String? allowedStbTypesJson;
  final String? allowedStbTypesForLocalRecordingJson;
  final String? preferredStbType;
}

class AccountInfoRepository {
  AccountInfoRepository();

  final Map<String, PersistedAccountInfo> _records = {};

  void save(PersistedAccountInfo? info) {
    if (info == null || info.accountId.trim().isEmpty) return;
    _records[info.accountId] = info;
  }

  PersistedAccountInfo? getByAccountId(String? accountId) {
    if (accountId == null || accountId.trim().isEmpty) return null;
    return _records[accountId];
  }
}
