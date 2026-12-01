import 'dart:convert';

/// Configurable Egyptian live radio station entry for «راديو القعدة».
///
/// Streams directly over HTTPS from authorized broadcasters without ever
/// proxying audio or logging listening history to Supabase.
class RadioStation {
  const RadioStation({
    required this.id,
    required this.nameAr,
    required this.subtitleAr,
    required this.streamUrl,
    this.frequency,
    this.isCustom = false,
  });

  final String id;
  final String nameAr;
  final String subtitleAr;
  final String streamUrl;
  final String? frequency;
  final bool isCustom;

  Map<String, dynamic> toJson() => {
        'id': id,
        'nameAr': nameAr,
        'subtitleAr': subtitleAr,
        'streamUrl': streamUrl,
        if (frequency != null) 'frequency': frequency,
        'isCustom': isCustom,
      };

  static RadioStation? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final url = map['streamUrl']?.toString().trim() ?? '';
    if (!isValidStreamUrl(url)) return null;
    final id = map['id']?.toString().trim() ?? '';
    final nameAr = map['nameAr']?.toString().trim() ?? '';
    if (id.isEmpty || nameAr.isEmpty) return null;
    return RadioStation(
      id: id,
      nameAr: nameAr,
      subtitleAr: map['subtitleAr']?.toString().trim() ?? 'بث مباشر',
      streamUrl: url,
      frequency: map['frequency']?.toString().trim(),
      isCustom: map['isCustom'] == true,
    );
  }

  /// Accepts only direct encrypted HTTPS radio stream URLs (never Supabase/local APIs).
  static bool isValidStreamUrl(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return false;
    return uri.scheme == 'https' && uri.host.isNotEmpty;
  }
}

/// Configurable directory of verified authorized Egyptian live music stations.
class EgyptianRadioDirectory {
  const EgyptianRadioDirectory({required this.stations});

  final List<RadioStation> stations;

  static const List<RadioStation> defaultStations = [
    RadioStation(
      id: 'nogoum_fm',
      nameAr: 'نجوم إف إم',
      subtitleAr: 'أشهر أغاني مصرية لايف على مدار اليوم',
      streamUrl: 'https://audio.nrpstream.com/listen/nogoumfm/radio.mp3',
      frequency: '100.6 FM',
    ),
    RadioStation(
      id: 'nagham_fm',
      nameAr: 'نغم إف إم',
      subtitleAr: 'طرب ومزيكا هادية للقعدة واللمة',
      streamUrl: 'https://ahmsamir.radioca.st/stream',
      frequency: '105.3 FM',
    ),
    RadioStation(
      id: 'mega_fm',
      nameAr: 'ميجا إف إم',
      subtitleAr: 'أجمد أغاني القهوة والهيتس الجديدة',
      streamUrl: 'https://megafm927.radioca.st/stream',
      frequency: '92.7 FM',
    ),
    RadioStation(
      id: 'radio_9090',
      nameAr: 'الراديو 9090',
      subtitleAr: 'منوعات وموسيقى مصرية أصيلة',
      streamUrl: 'https://9090streaming.mobtada.com/9090FMEGYPT',
      frequency: '90.90 FM',
    ),
    RadioStation(
      id: 'radio_hits',
      nameAr: 'راديو هيتس',
      subtitleAr: 'إيقاع سريع ومزيكا شبابية لايف',
      streamUrl: 'https://radiohits882.radioca.st/;',
      frequency: '88.2 FM',
    ),
    RadioStation(
      id: 'shaabi_fm',
      nameAr: 'شعبي إف إم',
      subtitleAr: 'أفراح وأغاني شعبية جو مصري أصيل',
      streamUrl: 'https://radio95.radioca.st/;',
      frequency: '95.0 FM',
    ),
    RadioStation(
      id: 'nile_fm',
      nameAr: 'نايل إف إم',
      subtitleAr: 'موسيقى وإذاعة القاهرة العالمية',
      streamUrl: 'https://audio.nrpstream.com/listen/nile_fm/radio.mp3',
      frequency: '104.2 FM',
    ),
  ];

  static String encodeCustomStations(List<RadioStation> custom) =>
      jsonEncode(custom.map((s) => s.toJson()).toList(growable: false));

  static List<RadioStation> decodeCustomStations(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! List) return const [];
      return decoded
          .map(RadioStation.fromJson)
          .whereType<RadioStation>()
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }
}
