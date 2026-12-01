import 'account_media_context.dart';
import 'bookmark_crud_contract.dart';
import 'catalogue_models.dart';

class DesktopApiBookmarkCreationService {
  const DesktopApiBookmarkCreationService();

  BookmarkCrudRecord? resolveAndSave({
    required String accountDatabaseId,
    required String categoryDatabaseId,
    required String channelDatabaseId,
    required List<Account> accounts,
    required List<CatalogueCategory> categories,
    required List<CatalogueChannel> channels,
    required BookmarkCrudServiceContract bookmarks,
  }) {
    final account = accounts.where((row) => row.dbId == accountDatabaseId).firstOrNull;
    if (account == null) return null;
    final category = categories.where((row) =>
        row.dbId == categoryDatabaseId && row.accountId == accountDatabaseId).firstOrNull;
    if (category == null) return null;
    final channel = channels.where((row) =>
        row.dbId == channelDatabaseId && row.categoryId == categoryDatabaseId).firstOrNull;
    if (channel == null) return null;
    final saved = BookmarkCrudRecord(
      id: '',
      accountName: account.accountName,
      categoryTitle: category.title ?? '',
      channelId: channel.channelId,
      channelName: channel.name,
      command: channel.command ?? '',
      categoryId: category.categoryId,
      logo: channel.logo,
      accountAction: account.action.name,
      categoryJson: category.extraJson ?? '',
      channelJson: channel.extraJson ?? '',
    );
    bookmarks.save(saved);
    return bookmarks.getByComposite(saved);
  }
}
