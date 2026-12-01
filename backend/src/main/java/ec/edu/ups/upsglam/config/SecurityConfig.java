package ec.edu.ups.upsglam.config;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpMethod;
import org.springframework.security.config.annotation.web.reactive.EnableWebFluxSecurity;
import org.springframework.security.config.web.server.ServerHttpSecurity;
import org.springframework.security.oauth2.core.DelegatingOAuth2TokenValidator;
import org.springframework.security.oauth2.core.OAuth2TokenValidator;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jose.jws.SignatureAlgorithm;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.jwt.JwtValidators;
import org.springframework.security.oauth2.jwt.NimbusReactiveJwtDecoder;
import org.springframework.security.oauth2.jwt.ReactiveJwtDecoder;
import org.springframework.security.web.server.SecurityWebFilterChain;

import javax.crypto.spec.SecretKeySpec;
import java.nio.charset.StandardCharsets;

@Configuration
@EnableWebFluxSecurity
public class SecurityConfig {

    @Bean
    public SecurityWebFilterChain securityWebFilterChain(ServerHttpSecurity http) {
        return http
                .csrf(ServerHttpSecurity.CsrfSpec::disable)
                .httpBasic(ServerHttpSecurity.HttpBasicSpec::disable)
                .formLogin(ServerHttpSecurity.FormLoginSpec::disable)
                .authorizeExchange(ex -> ex
                        .pathMatchers(HttpMethod.OPTIONS).permitAll()
                        .pathMatchers("/health", "/actuator/health", "/actuator/health/**", "/actuator/info").permitAll()
                        .anyExchange().authenticated())
                .oauth2ResourceServer(oauth -> oauth.jwt(jwt -> {
                }))
                .build();
    }

    @Bean
    public ReactiveJwtDecoder reactiveJwtDecoder(AppProperties props) {
        NimbusReactiveJwtDecoder decoder;
        if (props.supabase().hasJwtSecret()) {
            // Proyectos Supabase con JWT firmado en HS256 (secreto compartido).
            SecretKeySpec key = new SecretKeySpec(
                    props.supabase().jwtSecret().getBytes(StandardCharsets.UTF_8), "HmacSHA256");
            decoder = NimbusReactiveJwtDecoder.withSecretKey(key)
                    .macAlgorithm(MacAlgorithm.HS256)
                    .build();
        } else {
            // Proyectos con claves asimétricas (JWKS).
            String jwks = props.supabase().resolvedJwksUri();
            if (jwks.isBlank() || "".equals(props.supabase().url())) {
                throw new IllegalStateException(
                        "Configura SUPABASE_URL (JWKS) o SUPABASE_JWT_SECRET para validar los JWT de Supabase");
            }
            // Supabase firma con ES256 (ECC P-256) por defecto; RS256 si se rota a RSA.
            // Sin esto Spring solo acepta RS256 y responde "Unsupported algorithm of ES256".
            decoder = NimbusReactiveJwtDecoder.withJwkSetUri(jwks)
                    .jwsAlgorithm(SignatureAlgorithm.ES256)
                    .jwsAlgorithm(SignatureAlgorithm.RS256)
                    .build();
        }

        if (props.supabase().url() != null && !props.supabase().url().isBlank()) {
            OAuth2TokenValidator<Jwt> validator = new DelegatingOAuth2TokenValidator<>(
                    JwtValidators.createDefaultWithIssuer(props.supabase().resolvedIssuer()));
            decoder.setJwtValidator(validator);
        }
        return decoder;
    }
}
