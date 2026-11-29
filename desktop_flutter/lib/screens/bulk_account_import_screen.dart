// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../api/uiptv_api_client.dart';

class BulkAccountImportScreen extends StatefulWidget {
  const BulkAccountImportScreen({
    super.key,
    required this.api,
    this.onImported,
  });

  final UiptvApiClient api;
  final ValueChanged<List<String>>? onImported;

  @override
  State<BulkAccountImportScreen> createState() =>
      _BulkAccountImportScreenState();
}

class _BulkAccountImportScreenState extends State<BulkAccountImportScreen> {
  static const _translationKeys = [
    'autoImportBulkAccounts',
    'bulkImportSourceType',
    'bulkImportSourceDescription',
    'bulkImportDataTitle',
    'bulkImportDataDescription',
    'autoGroupAccountsByMACAddress',
    'autoGroupAccountsByUsernamePassword',
    'autoGroupConvertedM3UAccountsByUrl',
    'autoWherePossibleConvertM3UToXtreme',
    'autoStartVerificationAfterParsing',
    'parseAndSave',
    'parseMultipleAccountsInputHint',
    'autoInputCannotBeEmpty',
    'autoErrorParsingOrSavingAccounts',
    'autoAccountsParsedAndSaved',
    'autoClear',
    'commonSearch',
  ];

  final TextEditingController _dataController = TextEditingController();
  late Future<Map<String, String>> _translations;
  String _sourceType = 'stalker';
  bool _groupAccounts = true;
  bool _convertM3uToXtreme = true;
  bool _startVerificationAfterParsing = true;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    _translations = widget.api.translations(_translationKeys);
  }

  @override
  void dispose() {
    _dataController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, String>>(
      future: _translations,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: Text(snapshot.error.toString()));
        }
        final labels = snapshot.data ?? const {};
        return _buildForm(context, labels);
      },
    );
  }

  Widget _buildForm(BuildContext context, Map<String, String> labels) {
    final groupLabel = switch (_sourceType) {
      'xtreme' => 'autoGroupAccountsByUsernamePassword',
      'm3u' => 'autoGroupConvertedM3UAccountsByUrl',
      _ => 'autoGroupAccountsByMACAddress',
    };
    final showGroup = _sourceType != 'm3u' || _convertM3uToXtreme;

    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (constraints.maxHeight - 32).clamp(0, double.infinity),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        labels['bulkImportSourceType'] ?? 'Source type',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        labels['bulkImportSourceDescription'] ?? '',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final (value, label) in [
                            ('stalker', 'Stalker Portal'),
                            ('xtreme', 'Xtreme'),
                            ('m3u', 'M3U Playlists'),
                          ])
                            ChoiceChip(
                              label: Text(label),
                              selected: _sourceType == value,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              onSelected: (_) =>
                                  setState(() => _sourceType = value),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (showGroup)
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(labels[groupLabel] ?? ''),
                          value: _groupAccounts,
                          onChanged: (value) =>
                              setState(() => _groupAccounts = value),
                        ),
                      if (_sourceType == 'm3u')
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            labels['autoWherePossibleConvertM3UToXtreme'] ?? '',
                          ),
                          value: _convertM3uToXtreme,
                          onChanged: (value) => setState(() {
                            _convertM3uToXtreme = value;
                          }),
                        ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          labels['autoStartVerificationAfterParsing'] ??
                              'Start verification after parsing',
                        ),
                        value: _startVerificationAfterParsing,
                        onChanged: (value) => setState(() {
                          _startVerificationAfterParsing = value;
                        }),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        labels['bulkImportDataTitle'] ?? 'Bulk account data',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        labels['bulkImportDataDescription'] ?? '',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: constraints.maxHeight
                            .clamp(360, 680)
                            .toDouble(),
                        child: TextField(
                          controller: _dataController,
                          expands: true,
                          minLines: null,
                          maxLines: null,
                          textAlignVertical: TextAlignVertical.top,
                          decoration: InputDecoration(
                            hintText: labels['parseMultipleAccountsInputHint'],
                            alignLabelWithHint: true,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: _importing
                                ? null
                                : () {
                                    _dataController.clear();
                                    setState(() {
                                      _sourceType = 'stalker';
                                      _groupAccounts = true;
                                      _convertM3uToXtreme = true;
                                      _startVerificationAfterParsing = true;
                                    });
                                  },
                            child: Text(labels['autoClear'] ?? 'Clear'),
                          ),
                          FilledButton(
                            onPressed: _importing
                                ? null
                                : () => _import(labels),
                            child: _importing
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text(
                                    labels['parseAndSave'] ?? 'Import Accounts',
                                  ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _import(Map<String, String> labels) async {
    if (_dataController.text.trim().isEmpty) {
      _showMessage(labels['autoInputCannotBeEmpty'] ?? 'Input cannot be empty');
      return;
    }
    setState(() => _importing = true);
    try {
      final result = await widget.api.importAccounts(
        sourceType: _sourceType,
        data: _dataController.text,
        groupAccounts: _groupAccounts,
        convertM3uToXtreme: _convertM3uToXtreme,
        startVerificationAfterParsing: _startVerificationAfterParsing,
      );
      if (!mounted) return;
      _dataController.clear();
      widget.onImported?.call(result.verificationAccountIds);
      _showMessage(labels['autoAccountsParsedAndSaved'] ?? 'Accounts imported');
    } on UiptvApiException {
      if (mounted) {
        _showMessage(
          labels['autoErrorParsingOrSavingAccounts'] ??
              'Unable to parse or save the supplied accounts',
        );
      }
    } catch (_) {
      if (mounted) {
        _showMessage(
          labels['autoErrorParsingOrSavingAccounts'] ??
              'Unable to parse or save the supplied accounts',
        );
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}
