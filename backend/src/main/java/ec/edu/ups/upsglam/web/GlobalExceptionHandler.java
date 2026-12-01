package ec.edu.ups.upsglam.web;

import ec.edu.ups.upsglam.dto.Dtos;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.bind.support.WebExchangeBindException;
import org.springframework.web.server.ResponseStatusException;
import reactor.core.publisher.Mono;

@RestControllerAdvice
public class GlobalExceptionHandler {

    private static final Logger log = LoggerFactory.getLogger(GlobalExceptionHandler.class);

    @ExceptionHandler(ApiException.class)
    public Mono<ResponseEntity<Dtos.ApiError>> handleApi(ApiException ex) {
        return Mono.just(ResponseEntity.status(ex.status())
                .body(new Dtos.ApiError(ex.code(), ex.getMessage(), ex.requestId())));
    }

    @ExceptionHandler(WebExchangeBindException.class)
    public Mono<ResponseEntity<Dtos.ApiError>> handleValidation(WebExchangeBindException ex) {
        return Mono.just(ResponseEntity.badRequest()
                .body(new Dtos.ApiError("INVALID_BODY", ex.getMessage(), null)));
    }

    @ExceptionHandler(ResponseStatusException.class)
    public Mono<ResponseEntity<Dtos.ApiError>> handleStatus(ResponseStatusException ex) {
        HttpStatus status = HttpStatus.resolve(ex.getStatusCode().value());
        return Mono.just(ResponseEntity.status(ex.getStatusCode())
                .body(new Dtos.ApiError(status == null ? "ERROR" : status.name(), ex.getReason(), null)));
    }

    @ExceptionHandler(Exception.class)
    public Mono<ResponseEntity<Dtos.ApiError>> handleGeneric(Exception ex) {
        log.error("Error no controlado", ex);
        return Mono.just(ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                .body(new Dtos.ApiError("INTERNAL_ERROR", "Error interno del servidor", null)));
    }
}
