package ec.edu.ups.upsglam.config;

import org.springframework.boot.context.properties.ConfigurationProperties;

@ConfigurationProperties(prefix = "upsglam")
public record AppProperties(Supabase supabase, Gpu gpu) {

    public record Supabase(
            String url,
            String anonKey,
            String serviceRoleKey,
            String jwtSecret,
            String jwksUri,
            String originalsBucket,
            String processedBucket,
            long signedUrlTtl
    ) {
        public boolean hasJwtSecret() {
            return jwtSecret != null && !jwtSecret.isBlank();
        }

        public String resolvedJwksUri() {
            if (jwksUri != null && !jwksUri.isBlank()) {
                return jwksUri;
            }
            return trimTrailingSlash(url) + "/auth/v1/.well-known/jwks.json";
        }

        public String resolvedIssuer() {
            return trimTrailingSlash(url) + "/auth/v1";
        }
    }

    public record Gpu(String baseUrl, long timeoutMs) {
    }

    private static String trimTrailingSlash(String value) {
        if (value == null) {
            return "";
        }
        return value.endsWith("/") ? value.substring(0, value.length() - 1) : value;
    }
}
