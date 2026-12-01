import 'end_to_end_core_backend_flow.dart';
import 'end_to_end_web_backend_flow.dart';

class EndToEndBackendCoverageContract {
  const EndToEndBackendCoverageContract();

  Future<Map<String, Object?>>
  fullAccountTypeConfigurationCatalogPlaybackSyncAndClear() =>
      const EndToEndCoreBackendFlow().run();

  Future<Map<String, Object?>> webBackendApiAndJsonHandlerFlow() =>
      const EndToEndWebBackendFlow().run();
}
