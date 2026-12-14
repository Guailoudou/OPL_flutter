import 'preset_models.dart';
import 'remote_json.dart';

class PresetService {
  Future<PresetResponse?> fetchPresets() async {
    try {
      return await fetchOplFile(
          'json/tunnel-presets-v1.json', PresetResponse.parse);
    } catch (_) {
      return null;
    }
  }
}
