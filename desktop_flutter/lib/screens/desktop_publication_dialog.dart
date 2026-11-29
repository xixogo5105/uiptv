// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../api/uiptv_api_client.dart';
import '../widgets/desktop_window_dialog.dart';

class DesktopPublicationDialog extends StatefulWidget {
  const DesktopPublicationDialog({
    super.key,
    required this.api,
    required this.text,
  });

  final UiptvApiClient api;
  final String Function(String, String) text;

  @override
  State<DesktopPublicationDialog> createState() =>
      _DesktopPublicationDialogState();
}

class _DesktopPublicationDialogState extends State<DesktopPublicationDialog> {
  final _accountIds = <String>{};
  final _categorySelections = <(String, String), bool>{};
  final _channelSelections = <(String, String, String), bool>{};
  final _playlists = <String, Future<List<Map<String, dynamic>>>>{};
  late final _settings = _load();
  String? _mode;
  bool _saving = false;

  Future<Map<String, dynamic>> _load() async {
    final settings = await widget.api.publication();
    _accountIds.addAll((settings['accountIds'] as List).cast<String>());
    _mode = settings['mode'] as String;
    for (final row in settings['categories'] as List) {
      _categorySelections[(
            row['accountId'] as String,
            row['category'] as String,
          )] =
          row['selected'] as bool;
    }
    for (final row in settings['channels'] as List) {
      _channelSelections[(
            row['accountId'] as String,
            row['category'] as String,
            row['channelId'] as String,
          )] =
          row['selected'] as bool;
    }
    return settings;
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.api.savePublication({
        'mode': _mode,
        'accountIds': _accountIds.toList(),
        'categories': [
          for (final MapEntry(key: (account, category), :value)
              in _categorySelections.entries)
            {'accountId': account, 'category': category, 'selected': value},
        ],
        'channels': [
          for (final MapEntry(key: (account, category, channel), :value)
              in _channelSelections.entries)
            {
              'accountId': account,
              'category': category,
              'channelId': channel,
              'selected': value,
            },
        ],
      });
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
      setState(() => _saving = false);
    }
  }

  void _setAccount(String id, bool selected) {
    setState(() {
      selected ? _accountIds.add(id) : _accountIds.remove(id);
      _categorySelections.removeWhere((key, _) => key.$1 == id);
      _channelSelections.removeWhere((key, _) => key.$1 == id);
    });
  }

  Widget _category(String account, Map<String, dynamic> category) {
    final name = category['name'] as String;
    final key = (account, name);
    final selected = _categorySelections[key] ?? _accountIds.contains(account);
    return ExpansionTile(
      leading: Checkbox(
        value: selected,
        onChanged: _saving
            ? null
            : (value) => setState(() {
                _categorySelections[key] = value ?? false;
                _channelSelections.removeWhere(
                  (key, _) => key.$1 == account && key.$2 == name,
                );
              }),
      ),
      title: Text(name),
      children: [
        for (final channel in category['channels'] as List)
          CheckboxListTile(
            title: Text(channel['name'] as String),
            value:
                _channelSelections[(account, name, channel['id'] as String)] ??
                selected,
            onChanged: _saving
                ? null
                : (value) => setState(() {
                    _channelSelections[(
                          account,
                          name,
                          channel['id'] as String,
                        )] =
                        value ?? false;
                  }),
          ),
      ],
    );
  }

  Widget _account(Map account) {
    final id = account['id'] as String;
    final name = account['name'] as String;
    if (id == '__bookmarks__') {
      return CheckboxListTile(
        title: Text(name),
        value: _accountIds.contains(id),
        onChanged: _saving ? null : (value) => _setAccount(id, value ?? false),
      );
    }
    return ExpansionTile(
      title: Text(name),
      leading: Checkbox(
        value: _accountIds.contains(id),
        onChanged: _saving ? null : (value) => _setAccount(id, value ?? false),
      ),
      onExpansionChanged: (open) {
        if (open && !_playlists.containsKey(id)) {
          final playlist = widget.api.publicationPlaylist(id);
          setState(() {
            _playlists[id] = playlist;
          });
        }
      },
      children: [
        if (_playlists[id] case final playlist?)
          FutureBuilder(
            future: playlist,
            builder: (context, snapshot) {
              if (snapshot.hasError) return Text(snapshot.error.toString());
              if (!snapshot.hasData) return const LinearProgressIndicator();
              return Column(
                children: [
                  for (final category in snapshot.data!)
                    _category(id, category),
                ],
              );
            },
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _settings,
    builder: (context, snapshot) {
      final text = widget.text;
      final data = snapshot.data;
      return DesktopWindowAlertDialog(
        title: Text(text('configPublishM3u8', 'Publish M3U8')),
        content: SizedBox(
          width: 610,
          height: 420,
          child: snapshot.hasError
              ? Text(snapshot.error.toString())
              : data == null
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: _mode,
                      decoration: InputDecoration(
                        labelText: text(
                          'publishM3uCategoryModeLabel',
                          'Published playlist categories',
                        ),
                      ),
                      items: [
                        for (final mode in data['modes'] as List)
                          DropdownMenuItem(
                            value: mode['id'] as String,
                            child: Text(mode['name'] as String),
                          ),
                      ],
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _mode = value),
                    ),
                    Expanded(
                      child: ListView(
                        children: [
                          for (final account in data['accounts'] as List)
                            _account(account as Map),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: Text(text('autoCancel', 'Cancel')),
          ),
          FilledButton(
            onPressed: data == null || _saving ? null : _save,
            child: Text(text('commonSave', 'Save')),
          ),
        ],
      );
    },
  );
}
