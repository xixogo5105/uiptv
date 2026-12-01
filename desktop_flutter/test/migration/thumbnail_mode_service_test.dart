import 'package:desktop_flutter/backend/thumbnail_metadata_service.dart';
import 'package:test/test.dart';

void main() {
  test('ThumbnailModeServiceTest imdbMetadataService_returnsEmpty_whenThumbnailsDisabled', () {
    final service = ThumbnailMetadataService(
      isThumbnailModeEnabled: () => false,
    );

    final details = service.findBestEffortDetails('Test Series', '');
    final detailsWithHints = service.findBestEffortDetailsWithHints(
      'Test Series',
      '',
      ['Hint'],
    );
    final movieDetails = service.findBestEffortMovieDetails('Test Movie', '');
    final movieDetailsWithHints = service.findBestEffortMovieDetailsWithHints(
      'Test Movie',
      '',
      ['Hint'],
    );

    expect(details, isEmpty);
    expect(detailsWithHints, isEmpty);
    expect(movieDetails, isEmpty);
    expect(movieDetailsWithHints, isEmpty);
  });
}
