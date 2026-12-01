import 'package:shared_preferences/shared_preferences.dart';

class AppConfig {
  const AppConfig({
    required this.apiBaseUrl,
    required this.supabaseUrl,
    required this.supabaseAnonKey,
  });

  final String apiBaseUrl;
  final String supabaseUrl;
  final String supabaseAnonKey;

  AppConfig copyWith({String? apiBaseUrl}) => AppConfig(
        apiBaseUrl: apiBaseUrl ?? this.apiBaseUrl,
        supabaseUrl: supabaseUrl,
        supabaseAnonKey: supabaseAnonKey,
      );

  static const String defaultApiUrl = 'http://10.0.2.2:8080';

  static Future<AppConfig> load() async {
    final prefs = await SharedPreferences.getInstance();
    return AppConfig(
      apiBaseUrl: prefs.getString('api_url') ??
          const String.fromEnvironment('API_URL', defaultValue: defaultApiUrl),
      supabaseUrl: const String.fromEnvironment('SUPABASE_URL'),
      supabaseAnonKey: const String.fromEnvironment('SUPABASE_ANON_KEY'),
    );
  }
}
