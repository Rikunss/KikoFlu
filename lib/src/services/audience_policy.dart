import '../models/audience_mode.dart';
import '../utils/age_rating.dart';

class AudiencePolicy {
  static String? metadataAge(Map<String, dynamic>? metadata) {
    final age = metadata?['age'] ?? metadata?['age_category_string'];
    return age is String ? age : null;
  }

  const AudiencePolicy._();

  static bool allows(String? age, AudienceMode mode) =>
      mode == AudienceMode.r18 ||
      AgeRatingFormatter.level(age) == AgeRatingLevel.general;
}
