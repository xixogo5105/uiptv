import 'package:desktop_flutter/backend/popup_backend_flow_coverage_contract.dart';
import 'package:test/test.dart';

void main() {
  const flow = PopupBackendFlowCoverageContract();

  group('PopupBackendFlowTest backend persistence cases', () {
    test('accountSave_persistsDefaultMacAndNormalizedMacList', () {
      expect(flow.saveAccountMacs(), {
        'accountFound': true,
        'defaultMac': 'AA:BB:CC:DD:EE:FF',
        'normalizedMacList': ['11:22:33:44:55:66', 'aa:bb:cc:dd:ee:ff'],
      });
    });

    test('accountUpdate_replacesDefaultMacAndMacList', () {
      expect(flow.updateAccountMacs(), {
        'accountFound': true,
        'defaultMac': 'CC:CC:CC:CC:CC:CC',
        'normalizedMacList': ['cc:cc:cc:cc:cc:cc', 'dd:dd:dd:dd:dd:dd'],
      });
    });

    test('bookmarkCategoryRemove_deletesOnlySelectedCategoryById', () {
      expect(flow.removeBookmarkCategoryById(), {
        'duplicateNamedCategoriesBefore': 2,
        'duplicateNamedCategoriesAfter': 1,
        'removedIdStillPresent': false,
      });
    });
  });
}
