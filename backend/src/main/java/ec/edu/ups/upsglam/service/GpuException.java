package ec.edu.ups.upsglam.service;

import com.fasterxml.jackson.databind.JsonNode;
import org.springframework.http.HttpStatus;

public class GpuException extends RuntimeException {

    private final HttpStatus status;
    private final transient JsonNode body;

    public GpuException(HttpStatus status, JsonNode body, String message) {
        super(message);
        this.status = status;
        this.body = body;
    }

    public HttpStatus status() {
        return status;
    }

    public JsonNode body() {
        return body;
    }

    public String errorCode() {
        if (body != null && body.hasNonNull("error")) {
            return body.get("error").asText();
        }
        return "GPU_ERROR";
    }

    public String errorMessage() {
        if (body != null && body.hasNonNull("message")) {
            return body.get("message").asText();
        }
        return getMessage();
    }
}
