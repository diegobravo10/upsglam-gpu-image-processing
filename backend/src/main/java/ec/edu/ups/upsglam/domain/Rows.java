package ec.edu.ups.upsglam.domain;

import java.math.BigDecimal;
import java.time.OffsetDateTime;
import java.util.UUID;

/** Filas leídas de PostgreSQL (R2DBC). Los campos jsonb se manejan como String. */
public final class Rows {

    private Rows() {
    }

    public record FilterRow(
            String code,
            String name,
            String category,
            String description,
            boolean official,
            String paramsSchema,
            int sortOrder
    ) {
    }

    public record ProcessingRow(
            UUID id,
            UUID userId,
            String requestId,
            String filterCode,
            String filterName,
            String params,
            String status,
            String originalPath,
            String resultPath,
            String resultContentType,
            String inputFormat,
            Integer width,
            Integer height,
            String block,
            String grid,
            Integer kernelLaunches,
            Long totalThreads,
            BigDecimal gpuTimeMs,
            BigDecimal h2dMs,
            BigDecimal d2hMs,
            String launchDetails,
            String timings,
            String extra,
            String error,
            OffsetDateTime createdAt,
            OffsetDateTime finishedAt
    ) {
    }

    public record PostRow(
            UUID id,
            UUID userId,
            UUID processingId,
            String caption,
            String imagePath,
            String visibility,
            int likeCount,
            int commentCount,
            OffsetDateTime createdAt,
            String authorUsername,
            String authorDisplayName,
            String authorAvatarUrl,
            boolean likedByMe,
            boolean savedByMe,
            boolean followingAuthor,
            GpuTrace gpu,
            UUID missionId,
            String missionTitle,
            String missionIcon
    ) {
    }

    /** Métricas del procesamiento GPU que originó el post (block/grid/launches en JSON crudo). */
    public record GpuTrace(
            String filter,
            String filterName,
            Integer width,
            Integer height,
            String block,
            String grid,
            Integer kernelLaunches,
            Long totalThreads,
            Double gpuTimeMs,
            Double h2dMs,
            Double d2hMs,
            String launches
    ) {
    }

    public record CommentRow(
            UUID id,
            UUID postId,
            UUID userId,
            String body,
            OffsetDateTime createdAt,
            String authorUsername,
            String authorDisplayName,
            String authorAvatarUrl
    ) {
    }

    public record ProfileRow(
            UUID id,
            String username,
            String displayName,
            String avatarUrl,
            String bio,
            OffsetDateTime createdAt
    ) {
    }
}
