import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../api/uiptv_api_client.dart';
import '../widgets/desktop_window_dialog.dart';

class DesktopAccountEditor extends StatefulWidget {
  const DesktopAccountEditor({
    super.key,
    required this.api,
    required this.translations,
    required this.onSaved,
    required this.onCancel,
    this.accountId,
    this.onAccountDeleted,
  });

  final UiptvApiClient api;
  final Map<String, String> translations;
  final ValueChanged<Map<String, dynamic>> onSaved;
  final VoidCallback onCancel;
  final String? accountId;
  final VoidCallback? onAccountDeleted;

  @override
  State<DesktopAccountEditor> createState() => _DesktopAccountEditorState();
}

class _DesktopAccountEditorState extends State<DesktopAccountEditor> {
  static const _accountTypes = [
    'STALKER_PORTAL',
    'XTREME_API',
    'M3U8_URL',
    'M3U8_LOCAL',
  ];

  final _formKey = GlobalKey<FormState>();
  final _controllers = <String, TextEditingController>{
    for (final field in [
      'accountName',
      'username',
      'password',
      'url',
      'macAddress',
      'macAddressList',
      'serialNumber',
      'deviceId1',
      'deviceId2',
      'signature',
      'epg',
      'm3u8Path',
      'httpMethod',
      'timezone',
    ])
      field: TextEditingController(),
  };

  bool _loading = false;
  bool _saving = false;
  bool _clearingCache = false;
  bool _verifyingMacs = false;
  bool _stopMacVerification = false;
  bool _pinToTop = false;
  bool _cacheEnabled = true;
  bool _resolveRedirects = false;
  bool _webPlaybackProxy = false;
  bool _parentalLock = true;
  String _type = 'STALKER_PORTAL';
  List<Map<String, dynamic>>? _xtremeCredentials;
  String? _selectedMacAddress;
  String? _loadError;

  bool get _isCreating => widget.accountId == null;

  @override
  void initState() {
    super.initState();
    _controllers['httpMethod']!.text = 'GET';
    _controllers['timezone']!.text = 'Europe/London';
    if (!_isCreating) {
      _loadAccount();
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String _tr(String key, String fallback) =>
      widget.translations[key] ?? fallback;

  Future<void> _loadAccount() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final account = await widget.api.accountDetails(widget.accountId!);
      if (!mounted) return;
      for (final entry in _controllers.entries) {
        entry.value.text = account[entry.key] as String? ?? '';
      }
      setState(() {
        _type = _accountTypes.contains(account['type'])
            ? account['type'] as String
            : 'STALKER_PORTAL';
        _xtremeCredentials = (account['xtremeCredentials'] as List? ?? const [])
            .whereType<Map>()
            .map((entry) => Map<String, dynamic>.from(entry))
            .toList();
        if (_xtremeCredentials!.isEmpty) _xtremeCredentials = null;
        _selectedMacAddress = account['macAddress'] as String?;
        _pinToTop = account['pinToTop'] as bool? ?? false;
        _cacheEnabled = account['cacheEnabled'] as bool? ?? true;
        _resolveRedirects =
            account['resolveChainAndDeepRedirects'] as bool? ?? false;
        _webPlaybackProxy = account['webPlaybackProxy'] as bool? ?? false;
        _parentalLock = account['parentalLock'] as bool? ?? true;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error.toString();
        _loading = false;
      });
    }
  }

  Widget _field(
    String key,
    String label, {
    bool required = false,
    bool obscure = false,
    int maxLines = 1,
    ValueChanged<String>? onChanged,
    Widget? suffixIcon,
  }) {
    return TextFormField(
      style: Theme.of(context).textTheme.bodyMedium,
      key: ValueKey('account-$key'),
      controller: _controllers[key],
      onChanged: onChanged,
      obscureText: obscure,
      maxLines: maxLines,
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: suffixIcon,
        alignLabelWithHint: maxLines > 1,
      ),
      validator: required
          ? (value) => value == null || value.trim().isEmpty
                ? _tr('autoInputCannotBeEmpty', 'This field is required')
                : null
          : null,
    );
  }

  List<Widget> _accountFields() {
    final fields = <Widget>[
      _field(
        'accountName',
        _tr('manageAccountNameMustBeUniquePrompt', 'Account name'),
        required: true,
      ),
    ];
    switch (_type) {
      case 'STALKER_PORTAL':
        fields.addAll([
          _field('url', _tr('manageUrlPrompt', 'Portal URL'), required: true),
          _field('username', _tr('manageUserNamePrompt', 'Username')),
          _field(
            'password',
            _tr('managePasswordPrompt', 'Password'),
            obscure: true,
          ),
          _macAddressSelector(),
          _field(
            'macAddressList',
            _tr('manageMacAddressListPrompt', 'MAC address list'),
            maxLines: 5,
            onChanged: (_) => setState(() {}),
          ),
          _field(
            'serialNumber',
            _tr('manageSerialNumberPrompt', 'Serial Number (SN)'),
          ),
          _field('deviceId1', _tr('manageDeviceId1Prompt', 'Device ID 1')),
          _field('deviceId2', _tr('manageDeviceId2Prompt', 'Device ID 2')),
          _field('signature', _tr('manageSignaturePrompt', 'Signature')),
          _field('epg', _tr('manageEpgPrompt', 'EPG source')),
        ]);
        break;
      case 'XTREME_API':
        fields.addAll([
          _field('url', _tr('manageUrlPrompt', 'Server URL'), required: true),
          OutlinedButton(
            onPressed: _saving ? null : _manageXtremeCredentials,
            child: Text(_tr('mobileAccountCredentialsLabel', 'Credentials')),
          ),
          _field('epg', _tr('manageEpgPrompt', 'EPG source')),
        ]);
        break;
      case 'M3U8_URL':
        fields.addAll([
          _field(
            'm3u8Path',
            _tr('manageM3u8FilePathUrlPrompt', 'Playlist URL'),
            required: true,
          ),
          _field('epg', _tr('manageEpgPrompt', 'EPG source')),
        ]);
        break;
      case 'M3U8_LOCAL':
        fields.add(
          _field(
            'm3u8Path',
            _tr('manageM3u8FilePathUrlPrompt', 'Playlist file path'),
            required: true,
            suffixIcon: IconButton(
              tooltip: _tr('autoBrowse', 'Browse...'),
              icon: const Icon(Icons.folder_open),
              onPressed: _browsePlaylist,
            ),
          ),
        );
        fields.add(_field('epg', _tr('manageEpgPrompt', 'EPG source')));
        break;
    }
    fields.addAll([
      _field('httpMethod', _tr('manageHttpMethodPrompt', 'HTTP method')),
      _field('timezone', _tr('manageTimezonePrompt', 'Timezone')),
    ]);
    return fields;
  }

  Future<void> _manageXtremeCredentials() async {
    final current =
        _xtremeCredentials ??
        ([
          if (_controllers['username']!.text.isNotEmpty)
            {
              'username': _controllers['username']!.text,
              'password': _controllers['password']!.text,
              'default': true,
            },
        ]);
    final entries = await showDialog<List<Map<String, dynamic>>>(
      context: context,
      builder: (context) => _XtremeCredentialsDialog(initial: current, tr: _tr),
    );
    if (!mounted || entries == null) return;
    final primary = entries.firstWhere((entry) => entry['default'] == true);
    setState(() {
      _xtremeCredentials = entries;
      _controllers['username']!.text = primary['username'] as String;
      _controllers['password']!.text = primary['password'] as String;
    });
  }

  Future<void> _browsePlaylist() async {
    try {
      final file = await openFile();
      if (mounted && file != null && _type == 'M3U8_LOCAL') {
        _controllers['m3u8Path']!.text = file.path;
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Map<String, dynamic> _accountPayload() {
    final addresses = _macAddresses();
    final selectedAddress =
        _selectedMacAddress != null &&
            addresses.any(
              (address) =>
                  address.toLowerCase() == _selectedMacAddress!.toLowerCase(),
            )
        ? _selectedMacAddress
        : addresses.isEmpty
        ? null
        : addresses.first;
    return {
      if (_type == 'XTREME_API' && _xtremeCredentials != null)
        'xtremeCredentials': _xtremeCredentials,
      for (final entry in _controllers.entries) entry.key: entry.value.text,
      'macAddress': _type == 'STALKER_PORTAL'
          ? selectedAddress ?? ''
          : _controllers['macAddress']!.text,
      'type': _type,
      'pinToTop': _pinToTop,
      'cacheEnabled': _cacheEnabled,
      'resolveChainAndDeepRedirects': _resolveRedirects,
      'webPlaybackProxy': _webPlaybackProxy,
      'parentalLock': _parentalLock,
    };
  }

  List<String> _macAddresses() {
    final values = _controllers['macAddressList']!.text
        .split(',')
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toList();
    final seen = <String>{};
    final unique = values
        .where((value) => seen.add(value.toLowerCase()))
        .toList();
    final selected = _selectedMacAddress?.trim() ?? '';
    if (selected.isNotEmpty &&
        !unique.any((value) => value.toLowerCase() == selected.toLowerCase())) {
      unique.insert(0, selected);
    }
    return unique;
  }

  Widget _macAddressSelector() {
    final addresses = _macAddresses();
    final selected = addresses.contains(_selectedMacAddress)
        ? _selectedMacAddress
        : addresses.isEmpty
        ? null
        : addresses.first;
    return Row(
      children: [
        Expanded(
          child: DropdownButtonFormField<String>(
            isExpanded: true,
            style: Theme.of(context).textTheme.bodyMedium,
            key: ValueKey(
              'mac-address-${selected ?? 'none'}-${addresses.length}',
            ),
            initialValue: selected,
            decoration: InputDecoration(
              labelText: _tr(
                'managePrimaryMacAddressHint',
                'Primary MAC address',
              ),
            ),
            items: addresses
                .map(
                  (address) => DropdownMenuItem(
                    value: address,
                    child: Text(address, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: _saving
                ? null
                : (address) => setState(() {
                    _selectedMacAddress = address;
                    _controllers['macAddress']!.text = address ?? '';
                  }),
          ),
        ),
        const SizedBox(width: 4),
        OutlinedButton(
          onPressed: _saving ? null : _manageMacAddresses,
          child: Text(_tr('autoManage', 'Manage')),
        ),
        if (!_isCreating && _type == 'STALKER_PORTAL') ...[
          const SizedBox(width: 4),
          OutlinedButton(
            key: const ValueKey('verify-mac-addresses'),
            onPressed: _verifyingMacs ? null : _verifyMacAddresses,
            child: Text(_tr('autoVerify', 'Verify')),
          ),
        ],
      ],
    );
  }

  Future<void> _verifyMacAddresses() async {
    if (_isCreating || _type != 'STALKER_PORTAL') return;
    final addresses = _macAddresses();
    if (addresses.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _tr('autoNoMACAddressesToVerify', 'No MAC addresses to verify'),
          ),
        ),
      );
      return;
    }

    final results = <Map<String, dynamic>>[];
    String? currentAddress;
    String? failure;
    var started = false;
    var verificationFinished = false;
    setState(() {
      _verifyingMacs = true;
      _stopMacVerification = false;
    });
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) {
            if (!started) {
              started = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                _runMacVerification(
                  addresses,
                  (address) {
                    if (!dialogContext.mounted) return;
                    setDialogState(() {
                      currentAddress = address;
                      if (address == null) verificationFinished = true;
                    });
                  },
                  (result) {
                    if (dialogContext.mounted) {
                      setDialogState(() => results.add(result));
                    }
                  },
                  (error) {
                    if (dialogContext.mounted) {
                      setDialogState(() => failure = error);
                    }
                  },
                );
              });
            }
            final invalid = results.where((result) => result['valid'] != true);
            final completed = verificationFinished;
            final allInvalid =
                completed &&
                !_stopMacVerification &&
                results.length == addresses.length &&
                results.isNotEmpty &&
                invalid.length == results.length;
            return DesktopWindowAlertDialog(
              title: Text(_tr('autoVerify', 'Verify MAC addresses')),
              closeLabel: _tr('commonClose', 'Close'),
              closeKey: const ValueKey('verify-mac-dialog-close'),
              onClose: () {
                _stopMacVerification = true;
                Navigator.of(dialogContext).pop();
              },
              content: SizedBox(
                width: math.min(540.0, MediaQuery.sizeOf(context).width - 48),
                height: math.min(
                  420.0,
                  MediaQuery.sizeOf(context).height * .55,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (currentAddress != null)
                      LinearProgressIndicator(
                        value: addresses.isEmpty
                            ? null
                            : results.length / addresses.length,
                      ),
                    if (currentAddress != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        '${currentAddress!} (${results.length + 1}/${addresses.length})',
                      ),
                    ],
                    if (failure != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          failure!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    if (completed && results.isNotEmpty && invalid.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          _tr(
                            'autoAllMACAddressesAreValid',
                            'All MAC addresses are valid',
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView.builder(
                        itemCount: results.length,
                        itemBuilder: (context, index) =>
                            _verificationResultCard(
                              results[index],
                              onSetDefault: () => _setVerificationDefault(
                                results[index]['macAddress'] as String,
                                setDialogState,
                              ),
                              onDelete: () => _deleteVerificationMac(
                                results[index]['macAddress'] as String,
                                results,
                                setDialogState,
                              ),
                            ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                if (!completed)
                  TextButton(
                    onPressed: () {
                      setState(() => _stopMacVerification = true);
                      setDialogState(() {});
                    },
                    child: Text(_tr('autoStop', 'Stop')),
                  )
                else if (allInvalid)
                  TextButton(
                    onPressed: () => _deleteAccountAfterVerification(context),
                    child: Text(_tr('autoDeleteAccount', 'Delete Account')),
                  )
                else if (invalid.isNotEmpty)
                  TextButton(
                    onPressed: () =>
                        _removeInvalidMacAddresses(results, setDialogState),
                    child: Text(_tr('autoRemove', 'Remove invalid MACs')),
                  ),
                if (completed)
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: Text(_tr('autoClose', 'Close')),
                  ),
              ],
            );
          },
        ),
      );
    } finally {
      if (mounted) setState(() => _verifyingMacs = false);
    }
  }

  Future<void> _runMacVerification(
    List<String> addresses,
    ValueChanged<String?> onCurrentAddress,
    ValueChanged<Map<String, dynamic>> onResult,
    ValueChanged<String> onFailure,
  ) async {
    for (var index = 0; index < addresses.length; index++) {
      if (_stopMacVerification || !mounted) break;
      final address = addresses[index];
      onCurrentAddress(address);
      try {
        final result = await widget.api.verifyAccountMacAddress(
          accountId: widget.accountId!,
          macAddress: address,
        );
        onResult(result);
      } catch (error) {
        onFailure(error.toString());
        break;
      }
      if (index < addresses.length - 1 && !_stopMacVerification) {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
    onCurrentAddress(null);
  }

  Widget _verificationResultCard(
    Map<String, dynamic> result, {
    required VoidCallback onSetDefault,
    required VoidCallback onDelete,
  }) {
    final valid = result['valid'] == true;
    final address = result['macAddress'] as String? ?? '';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    address,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Text(
                  _tr(
                    valid ? 'manageResultValid' : 'manageResultInvalid',
                    valid ? 'Valid' : 'Invalid',
                  ),
                  style: TextStyle(
                    color: valid
                        ? Colors.green
                        : Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
            ),
            Text(
              '${_tr('manageAccountInfoExpireDate', 'Expiry')}: ${result['expiryDate'] ?? 'Unknown'}',
            ),
            Text(
              '${_tr('manageAccountInfoStatus', 'Status')}: ${result['status'] ?? 'unknown'}',
            ),
            Wrap(
              spacing: 4,
              children: [
                TextButton(
                  onPressed: onSetDefault,
                  child: Text(_tr('autoSetAsDefault', 'Set default')),
                ),
                TextButton(
                  onPressed: onDelete,
                  child: Text(_tr('autoRemove', 'Delete')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _setVerificationDefault(
    String address,
    StateSetter setDialogState,
  ) async {
    final oldAddress = _selectedMacAddress;
    setState(() {
      _selectedMacAddress = address;
      _controllers['macAddress']!.text = address;
    });
    try {
      await _saveQuietly();
      setDialogState(() {});
    } catch (error) {
      if (mounted) {
        setState(() {
          _selectedMacAddress = oldAddress;
          _controllers['macAddress']!.text = oldAddress ?? '';
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _deleteVerificationMac(
    String address,
    List<Map<String, dynamic>> results,
    StateSetter setDialogState,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => DesktopWindowAlertDialog(
        content: Text(
          _tr(
            'macHoverConfirmDelete',
            'Delete MAC address {0}?',
          ).replaceAll('{0}', address),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_tr('autoCancel', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_tr('autoRemove', 'Delete')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final previousList = _controllers['macAddressList']!.text;
    final previousAddress = _selectedMacAddress;
    final previousPrimary = _controllers['macAddress']!.text;
    final addresses = _macAddresses()
        .where((mac) => mac.toLowerCase() != address.toLowerCase())
        .toList();
    setState(() {
      _controllers['macAddressList']!.text = addresses.join(', ');
      if (_selectedMacAddress?.toLowerCase() == address.toLowerCase()) {
        _selectedMacAddress = addresses.isEmpty ? null : addresses.first;
        _controllers['macAddress']!.text = _selectedMacAddress ?? '';
      }
      _stopMacVerification = true;
    });
    try {
      await _saveQuietly();
    } catch (error) {
      if (mounted) {
        setState(() {
          _controllers['macAddressList']!.text = previousList;
          _selectedMacAddress = previousAddress;
          _controllers['macAddress']!.text = previousPrimary;
          _stopMacVerification = false;
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
      return;
    }
    results.removeWhere((result) => result['macAddress'] == address);
    setDialogState(() {});
  }

  Future<void> _removeInvalidMacAddresses(
    List<Map<String, dynamic>> results,
    StateSetter setDialogState,
  ) async {
    final invalid = results
        .where((result) => result['valid'] != true)
        .map((result) => (result['macAddress'] as String).toLowerCase())
        .toSet();
    if (invalid.isEmpty) return;
    final invalidText = results
        .where((result) => result['valid'] != true)
        .map((result) => result['macAddress'])
        .join(', ');
    final prompt = _tr(
      'manageFoundInvalidMacAddresses',
      'Found invalid MAC addresses: {0}',
    ).replaceAll('{0}', invalidText);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => DesktopWindowAlertDialog(
        content: Text(
          '$prompt\n\n${_tr('manageDeleteInvalidMacAddressesQuestion', 'Remove invalid MAC addresses?')}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_tr('autoCancel', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_tr('autoRemove', 'Remove')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final previousList = _controllers['macAddressList']!.text;
    final previousAddress = _selectedMacAddress;
    final previousPrimary = _controllers['macAddress']!.text;
    final addresses = _macAddresses()
        .where((mac) => !invalid.contains(mac.toLowerCase()))
        .toList();
    setState(() {
      _controllers['macAddressList']!.text = addresses.join(', ');
      if (_selectedMacAddress != null &&
          invalid.contains(_selectedMacAddress!.toLowerCase())) {
        _selectedMacAddress = addresses.isEmpty ? null : addresses.first;
        _controllers['macAddress']!.text = _selectedMacAddress ?? '';
      }
    });
    try {
      await _saveQuietly();
    } catch (error) {
      if (mounted) {
        setState(() {
          _controllers['macAddressList']!.text = previousList;
          _selectedMacAddress = previousAddress;
          _controllers['macAddress']!.text = previousPrimary;
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
      return;
    }
    results.removeWhere(
      (result) =>
          invalid.contains((result['macAddress'] as String).toLowerCase()),
    );
    setDialogState(() {});
  }

  Future<void> _deleteAccountAfterVerification(
    BuildContext dialogContext,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => DesktopWindowAlertDialog(
        content: Text(
          _tr(
            'manageNoValidMacAddressesFoundDeleteAccount',
            'No valid MAC addresses were found. Delete this account?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_tr('autoCancel', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_tr('autoDeleteAccount', 'Delete Account')),
          ),
        ],
      ),
    );
    if (confirmed != true || widget.accountId == null) return;
    try {
      await widget.api.deleteAccount(widget.accountId!);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
      return;
    }
    if (!dialogContext.mounted) return;
    Navigator.pop(dialogContext);
    widget.onAccountDeleted?.call();
  }

  Future<void> _saveQuietly() async {
    if (_isCreating) return;
    await widget.api.updateAccount(widget.accountId!, _accountPayload());
  }

  Future<void> _manageMacAddresses() async {
    final addresses = _macAddresses();
    var selected = _selectedMacAddress;
    final newAddressController = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => DesktopWindowAlertDialog(
          title: Text(_tr('autoManageMACAddresses', 'Manage MAC addresses')),
          closeLabel: _tr('commonClose', 'Close'),
          closeKey: const ValueKey('manage-macs-dialog-close'),
          content: SizedBox(
            width: math.min(500.0, MediaQuery.sizeOf(context).width - 48),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RadioGroup<String>(
                  groupValue: selected,
                  onChanged: (value) => setDialogState(() => selected = value),
                  child: SizedBox(
                    height: 260,
                    child: ListView.builder(
                      itemCount: addresses.length,
                      itemBuilder: (context, index) {
                        final address = addresses[index];
                        return ListTile(
                          dense: true,
                          selected: address == selected,
                          leading: Radio<String>(value: address),
                          title: Text(address),
                          trailing: IconButton(
                            tooltip: _tr('autoRemove', 'Remove'),
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: () => setDialogState(() {
                              addresses.removeAt(index);
                              if (selected == address) {
                                selected = addresses.isEmpty
                                    ? null
                                    : addresses.first;
                              }
                            }),
                          ),
                          onTap: () => setDialogState(() => selected = address),
                        );
                      },
                    ),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('new-mac-address'),
                        controller: newAddressController,
                        decoration: InputDecoration(
                          labelText: _tr(
                            'autoAddMACAddressEsCommaSeparated',
                            'Add MAC address',
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: _tr('autoAdd', 'Add'),
                      icon: const Icon(Icons.add),
                      onPressed: () {
                        final candidate = newAddressController.text.trim();
                        if (candidate.isEmpty ||
                            addresses.any(
                              (value) =>
                                  value.toLowerCase() ==
                                  candidate.toLowerCase(),
                            )) {
                          return;
                        }
                        setDialogState(() {
                          addresses.add(candidate);
                          selected ??= candidate;
                          newAddressController.clear();
                        });
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(_tr('autoCancel', 'Cancel')),
            ),
            FilledButton(
              onPressed: () {
                setState(() {
                  _controllers['macAddressList']!.text = addresses.join(', ');
                  _selectedMacAddress = selected;
                  _controllers['macAddress']!.text = selected ?? '';
                });
                Navigator.pop(dialogContext);
              },
              child: Text(_tr('commonSave', 'Save')),
            ),
          ],
        ),
      ),
    );
    newAddressController.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_type == 'XTREME_API' &&
        _xtremeCredentials == null &&
        (_controllers['username']!.text.isEmpty ||
            _controllers['password']!.text.isEmpty)) {
      await _manageXtremeCredentials();
      if (!mounted || _xtremeCredentials == null) return;
    }
    setState(() => _saving = true);
    try {
      final payload = _accountPayload();
      final saved = _isCreating
          ? await widget.api.createAccount(payload)
          : await widget.api.updateAccount(widget.accountId!, payload);
      if (mounted) widget.onSaved(saved);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _clearAccountCache() async {
    final accountId = widget.accountId;
    if (accountId == null || _clearingCache) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => DesktopWindowAlertDialog(
        content: Text(
          _tr(
            'manageClearAllCachedDataForThisAccount',
            'Clear all cached data for this account?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_tr('autoCancel', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_tr('configClearCache', 'Clear Cache')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || widget.accountId != accountId) return;
    setState(() => _clearingCache = true);
    try {
      await widget.api.clearCache(accountId: accountId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_tr('autoCacheCleared', 'Cache cleared.'))),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _clearingCache = false);
    }
  }

  Widget _switchRow(String title, bool value, ValueChanged<bool> onChanged) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      value: value,
      onChanged: _saving ? null : onChanged,
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.max(0.0, constraints.maxWidth - 28).toDouble();
        return Form(
          key: _formKey,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _isCreating
                            ? _tr('autoNewAccount', 'New Account')
                            : _tr('autoEditManageAccount', 'Account'),
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.save_outlined, size: 17),
                      label: Text(_tr('commonSave', 'Save')),
                    ),
                    const SizedBox(width: 6),
                    DesktopCircleCloseButton(
                      tooltip: _tr('commonClose', 'Close'),
                      onPressed: widget.onCancel,
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _loadError != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_loadError!, textAlign: TextAlign.center),
                            const SizedBox(height: 8),
                            OutlinedButton(
                              onPressed: _loadAccount,
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      )
                    : SingleChildScrollView(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            DropdownButtonFormField<String>(
                              key: const ValueKey('account-type'),
                              style: Theme.of(context).textTheme.bodyMedium,
                              initialValue: _type,
                              decoration: InputDecoration(
                                labelText: _tr('autoAccount', 'Account'),
                              ),
                              items: _accountTypes
                                  .map(
                                    (type) => DropdownMenuItem(
                                      value: type,
                                      child: Text(type.replaceAll('_', ' ')),
                                    ),
                                  )
                                  .toList(),
                              onChanged: _saving
                                  ? null
                                  : (type) {
                                      if (type != null) {
                                        setState(() => _type = type);
                                      }
                                    },
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: _accountFields()
                                  .map(
                                    (field) =>
                                        SizedBox(width: width, child: field),
                                  )
                                  .toList(),
                            ),
                            const SizedBox(height: 8),
                            if (!_isCreating)
                              Align(
                                alignment: Alignment.centerLeft,
                                child: OutlinedButton(
                                  onPressed: _clearingCache || _saving
                                      ? null
                                      : _clearAccountCache,
                                  child: Text(
                                    _tr('configClearCache', 'Clear Cache'),
                                  ),
                                ),
                              ),
                            _switchRow(
                              _tr('autoPinAccountOnTop', 'Pin account on top'),
                              _pinToTop,
                              (value) => setState(() => _pinToTop = value),
                            ),
                            _switchRow(
                              _tr(
                                'manageAccountDisableCaching',
                                'Disable catalogue caching',
                              ),
                              !_cacheEnabled,
                              (value) => setState(() => _cacheEnabled = !value),
                            ),
                            _switchRow(
                              _tr(
                                'manageResolveChainAndDeepRedirects',
                                'Resolve redirect chains',
                              ),
                              _resolveRedirects,
                              (value) =>
                                  setState(() => _resolveRedirects = value),
                            ),
                            _switchRow(
                              _tr(
                                'manageWebPlaybackProxy',
                                'Use browser stream proxy',
                              ),
                              _webPlaybackProxy,
                              (value) =>
                                  setState(() => _webPlaybackProxy = value),
                            ),
                            _switchRow(
                              _tr(
                                'autoEnableParentalLockAccess',
                                'Enable parental lock access',
                              ),
                              _parentalLock,
                              (value) => setState(() => _parentalLock = value),
                            ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _XtremeCredentialsDialog extends StatefulWidget {
  const _XtremeCredentialsDialog({required this.initial, required this.tr});

  final List<Map<String, dynamic>> initial;
  final String Function(String, String) tr;

  @override
  State<_XtremeCredentialsDialog> createState() =>
      _XtremeCredentialsDialogState();
}

class _XtremeCredentialsDialogState extends State<_XtremeCredentialsDialog> {
  final _form = GlobalKey<FormState>();
  late final _entries = [
    for (final entry in widget.initial) Map<String, dynamic>.of(entry),
    if (widget.initial.isEmpty) <String, dynamic>{},
  ];
  late Map<String, dynamic> _primary = _entries.firstWhere(
    (entry) => entry['default'] == true,
    orElse: () => _entries.first,
  );

  String? _required(String? value) => value == null || value.trim().isEmpty
      ? widget.tr('autoInputCannotBeEmpty', 'This field is required')
      : null;

  @override
  Widget build(BuildContext context) {
    final tr = widget.tr;
    return DesktopWindowAlertDialog(
      title: Text(tr('mobileAccountCredentialsLabel', 'Credentials')),
      content: SizedBox(
        width: 480,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in _entries)
                  Column(
                    key: ObjectKey(entry),
                    children: [
                      TextFormField(
                        decoration: InputDecoration(
                          labelText: tr('manageUserNamePrompt', 'Username'),
                        ),
                        initialValue: entry['username'] as String?,
                        onChanged: (value) => entry['username'] = value,
                        validator: _required,
                      ),
                      TextFormField(
                        decoration: InputDecoration(
                          labelText: tr('managePasswordPrompt', 'Password'),
                        ),
                        initialValue: entry['password'] as String?,
                        obscureText: true,
                        onChanged: (value) => entry['password'] = value,
                        validator: _required,
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: TextButton(
                              onPressed: identical(entry, _primary)
                                  ? null
                                  : () => setState(() => _primary = entry),
                              child: Text(
                                tr('autoSetAsDefault', 'Set as Default'),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: tr('autoRemove', 'Remove'),
                            onPressed: _entries.length == 1
                                ? null
                                : () => setState(() {
                                    _entries.remove(entry);
                                    if (identical(entry, _primary)) {
                                      _primary = _entries.first;
                                    }
                                  }),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    ],
                  ),
                TextButton(
                  onPressed: () => setState(() => _entries.add({})),
                  child: Text(tr('autoAdd', 'Add')),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('autoCancel', 'Cancel')),
        ),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(context, [
              for (final entry in _entries)
                {...entry, 'default': identical(entry, _primary)},
            ]);
          },
          child: Text(tr('commonSave', 'Save')),
        ),
      ],
    );
  }
}
