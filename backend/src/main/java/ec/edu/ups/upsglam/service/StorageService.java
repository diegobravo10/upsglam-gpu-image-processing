package ec.edu.ups.upsglam.service;

import com.fasterxml.jackson.databind.JsonNode;
import ec.edu.ups.upsglam.config.AppProperties;
import ec.edu.ups.upsglam.web.ApiException;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.http.HttpStatus;
import org.springframework.http.HttpStatusCode;
import org.springframework.http.MediaType;
import org.springframework.stereotype.Service;
import org.springframework.web.reactive.function.client.WebClient;
import reactor.core.publisher.Mono;

import java.util.Map;

@Service
public class StorageService {

    private final WebClient supabase;
    private final AppProperties props;

    public StorageService(@Qualifier("supabaseWebClient") WebClient supabase, AppProperties props) {
        this.supabase = supabase;
        this.props = props;
    }

    public Mono<Void> upload(String bucket, String path, byte[] data, String contentType) {
        MediaType type = contentType == null || contentType.isBlank()
                ? MediaType.APPLICATION_OCTET_STREAM
                : MediaType.parseMediaType(contentType);
        return supabase.post()
                .uri("/storage/v1/object/" + bucket + "/" + path)
                .contentType(type)
                .header("x-upsert", "true")
                .bodyValue(data)
                .retrieve()
                .onStatus(HttpStatusCode::isError, resp -> resp.bodyToMono(String.class)
                        .defaultIfEmpty("")
                        .flatMap(body -> Mono.error(new ApiException(HttpStatus.BAD_GATEWAY,
                                "STORAGE_UPLOAD_ERROR",
                                "No se pudo subir '" + path + "' a Storage: " + body))))
                .toBodilessEntity()
                .then();
    }

    public Mono<String> signedUrl(String bucket, String path, long ttlSeconds) {
        if (path == null || path.isBlank()) {
            return Mono.empty();
        }
        return supabase.post()
                .uri("/storage/v1/object/sign/" + bucket + "/" + path)
                .contentType(MediaType.APPLICATION_JSON)
                .bodyValue(Map.of("expiresIn", ttlSeconds))
                .retrieve()
                .onStatus(HttpStatusCode::isError, resp -> resp.bodyToMono(String.class)
                        .defaultIfEmpty("")
                        .flatMap(body -> Mono.error(new ApiException(HttpStatus.BAD_GATEWAY,
                                "STORAGE_SIGN_ERROR",
                                "No se pudo firmar '" + path + "': " + body))))
                .bodyToMono(JsonNode.class)
                .map(node -> {
                    String signed = node.path("signedURL").asText("");
                    if (signed.isBlank()) {
                        throw new IllegalStateException("Respuesta de Supabase Storage sin signedURL");
                    }
                    String base = props.supabase().url();
                    if (base.endsWith("/")) {
                        base = base.substring(0, base.length() - 1);
                    }
                    return base + "/storage/v1" + signed;
                });
    }

    public Mono<Void> delete(String bucket, String path) {
        return supabase.delete()
                .uri("/storage/v1/object/" + bucket + "/" + path)
                .retrieve()
                .toBodilessEntity()
                .then();
    }
}
