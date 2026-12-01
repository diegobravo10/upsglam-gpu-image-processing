package ec.edu.ups.upsglam.config;

import io.netty.channel.ChannelOption;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpHeaders;
import org.springframework.http.client.reactive.ReactorClientHttpConnector;
import org.springframework.web.cors.CorsConfiguration;
import org.springframework.web.cors.reactive.CorsWebFilter;
import org.springframework.web.cors.reactive.UrlBasedCorsConfigurationSource;
import org.springframework.web.reactive.function.client.WebClient;
import reactor.netty.http.client.HttpClient;

import java.time.Duration;
import java.util.List;

@Configuration
public class WebConfig {

    private static final int MAX_IN_MEMORY = 32 * 1024 * 1024;

    @Bean
    @Qualifier("gpuWebClient")
    public WebClient gpuWebClient(AppProperties props) {
        HttpClient http = HttpClient.create()
                .option(ChannelOption.CONNECT_TIMEOUT_MILLIS, 10_000)
                .responseTimeout(Duration.ofMillis(props.gpu().timeoutMs()));
        return WebClient.builder()
                .baseUrl(props.gpu().baseUrl())
                .clientConnector(new ReactorClientHttpConnector(http))
                .codecs(c -> c.defaultCodecs().maxInMemorySize(MAX_IN_MEMORY))
                .build();
    }

    @Bean
    @Qualifier("supabaseWebClient")
    public WebClient supabaseWebClient(AppProperties props) {
        return WebClient.builder()
                .baseUrl(props.supabase().url())
                .defaultHeader(HttpHeaders.AUTHORIZATION, "Bearer " + props.supabase().serviceRoleKey())
                .defaultHeader("apikey", props.supabase().serviceRoleKey())
                .codecs(c -> c.defaultCodecs().maxInMemorySize(MAX_IN_MEMORY))
                .build();
    }

    @Bean
    public CorsWebFilter corsWebFilter() {
        CorsConfiguration config = new CorsConfiguration();
        config.setAllowedOriginPatterns(List.of("*"));
        config.setAllowedMethods(List.of("GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"));
        config.setAllowedHeaders(List.of("*"));
        config.setExposedHeaders(List.of("Location"));
        config.setMaxAge(3600L);
        UrlBasedCorsConfigurationSource source = new UrlBasedCorsConfigurationSource();
        source.registerCorsConfiguration("/**", config);
        return new CorsWebFilter(source);
    }
}
