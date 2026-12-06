package ec.edu.ups.upsglam.service;

import ec.edu.ups.upsglam.config.AppProperties;
import ec.edu.ups.upsglam.domain.Rows;
import ec.edu.ups.upsglam.dto.Dtos;
import ec.edu.ups.upsglam.dto.MissionDtos;
import ec.edu.ups.upsglam.repository.CommentRepository;
import ec.edu.ups.upsglam.repository.LikeRepository;
import ec.edu.ups.upsglam.repository.PostRepository;
import ec.edu.ups.upsglam.repository.ProcessingRepository;
import ec.edu.ups.upsglam.web.ApiException;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

import java.util.UUID;

@Service
public class PostService {

    private final PostRepository posts;
    private final CommentRepository comments;
    private final LikeRepository likes;
    private final ProcessingRepository processing;
    private final StorageService storage;
    private final AppProperties props;
    private final MissionService missions;

    public PostService(PostRepository posts, CommentRepository comments, LikeRepository likes,
                       ProcessingRepository processing, StorageService storage, AppProperties props,
                       MissionService missions) {
        this.posts = posts;
        this.comments = comments;
        this.likes = likes;
        this.processing = processing;
        this.storage = storage;
        this.props = props;
        this.missions = missions;
    }

    // ------------------------------------------------------------------ publicaciones
    public Mono<Dtos.PostDto> create(UUID userId, Dtos.CreatePostRequest request) {
        return Mono.defer(() -> {
            if (request == null || request.processingId() == null || request.processingId().isBlank()) {
                return Mono.error(new ApiException(HttpStatus.BAD_REQUEST, "INVALID_BODY",
                        "processingId es obligatorio"));
            }
            UUID processingId = parseUuid(request.processingId(), "processingId");
            String visibility = normalizeVisibility(request.visibility());
            String caption = request.caption();
            UUID missionId = request.missionId() == null || request.missionId().isBlank()
                    ? null : parseUuid(request.missionId(), "missionId");
            if (caption != null && caption.length() > 2000) {
                return Mono.error(new ApiException(HttpStatus.UNPROCESSABLE_ENTITY, "INVALID_BODY",
                        "caption excede 2000 caracteres"));
            }
            return processing.findByIdAndUser(processingId, userId)
                    .switchIfEmpty(Mono.error(new ApiException(HttpStatus.NOT_FOUND, "PROCESSING_NOT_FOUND",
                            "La solicitud de procesamiento no existe o es de otro usuario")))
                    .flatMap(proc -> {
                        if (!"DONE".equals(proc.status()) || proc.resultPath() == null) {
                            return Mono.error(new ApiException(HttpStatus.CONFLICT, "RESULT_NOT_READY",
                                    "La imagen aún no está procesada (estado " + proc.status() + ")"));
                        }
                        if (missionId == null) {
                            return posts.insert(userId, processingId, caption, proc.resultPath(), visibility, null)
                                    .flatMap(postId -> posts.findById(postId, userId))
                                    .flatMap(this::toDto);
                        }
                        // Misión: validar antes de publicar, publicar asociada y otorgar XP (atómico en la BD)
                        return missions.checkEligible(userId, missionId, proc.filterCode())
                                .flatMap(mission -> posts.insert(userId, processingId, caption, proc.resultPath(),
                                                visibility, missionId)
                                        .flatMap(postId -> missions.complete(userId, mission, postId)
                                                .flatMap(reward -> posts.findById(postId, userId)
                                                        .flatMap(this::toDto)
                                                        .map(dto -> withReward(dto, reward)))));
                    });
        });
    }

    public Flux<Dtos.PostDto> feed(UUID userId, int limit, int offset) {
        return posts.feed(userId, clampLimit(limit), Math.max(offset, 0)).concatMap(this::toDto);
    }

    public Flux<Dtos.PostDto> explore(UUID userId, int limit, int offset) {
        return posts.explore(userId, clampLimit(limit), Math.max(offset, 0)).concatMap(this::toDto);
    }

    public Flux<Dtos.PostDto> saved(UUID userId, int limit, int offset) {
        return posts.saved(userId, clampLimit(limit), Math.max(offset, 0)).concatMap(this::toDto);
    }

    public Mono<Void> save(UUID userId, UUID postId) {
        return requireVisible(postId, userId).then(posts.save(postId, userId)).then();
    }

    public Mono<Void> unsave(UUID userId, UUID postId) {
        return posts.unsave(postId, userId).then();
    }

    public Flux<Dtos.PostDto> byUser(UUID userId, UUID authorId, int limit, int offset) {
        return posts.byUser(authorId, userId, clampLimit(limit), Math.max(offset, 0)).concatMap(this::toDto);
    }

    public Mono<Dtos.PostDto> get(UUID userId, UUID postId) {
        return posts.findById(postId, userId)
                .switchIfEmpty(Mono.error(new ApiException(HttpStatus.NOT_FOUND, "POST_NOT_FOUND",
                        "Publicación no disponible")))
                .flatMap(this::toDto);
    }

    public Mono<Dtos.PostDto> update(UUID userId, UUID postId, Dtos.UpdatePostRequest request) {
        String visibility = normalizeVisibility(request == null ? null : request.visibility());
        String caption = request == null ? null : request.caption();
        if (caption != null && caption.length() > 2000) {
            return Mono.error(new ApiException(HttpStatus.UNPROCESSABLE_ENTITY, "INVALID_BODY",
                    "caption excede 2000 caracteres"));
        }
        return posts.update(postId, userId, caption, visibility)
                .flatMap(updated -> updated > 0
                        ? posts.findById(postId, userId).flatMap(this::toDto)
                        : Mono.error(new ApiException(HttpStatus.NOT_FOUND, "POST_NOT_FOUND",
                        "Publicación inexistente o de otro usuario")));
    }

    public Mono<Void> delete(UUID userId, UUID postId) {
        return posts.delete(postId, userId)
                .flatMap(deleted -> deleted > 0
                        ? Mono.<Void>empty()
                        : Mono.<Void>error(new ApiException(HttpStatus.NOT_FOUND, "POST_NOT_FOUND",
                        "Publicación inexistente o de otro usuario")));
    }

    // ------------------------------------------------------------------ likes
    public Mono<Void> like(UUID userId, UUID postId) {
        return requireVisible(postId, userId).then(likes.add(postId, userId)).then();
    }

    public Mono<Void> unlike(UUID userId, UUID postId) {
        return requireVisible(postId, userId).then(likes.remove(postId, userId)).then();
    }

    // ------------------------------------------------------------------ comentarios
    public Flux<Dtos.CommentDto> comments(UUID userId, UUID postId) {
        return requireVisible(postId, userId)
                .thenMany(comments.list(postId))
                .map(this::toCommentDto);
    }

    public Mono<Dtos.CommentDto> addComment(UUID userId, UUID postId, Dtos.CommentRequest request) {
        return Mono.defer(() -> {
            String body = request == null ? null : request.body();
            if (body == null || body.isBlank()) {
                return Mono.error(new ApiException(HttpStatus.UNPROCESSABLE_ENTITY, "INVALID_BODY",
                        "El comentario no puede estar vacío"));
            }
            if (body.length() > 2000) {
                return Mono.error(new ApiException(HttpStatus.UNPROCESSABLE_ENTITY, "INVALID_BODY",
                        "El comentario excede 2000 caracteres"));
            }
            return requireVisible(postId, userId)
                    .then(comments.insert(postId, userId, body.trim()))
                    .map(this::toCommentDto);
        });
    }

    public Mono<Void> deleteComment(UUID userId, UUID commentId) {
        return comments.delete(commentId, userId)
                .flatMap(deleted -> deleted > 0
                        ? Mono.<Void>empty()
                        : Mono.<Void>error(new ApiException(HttpStatus.NOT_FOUND, "COMMENT_NOT_FOUND",
                        "Comentario inexistente o de otro usuario")));
    }

    // ------------------------------------------------------------------ helpers
    private Mono<Void> requireVisible(UUID postId, UUID viewer) {
        return posts.isVisible(postId, viewer)
                .flatMap(visible -> Boolean.TRUE.equals(visible)
                        ? Mono.<Void>empty()
                        : Mono.<Void>error(new ApiException(HttpStatus.NOT_FOUND, "POST_NOT_FOUND",
                        "Publicación no disponible")));
    }

    private Mono<Dtos.PostDto> toDto(Rows.PostRow row) {
        return storage.signedUrl(props.supabase().processedBucket(), row.imagePath(), props.supabase().signedUrlTtl())
                .onErrorReturn("")          // imagen ausente: no romper el feed completo
                .defaultIfEmpty("")
                .map(url -> new Dtos.PostDto(
                        row.id(), row.userId(), row.processingId(), row.caption(), row.imagePath(), url,
                        row.visibility(), row.likeCount(), row.commentCount(), row.likedByMe(),
                        row.savedByMe(), row.followingAuthor(), row.createdAt(), new Dtos.AuthorDto(
                        row.authorUsername(), row.authorDisplayName(), row.authorAvatarUrl()),
                        gpuDto(row.gpu()),
                        row.missionId() == null ? null
                                : new MissionDtos.MissionTagDto(row.missionId(), row.missionTitle(), row.missionIcon()),
                        null));
    }

    private static Dtos.PostDto withReward(Dtos.PostDto p, MissionDtos.RewardDto reward) {
        return new Dtos.PostDto(p.id(), p.userId(), p.processingId(), p.caption(), p.imagePath(), p.imageUrl(),
                p.visibility(), p.likeCount(), p.commentCount(), p.likedByMe(), p.savedByMe(),
                p.followingAuthor(), p.createdAt(), p.author(), p.gpu(), p.mission(), reward);
    }

    public static Dtos.GpuDto gpuDto(Rows.GpuTrace g) {
        if (g == null) {
            return null;
        }
        return new Dtos.GpuDto(g.filter(), g.filterName(), g.width(), g.height(), g.block(), g.grid(),
                g.kernelLaunches(), g.totalThreads(), g.gpuTimeMs(), g.h2dMs(), g.d2hMs(), g.launches());
    }

    private Dtos.CommentDto toCommentDto(Rows.CommentRow row) {
        return new Dtos.CommentDto(row.id(), row.postId(), row.userId(), row.body(), row.createdAt(),
                new Dtos.AuthorDto(row.authorUsername(), row.authorDisplayName(), row.authorAvatarUrl()));
    }

    private static String normalizeVisibility(String visibility) {
        if (visibility == null || visibility.isBlank()) {
            return "public";
        }
        String value = visibility.toLowerCase();
        if (!value.equals("public") && !value.equals("private")) {
            throw new ApiException(HttpStatus.UNPROCESSABLE_ENTITY, "INVALID_BODY",
                    "visibility debe ser 'public' o 'private'");
        }
        return value;
    }

    private static UUID parseUuid(String value, String field) {
        try {
            return UUID.fromString(value);
        } catch (IllegalArgumentException e) {
            throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_BODY", field + " no es un UUID válido");
        }
    }

    private static int clampLimit(int limit) {
        return Math.min(Math.max(limit, 1), 100);
    }
}
