/// Account-independent setting for enabling or disabling live guide requests.
class EpgSettingsService {
  const EpgSettingsService({required this.writeEnabled});

  final void Function(bool enabled) writeEnabled;

  void setEnabled(bool enabled) => writeEnabled(enabled);
}
