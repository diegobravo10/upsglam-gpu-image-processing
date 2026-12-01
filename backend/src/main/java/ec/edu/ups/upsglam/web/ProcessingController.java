package ec.edu.ups.upsglam.web;

import ec.edu.ups.upsglam.dto.Dtos;
import ec.edu.ups.upsglam.service.ProcessingService;
import org.springframework.core.io.buffer.DataBufferUtils;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.http.codec.multipart.FilePart;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RequestPart;
import org.springframework.web.bind.annotation.RestController;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

@RestController
@RequestMapping("/api")
public class ProcessingController {

    private final ProcessingService processing;

    public ProcessingController(ProcessingService processing) {
        this.processing = processing;
    }

    @PostMapping(value = "/process", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public Mono<ResponseEntity<Dtos.ProcessingDto>> process(
            @AuthenticationPrincipal Jwt jwt,
            @RequestPart("image") FilePart image,
            @RequestPart("filter") String filter,
            @RequestPart(value = "params", required = false) String params,
            @RequestPart(value = "output_format", required = false) String outputFormat) {

        return readAll(image).flatMap(bytes -> processing.process(
                        CurrentUser.id(jwt), filter, params, outputFormat, bytes,
                        contentType(image), image.filename()))
                .map(ResponseEntity::ok);
    }

    @GetMapping("/requests/{id}")
    public Mono<Dtos.ProcessingDto> get(@AuthenticationPrincipal Jwt jwt, @PathVariable String id) {
        return processing.getRequest(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"));
    }

    @GetMapping("/me/history")
    public Flux<Dtos.ProcessingDto> history(
            @AuthenticationPrincipal Jwt jwt,
            @RequestParam(defaultValue = "20") int limit,
            @RequestParam(defaultValue = "0") int offset) {
        return processing.history(CurrentUser.id(jwt), limit, offset);
    }

    private static String contentType(FilePart part) {
        MediaType type = part.headers().getContentType();
        return type == null ? null : type.toString();
    }

    private static Mono<byte[]> readAll(FilePart part) {
        return DataBufferUtils.join(part.content()).map(buffer -> {
            try {
                byte[] bytes = new byte[buffer.readableByteCount()];
                buffer.read(bytes);
                return bytes;
            } finally {
                DataBufferUtils.release(buffer);
            }
        });
    }
}
