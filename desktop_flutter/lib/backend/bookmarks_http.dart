import 'dart:convert';

typedef BookmarksHttpResponse = ({int statusCode, String body});

class BookmarksHttpHandler {
  const BookmarksHttpHandler({
    required this.listBookmarks,
    this.listBookmarkPage,
    required this.listCategories,
    required this.saveBookmark,
    required this.deleteBookmark,
    required this.saveBookmarkOrders,
  });

  final List<Map<String, Object?>> Function() listBookmarks;
  final List<Map<String, Object?>> Function({
    required int offset,
    required int limit,
  })?
  listBookmarkPage;
  final List<Map<String, Object?>> Function() listCategories;
  final Map<String, Object?>? Function(Map<String, Object?> request)
  saveBookmark;
  final void Function(String bookmarkId) deleteBookmark;
  final void Function(Map<String, int> bookmarkOrders) saveBookmarkOrders;

  BookmarksHttpResponse handle({
    required String method,
    required String requestTarget,
    String? body,
  }) {
    final verb = method.toUpperCase();
    if (verb == 'OPTIONS') return (statusCode: 204, body: '');

    final uri = Uri.tryParse(requestTarget);
    final query = uri?.queryParameters ?? const <String, String>{};
    if (verb == 'GET') {
      if (query['view']?.toLowerCase() == 'categories') {
        return _json(200, listCategories());
      }
      final pageBookmarks = listBookmarkPage;
      if (pageBookmarks != null &&
          (query.containsKey('offset') || query.containsKey('limit'))) {
        return _json(
          200,
          pageBookmarks(
            offset: int.tryParse(query['offset'] ?? '') ?? 0,
            limit: int.tryParse(query['limit'] ?? '') ?? 0,
          ),
        );
      }
      return _json(200, listBookmarks());
    }
    if (verb == 'POST') {
      final input = _readBody(body);
      String field(String name, [String fallback = '']) =>
          _value(input[name], fallback: query[name] ?? fallback);

      var channelId = field('channelId');
      if (channelId.trim().isEmpty) channelId = field('id');
      final saved = saveBookmark({
        'accountId': field('accountId'),
        'categoryId': field('categoryId'),
        'mode': field('mode'),
        'channelId': channelId,
        'name': field('name'),
        'cmd': field('cmd'),
        'logo': field('logo'),
        'drmType': field('drmType'),
        'drmLicenseUrl': field('drmLicenseUrl'),
        'clearKeysJson': field('clearKeysJson'),
        'inputstreamaddon': field('inputstreamaddon'),
        'manifestType': field('manifestType'),
        'bookmarkCategoryId': field('bookmarkCategoryId'),
      });
      if (saved == null || saved['bookmarkId'] == null) {
        return _json(400, {
          'status': 'error',
          'message':
              'Unable to save favourite with the selected details or category',
        });
      }
      return _json(200, {
        'status': 'ok',
        'action': _value(saved['action']),
        'bookmarkId': _value(saved['bookmarkId']),
      });
    }
    if (verb == 'PUT') {
      final input = _readBody(body);
      final orders = _extractOrders(input);
      if (orders.isEmpty) {
        return _json(400, {
          'status': 'error',
          'message': 'bookmarkOrders is required',
        });
      }
      saveBookmarkOrders(orders);
      return _json(200, {'status': 'ok', 'action': 'reordered'});
    }
    if (verb == 'DELETE') {
      final input = _readBody(body);
      final bookmarkId = _value(
        query['bookmarkId'],
        fallback: _value(input['bookmarkId']),
      );
      if (bookmarkId.trim().isEmpty) {
        return _json(400, {
          'status': 'error',
          'message': 'bookmarkId is required',
        });
      }
      deleteBookmark(bookmarkId);
      return _json(200, {'status': 'ok', 'action': 'removed'});
    }
    return (statusCode: 405, body: '');
  }

  Map<String, Object?> _readBody(String? body) {
    if (body == null || body.trim().isEmpty) return const {};
    try {
      final value = jsonDecode(body);
      if (value is Map) return Map<String, Object?>.from(value);
    } on FormatException {
      // Match the Java handler: malformed JSON becomes an empty object.
    } on TypeError {
      // Non-object JSON is also treated as an empty object.
    }
    return const {};
  }

  Map<String, int> _extractOrders(Map<String, Object?> input) {
    final result = <String, int>{};
    final rawOrders = input['bookmarkOrders'];
    if (rawOrders is Map) {
      for (final entry in rawOrders.entries) {
        final id = entry.key.toString();
        final value = _orderValue(entry.value);
        if (id.trim().isNotEmpty && value != null && value > 0) {
          result[id] = value;
        }
      }
    }
    if (result.isNotEmpty) return result;

    final rawIds = input['orderedBookmarkDbIds'] ?? input['bookmarkIds'];
    if (rawIds is List) {
      for (var index = 0; index < rawIds.length; index++) {
        final id = rawIds[index]?.toString() ?? '';
        if (id.trim().isNotEmpty && id.toLowerCase() != 'null') {
          result[id] = index + 1;
        }
      }
    }
    return result;
  }

  int? _orderValue(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  String _value(Object? value, {String fallback = ''}) {
    if (value == null) return fallback;
    final text = value.toString();
    return text.trim().isEmpty ? fallback : text;
  }

  BookmarksHttpResponse _json(int statusCode, Object value) =>
      (statusCode: statusCode, body: jsonEncode(value));
}
