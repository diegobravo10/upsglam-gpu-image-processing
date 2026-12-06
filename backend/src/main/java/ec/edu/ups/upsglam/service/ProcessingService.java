package ec.edu.ups.upsglam.service;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import ec.edu.ups.upsglam.config.AppProperties;
import ec.edu.ups.upsglam.domain.Rows;
import ec.edu.ups.upsglam.dto.Dtos;
import ec.edu.ups.upsglam.repository.FilterRepository;
import ec.edu.ups.upsglam.repository.ProcessingRepository;
import ec.edu.ups.upsglam.web.ApiException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

import java.math.BigDecimal;
import java.util.UUID;

@Service
public class ProcessingService {

    private static final Logger log = LoggerFactory.getLogger(ProcessingService.class);

    private final FilterRepository filters;
    private final ProcessingRepository processing;
    private final GpuClient gpu;
    private final StorageService storage;
    private final AppProperties props;
    private final ObjectMapper mapper;

    public ProcessingService(FilterRepository filters, ProcessingRepository processing,
                             GpuClient gpu, StorageService storage, AppProperties props,
                             ObjectMapper mapper) {
        this.filters = filters;
        this.processing = processing;
        this.gpu = gpu;
        this.storage = storage;
        this.props = props;
        this.mapper = mapper;
    }

    // ------------------------------------------------------------------ catálogo
    public Flux<Dtos.FilterDto> listFilters() {
        return filters.findAll().map(f -> new Dtos.FilterDto(
                f.code(), f.name(), f.category(), f.description(), f.official(),
                readTree(f.paramsSchema()), f.sortOrder()));
    }

    // ------------------------------------------------------------------ procesamiento
    public Mono<Dtos.ProcessingDto> process(UUID userId, String filter, String rawParams,
                                            String outputFormat, byte[] image,
                                            String contentType, String filename) {
        return Mono.defer(() -> {
            if (userId == null) {
                return Mono.error(new ApiException(HttpStatus.UNAUTHORIZED, "UNAUTHENTICATED", "Usuario no autenticado"));
            }
            if (image == null || image.length == 0) {
                return Mono.error(new ApiException(HttpStatus.BAD_REQUEST, "EMPTY_FILE", "La imagen está vacía"));
            }
            String format = normalizeFormat(outputFormat);
            String paramsJson = parseParams(rawParams).toString();
            String originalBucket = props.supabase().originalsBucket();
            String processedBucket = props.supabase().processedBucket();

            return filters.existsByCode(filter).flatMap(exists -> {
                if (!Boolean.TRUE.equals(exists)) {
                    return Mono.error(new ApiException(HttpStatus.BAD_REQUEST, "UNKNOWN_FILTER",
                            "Filtro desconocido '" + filter + "'"));
                }
                String requestId = newRequestId();
                String originalPath = userId + "/" + requestId + "." + extensionFor(contentType, filename);

                return processing.insertQueued(userId, requestId, filter, paramsJson, originalPath)
                        .flatMap(rowId -> storage.upload(originalBucket, originalPath, image, contentType)
                                .then(processing.markProcessing(rowId))
                                .then(gpu.process(image, contentType, filename, filter, paramsJson,
                                        requestId, userId.toString(), format))
                                .flatMap(task -> handleTask(userId, rowId, requestId, processedBucket, task))
                                .onErrorResume(ex -> fail(rowId, requestId, ex)));
            });
        });
    }

    private Mono<Dtos.ProcessingDto> handleTask(UUID userId, UUID rowId, String requestId,
                                                String processedBucket, JsonNode task) {
        String status = task.path("status").asText("FAILED");
        if (!"DONE".equals(status)) {
            JsonNode error = task.path("error");
            String message = error.path("message").asText("Fallo en el servicio GPU");
            HttpStatus mapped = "REJECTED".equals(status)
                    ? HttpStatus.SERVICE_UNAVAILABLE : HttpStatus.BAD_GATEWAY;
            return Mono.error(new GpuException(mapped, error, message));
        }

        JsonNode metrics = task.path("metrics");
        JsonNode timings = task.path("timings_ms");
        JsonNode extra = task.path("extra");
        JsonNode input = task.path("input");

        Integer width = intOrNull(metrics, "width");
        Integer height = intOrNull(metrics, "height");
        String block = jsonText(metrics.get("block"));
        String grid = jsonText(metrics.get("grid"));
        Integer kernelLaunches = intOrNull(metrics, "kernel_launches");
        Long totalThreads = longOrNull(metrics, "total_threads");
        BigDecimal gpuTime = decimalOrNull(metrics, "gpu_time_ms");
        BigDecimal h2d = decimalOrNull(metrics, "h2d_ms");
        BigDecimal d2h = decimalOrNull(metrics, "d2h_ms");
        String launchDetails = jsonText(metrics.get("launches"));
        String timingsJson = jsonText(timings);
        String extraJson = jsonText(extra);
        String inputFormat = input.path("format").asText(null);

        return gpu.result(requestId).flatMap(img -> {
            String ext = img.contentType() != null && img.contentType().contains("jpeg") ? ".jpg" : ".png";
            String resultPath = userId + "/" + requestId + ext;
            return storage.upload(processedBucket, resultPath, img.data(), img.contentType())
                    .then(processing.markDone(rowId, resultPath, img.contentType(), inputFormat,
                            width, height, block, grid, kernelLaunches, totalThreads,
                            gpuTime, h2d, d2h, launchDetails, timingsJson, extraJson));
        })
                .then(gpu.delete(requestId).onErrorResume(e -> Mono.empty()))
                .then(processing.findByIdAndUser(rowId, userId))
                .flatMap(this::toDto);
    }

    private Mono<Dtos.ProcessingDto> fail(UUID rowId, String requestId, Throwable ex) {
        HttpStatus http;
        String code;
        String message;
        String status = "FAILED";

        if (ex instanceof GpuException ge) {
            http = ge.status();
            code = ge.errorCode();
            message = ge.errorMessage();
            if (http == HttpStatus.SERVICE_UNAVAILABLE || http == HttpStatus.TOO_MANY_REQUESTS) {
                status = "REJECTED";
            }
        } else if (ex instanceof ApiException ae) {
            http = ae.status();
            code = ae.code();
            message = ae.getMessage();
            if (http == HttpStatus.SERVICE_UNAVAILABLE) {
                status = "REJECTED";
            }
        } else {
            http = HttpStatus.BAD_GATEWAY;
            code = "PROCESSING_ERROR";
            message = ex.getMessage() == null ? "Error procesando la imagen" : ex.getMessage();
        }

        log.warn("Procesamiento {} falló [{}]: {}", requestId, code, message);
        ApiException out = new ApiException(http, code, message, requestId);
        return processing.markFailed(rowId, status, code, message)
                .onErrorResume(e -> Mono.empty())
                .then(Mono.error(out));
    }

    // ------------------------------------------------------------------ consultas
    public Flux<Dtos.ProcessingDto> history(UUID userId, int limit, int offset) {
        int safeLimit = Math.min(Math.max(limit, 1), 100);
        int safeOffset = Math.max(offset, 0);
        return processing.history(userId, safeLimit, safeOffset).concatMap(this::toDto);
    }

    public Mono<Dtos.ProcessingDto> getRequest(UUID userId, UUID id) {
        return processing.findByIdAndUser(id, userId)
                .switchIfEmpty(Mono.error(new ApiException(HttpStatus.NOT_FOUND, "NOT_FOUND",
                        "Solicitud inexistente o de otro usuario")))
                .flatMap(this::toDto);
    }

    private Mono<Dtos.ProcessingDto> toDto(Rows.ProcessingRow r) {
        long ttl = props.supabase().signedUrlTtl();
        // Un archivo ausente en Storage (p. ej. una subida fallida) no debe romper el historial
        // completo: ese elemento se devuelve sin URL y el resto se sirve normalmente.
        Mono<String> original = storage.signedUrl(props.supabase().originalsBucket(), r.originalPath(), ttl)
                .onErrorResume(e -> missingFile(r.originalPath(), e))
                .defaultIfEmpty("");
        Mono<String> result = storage.signedUrl(props.supabase().processedBucket(), r.resultPath(), ttl)
                .onErrorResume(e -> missingFile(r.resultPath(), e))
                .defaultIfEmpty("");
        return Mono.zip(original, result).map(t -> new Dtos.ProcessingDto(
                r.id(), r.requestId(), r.userId(), r.filterCode(), r.filterName(),
                readTree(r.params()), r.status(), r.originalPath(), r.resultPath(),
                new Dtos.MetricsDto(
                        r.width(), r.height(), readTree(r.block()), readTree(r.grid()),
                        r.kernelLaunches(), r.totalThreads(),
                        doubleOrNull(r.gpuTimeMs()), doubleOrNull(r.h2dMs()), doubleOrNull(r.d2hMs()),
                        readTree(r.launchDetails()), r.status()),
                readTree(r.timings()), readTree(r.extra()), readTree(r.error()),
                t.getT1(), t.getT2(), r.createdAt(), r.finishedAt()));
    }

    // ------------------------------------------------------------------ helpers
    private static Mono<String> missingFile(String path, Throwable e) {
        log.warn("No se pudo firmar '{}': {}", path, e.getMessage());
        return Mono.just("");
    }

    private JsonNode parseParams(String raw) {
        try {
            JsonNode node = mapper.readTree(raw == null || raw.isBlank() ? "{}" : raw);
            if (node == null || !node.isObject()) {
                throw new ApiException(HttpStatus.UNPROCESSABLE_ENTITY, "INVALID_PARAMS",
                        "params debe ser un objeto JSON");
            }
            return node;
        } catch (ApiException e) {
            throw e;
        } catch (Exception e) {
            throw new ApiException(HttpStatus.UNPROCESSABLE_ENTITY, "INVALID_PARAMS",
                    "params no es JSON válido: " + e.getMessage());
        }
    }

    private static String normalizeFormat(String outputFormat) {
        if (outputFormat == null || outputFormat.isBlank()) {
            return "png";
        }
        String value = outputFormat.toLowerCase();
        if (!value.equals("png") && !value.equals("jpeg")) {
            throw new ApiException(HttpStatus.UNPROCESSABLE_ENTITY, "INVALID_PARAMS",
                    "output_format debe ser 'png' o 'jpeg'");
        }
        return value;
    }

    private static String newRequestId() {
        return UUID.randomUUID().toString().replace("-", "");
    }

    private static String extensionFor(String contentType, String filename) {
        String ct = contentType == null ? "" : contentType.toLowerCase();
        if (ct.contains("png")) {
            return "png";
        }
        if (ct.contains("jpeg") || ct.contains("jpg")) {
            return "jpg";
        }
        if (ct.contains("webp")) {
            return "webp";
        }
        if (filename != null) {
            int dot = filename.lastIndexOf('.');
            if (dot >= 0 && dot < filename.length() - 1) {
                String ext = filename.substring(dot + 1).toLowerCase();
                if (ext.matches("png|jpg|jpeg|webp")) {
                    return ext.equals("jpeg") ? "jpg" : ext;
                }
            }
        }
        return "png";
    }

    private JsonNode readTree(String json) {
        if (json == null || json.isBlank()) {
            return null;
        }
        try {
            return mapper.readTree(json);
        } catch (Exception e) {
            return null;
        }
    }

    private static String jsonText(JsonNode node) {
        return node == null || node.isNull() || node.isMissingNode() ? null : node.toString();
    }

    private static Integer intOrNull(JsonNode parent, String field) {
        JsonNode node = parent == null ? null : parent.get(field);
        return node != null && node.isNumber() ? node.asInt() : null;
    }

    private static Long longOrNull(JsonNode parent, String field) {
        JsonNode node = parent == null ? null : parent.get(field);
        return node != null && node.isNumber() ? node.asLong() : null;
    }

    private static BigDecimal decimalOrNull(JsonNode parent, String field) {
        JsonNode node = parent == null ? null : parent.get(field);
        return node != null && node.isNumber() ? node.decimalValue() : null;
    }

    private static Double doubleOrNull(BigDecimal value) {
        return value == null ? null : value.doubleValue();
    }
}
