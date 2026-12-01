package ec.edu.ups.upsglam.dto;

import com.fasterxml.jackson.databind.JsonNode;

import java.time.OffsetDateTime;
import java.util.UUID;

/** DTOs de la API (records anidados). */
public final class Dtos {

    private Dtos() {
    }

    public record ApiError(String error, String message, String requestId) {
    }

    public record FilterDto(
            String code,
            String name,
            String category,
            String description,
            boolean official,
            JsonNode params,
            int sortOrder
    ) {
    }

    public record MetricsDto(
            Integer width,
            Integer height,
            JsonNode block,
            JsonNode grid,
            Integer kernelLaunches,
            Long totalThreads,
            Double gpuTimeMs,
            Double h2dMs,
            Double d2hMs,
            JsonNode launches,
            String status
    ) {
    }

    public record ProcessingDto(
            UUID id,
            String requestId,
            UUID userId,
            String filter,
            String filterName,
            JsonNode params,
            String status,
            String originalPath,
            String resultPath,
            MetricsDto metrics,
            JsonNode timings,
            JsonNode extra,
            JsonNode error,
            String originalUrl,
            String resultUrl,
            OffsetDateTime createdAt,
            OffsetDateTime finishedAt
    ) {
    }

    public record AuthorDto(String username, String displayName, String avatarUrl) {
    }

    public record PostDto(
            UUID id,
            UUID userId,
            UUID processingId,
            String caption,
            String imagePath,
            String imageUrl,
            String visibility,
            int likeCount,
            int commentCount,
            boolean likedByMe,
            boolean savedByMe,
            boolean followingAuthor,
            OffsetDateTime createdAt,
            AuthorDto author,
            GpuDto gpu,
            MissionDtos.MissionTagDto mission,
            MissionDtos.RewardDto reward
    ) {
    }

    /** "Huella GPU" de la publicación: cómo se procesó en la GPU la imagen que se ve. */
    public record GpuDto(
            String filter,
            String filterName,
            Integer width,
            Integer height,
            @com.fasterxml.jackson.annotation.JsonRawValue String block,
            @com.fasterxml.jackson.annotation.JsonRawValue String grid,
            Integer kernelLaunches,
            Long totalThreads,
            Double gpuTimeMs,
            Double h2dMs,
            Double d2hMs,
            @com.fasterxml.jackson.annotation.JsonRawValue String launches
    ) {
    }

    public record CommentDto(
            UUID id,
            UUID postId,
            UUID userId,
            String body,
            OffsetDateTime createdAt,
            AuthorDto author
    ) {
    }

    public record ProfileDto(
            UUID id,
            String username,
            String displayName,
            String avatarUrl,
            String bio,
            OffsetDateTime createdAt
    ) {
    }

    public record CreatePostRequest(String processingId, String caption, String visibility, String missionId) {
    }

    public record UpdatePostRequest(String caption, String visibility) {
    }

    public record CommentRequest(String body) {
    }

    public record UpdateProfileRequest(String displayName, String bio, String avatarUrl) {
    }
}
