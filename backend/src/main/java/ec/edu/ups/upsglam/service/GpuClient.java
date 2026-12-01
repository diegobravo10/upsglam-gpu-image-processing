package ec.edu.ups.upsglam.service;

import com.fasterxml.jackson.databind.JsonNode;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.core.io.ByteArrayResource;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.client.MultipartBodyBuilder;
import org.springframework.stereotype.Service;
import org.springframework.web.reactive.function.BodyInserters;
import org.springframework.web.reactive.function.client.WebClient;
import reactor.core.publisher.Mono;

@Service
public class GpuClient {

    private final WebClient gpu;

    public GpuClient(@Qualifier("gpuWebClient") WebClient gpu) {
        this.gpu = gpu;
    }

    public Mono<JsonNode> process(byte[] image, String contentType, String filename,
                                  String filter, String paramsJson, String requestId,
                                  String userId, String outputFormat) {
        MultipartBodyBuilder body = new MultipartBodyBuilder();
        body.part("image", new NamedResource(image, filename))
                .contentType(MediaType.parseMediaType(
                        contentType == null || contentType.isBlank() ? MediaType.APPLICATION_OCTET_STREAM_VALUE : contentType));
        body.part("filter", filter);
        body.part("params", paramsJson == null ? "{}" : paramsJson);
        body.part("request_id", requestId);
        body.part("user_id", userId);
        body.part("output_format", outputFormat == null ? "png" : outputFormat);

        return gpu.post().uri("/process")
                .contentType(MediaType.MULTIPART_FORM_DATA)
                .body(BodyInserters.fromMultipartData(body.build()))
                .exchangeToMono(resp -> {
                    if (resp.statusCode().is2xxSuccessful()) {
                        return resp.bodyToMono(JsonNode.class);
                    }
                    HttpStatus effective = effectiveStatus(resp.statusCode());
                    String message = "GPU /process devolvió " + resp.statusCode();
                    return resp.bodyToMono(JsonNode.class)
                            .onErrorResume(e -> Mono.empty())
                            .flatMap(json -> Mono.<JsonNode>error(new GpuException(effective, json, message)))
                            .switchIfEmpty(Mono.<JsonNode>error(new GpuException(effective, null, message)));
                });
    }

    public Mono<ImageResult> result(String requestId) {
        return gpu.get().uri("/tasks/{id}/result", requestId)
                .exchangeToMono(resp -> {
                    if (!resp.statusCode().is2xxSuccessful()) {
                        HttpStatus effective = effectiveStatus(resp.statusCode());
                        String message = "GPU /result devolvió " + resp.statusCode();
                        return resp.bodyToMono(JsonNode.class)
                                .onErrorResume(e -> Mono.empty())
                                .flatMap(json -> Mono.<ImageResult>error(new GpuException(effective, json, message)))
                                .switchIfEmpty(Mono.<ImageResult>error(new GpuException(effective, null, message)));
                    }
                    String contentType = resp.headers().contentType()
                            .map(MediaType::toString)
                            .orElse(MediaType.IMAGE_PNG_VALUE);
                    return resp.bodyToMono(byte[].class)
                            .map(bytes -> new ImageResult(bytes, contentType));
                });
    }

    public Mono<Void> delete(String requestId) {
        return gpu.delete().uri("/tasks/{id}", requestId)
                .retrieve().toBodilessEntity().then();
    }

    private static HttpStatus effectiveStatus(org.springframework.http.HttpStatusCode code) {
        HttpStatus resolved = HttpStatus.resolve(code.value());
        return resolved != null ? resolved : HttpStatus.BAD_GATEWAY;
    }

    public record ImageResult(byte[] data, String contentType) {
    }

    private static final class NamedResource extends ByteArrayResource {

        private final String filename;

        NamedResource(byte[] data, String filename) {
            super(data);
            this.filename = filename == null || filename.isBlank() ? "image.png" : filename;
        }

        @Override
        public String getFilename() {
            return filename;
        }
    }
}
