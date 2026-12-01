package ec.edu.ups.upsglam.service;

import ec.edu.ups.upsglam.config.AppProperties;
import ec.edu.ups.upsglam.dto.SocialDtos;
import ec.edu.ups.upsglam.repository.PostRepository;
import ec.edu.ups.upsglam.repository.ProcessingRepository;
import ec.edu.ups.upsglam.repository.SocialRepository;
import ec.edu.ups.upsglam.repository.SocialRepository.UserRow;
import ec.edu.ups.upsglam.web.ApiException;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

@Service
public class SocialService {

    private final SocialRepository social;
    private final ProcessingRepository processing;
    private final PostRepository posts;
    private final StorageService storage;
    private final AppProperties props;

    public SocialService(SocialRepository social, ProcessingRepository processing, PostRepository posts,
                         StorageService storage, AppProperties props) {
        this.social = social;
        this.processing = processing;
        this.posts = posts;
        this.storage = storage;
        this.props = props;
    }

    // ------------------------------------------------------------------ usuarios
    public Flux<SocialDtos.UserSummaryDto> search(UUID me, String q) {
        String query = q == null ? "" : q.trim();
        if (query.isEmpty()) {
            return social.suggested(me, 20).map(SocialService::user);
        }
        if (query.length() > 60) {
            return Flux.error(bad("q excede 60 caracteres"));
        }
        return social.search(me, query.replace("%", "").replace("_", "\\_"), 30).map(SocialService::user);
    }

    public Mono<SocialDtos.UserProfileDto> profile(UUID me, UUID id) {
        return social.profile(me, id)
                .switchIfEmpty(Mono.error(new ApiException(HttpStatus.NOT_FOUND, "USER_NOT_FOUND",
                        "El usuario no existe")))
                .map(p -> new SocialDtos.UserProfileDto(p.id(), p.username(), p.displayName(), p.avatarUrl(),
                        p.bio(), (int) p.posts(), (int) p.followers(), (int) p.following(),
                        p.followedByMe(), p.followsMe(), p.id().equals(me), MissionService.level(p.xp())));
    }

    public Mono<SocialDtos.UserProfileDto> follow(UUID me, UUID id) {
        if (me.equals(id)) {
            return Mono.error(bad("No puedes seguirte a ti mismo"));
        }
        return requireUser(id).then(social.follow(me, id)).then(profile(me, id));
    }

    public Mono<SocialDtos.UserProfileDto> unfollow(UUID me, UUID id) {
        return social.unfollow(me, id).then(profile(me, id));
    }

    public Flux<SocialDtos.UserSummaryDto> connections(UUID me, UUID id, boolean followers) {
        return social.connections(me, id, followers).map(SocialService::user);
    }

    // ------------------------------------------------------------------ actividad
    public Flux<SocialDtos.ActivityDto> activity(UUID me) {
        return social.activity(me, 60).concatMap(a -> sign(a.postImagePath())
                .map(url -> new SocialDtos.ActivityDto(a.type(), user(a.actor()), a.postId(),
                        url.isEmpty() ? null : url, a.body(), a.createdAt())));
    }

    // ------------------------------------------------------------------ historias
    public Mono<SocialDtos.StoryGroupDto> createStory(UUID me, SocialDtos.CreateStoryRequest request) {
        if (request == null || request.processingId() == null || request.processingId().isBlank()) {
            return Mono.error(bad("processingId es obligatorio"));
        }
        UUID processingId = uuid(request.processingId(), "processingId");
        return processing.findByIdAndUser(processingId, me)
                .switchIfEmpty(Mono.error(new ApiException(HttpStatus.NOT_FOUND, "PROCESSING_NOT_FOUND",
                        "La solicitud de procesamiento no existe o es de otro usuario")))
                .flatMap(proc -> {
                    if (!"DONE".equals(proc.status()) || proc.resultPath() == null) {
                        return Mono.error(new ApiException(HttpStatus.CONFLICT, "RESULT_NOT_READY",
                                "La imagen aún no está procesada"));
                    }
                    return social.insertStory(me, processingId, proc.resultPath());
                })
                .then(stories(me).filter(SocialDtos.StoryGroupDto::me).next());
    }

    /** Historias agrupadas por persona: primero las mías, luego las no vistas, luego las vistas. */
    public Flux<SocialDtos.StoryGroupDto> stories(UUID me) {
        return social.activeStories(me)
                .concatMap(s -> sign(s.imagePath()).map(url -> Map.entry(s, url)))
                .collectList()
                .flatMapMany(list -> {
                    Map<UUID, List<Map.Entry<SocialRepository.StoryRow, String>>> byUser = new LinkedHashMap<>();
                    for (var e : list) {
                        byUser.computeIfAbsent(e.getKey().user().id(), k -> new ArrayList<>()).add(e);
                    }
                    List<SocialDtos.StoryGroupDto> groups = new ArrayList<>();
                    for (var entry : byUser.entrySet()) {
                        var items = entry.getValue();
                        UserRow u = items.get(0).getKey().user();
                        boolean mine = u.id().equals(me);
                        List<SocialDtos.StoryDto> stories = items.stream().map(e -> {
                            var s = e.getKey();
                            return new SocialDtos.StoryDto(s.id(), e.getValue(), s.createdAt(), s.expiresAt(),
                                    s.seen() || mine, mine ? (int) s.views() : 0, PostService.gpuDto(s.gpu()));
                        }).toList();
                        boolean allSeen = stories.stream().allMatch(SocialDtos.StoryDto::seen);
                        groups.add(new SocialDtos.StoryGroupDto(user(u), mine, allSeen, stories));
                    }
                    groups.sort((a, b) -> {
                        if (a.me() != b.me()) {
                            return a.me() ? -1 : 1;
                        }
                        if (a.allSeen() != b.allSeen()) {
                            return a.allSeen() ? 1 : -1;
                        }
                        return 0;
                    });
                    return Flux.fromIterable(groups);
                });
    }

    public Mono<Void> viewStory(UUID me, UUID storyId) {
        return social.markStoryViewed(storyId, me).then();
    }

    public Mono<Void> deleteStory(UUID me, UUID storyId) {
        return social.deleteStory(storyId, me).flatMap(n -> n > 0 ? Mono.<Void>empty()
                : Mono.error(new ApiException(HttpStatus.NOT_FOUND, "STORY_NOT_FOUND",
                "La historia no existe o no es tuya")));
    }

    // ------------------------------------------------------------------ chats
    public Flux<SocialDtos.ChatDto> chats(UUID me) {
        return social.chats(me).map(SocialService::chat);
    }

    /** Abre (o crea) la conversación 1:1 con {@code userId}. */
    public Mono<SocialDtos.ChatDto> openChat(UUID me, SocialDtos.OpenChatRequest request) {
        if (request == null || request.userId() == null) {
            return Mono.error(bad("userId es obligatorio"));
        }
        UUID other = uuid(request.userId(), "userId");
        if (other.equals(me)) {
            return Mono.error(bad("No puedes escribirte a ti mismo"));
        }
        return requireUser(other)
                .then(social.findDirectChat(me, other).switchIfEmpty(social.createDirectChat(me, other)))
                .flatMap(id -> social.chat(me, id))
                .map(SocialService::chat);
    }

    public Flux<SocialDtos.MessageDto> messages(UUID me, UUID chatId, int limit) {
        int safe = Math.min(Math.max(limit, 1), 200);
        return requireMember(chatId, me)
                .thenMany(social.messages(chatId, safe).collectList()
                        .flatMapMany(list -> {
                            List<SocialRepository.MessageRow> asc = new ArrayList<>(list);
                            java.util.Collections.reverse(asc);
                            return Flux.fromIterable(asc);
                        }))
                .concatMap(this::message);
    }

    public Mono<SocialDtos.MessageDto> send(UUID me, UUID chatId, SocialDtos.SendMessageRequest request) {
        String body = request == null || request.body() == null ? null : request.body().trim();
        if (body != null && body.isEmpty()) {
            body = null;
        }
        UUID postId = request == null || request.postId() == null || request.postId().isBlank()
                ? null : uuid(request.postId(), "postId");
        if (body == null && postId == null) {
            return Mono.error(bad("El mensaje está vacío"));
        }
        if (body != null && body.length() > 2000) {
            return Mono.error(bad("El mensaje excede 2000 caracteres"));
        }
        final String text = body;
        Mono<Boolean> postOk = postId == null ? Mono.just(true) : posts.isVisible(postId, me);
        return requireMember(chatId, me)
                .then(postOk)
                .flatMap(ok -> ok ? social.insertMessage(chatId, me, text, postId)
                        : Mono.error(new ApiException(HttpStatus.NOT_FOUND, "POST_NOT_FOUND",
                        "La publicación no está disponible")))
                .flatMap(id -> social.markRead(chatId, me).then(social.message(id)))
                .flatMap(this::message);
    }

    public Mono<Void> markRead(UUID me, UUID chatId) {
        return requireMember(chatId, me).then(social.markRead(chatId, me)).then();
    }

    // ------------------------------------------------------------------ helpers
    private Mono<SocialDtos.MessageDto> message(SocialRepository.MessageRow m) {
        if (m.postId() == null) {
            return Mono.just(new SocialDtos.MessageDto(m.id(), m.conversationId(), m.senderId(), m.body(),
                    null, m.createdAt()));
        }
        return sign(m.postImagePath()).map(url -> new SocialDtos.MessageDto(m.id(), m.conversationId(),
                m.senderId(), m.body(),
                new SocialDtos.SharedPostDto(m.postId(), url.isEmpty() ? null : url, m.postAuthor(), m.postCaption()),
                m.createdAt()));
    }

    private Mono<String> sign(String path) {
        if (path == null || path.isBlank()) {
            return Mono.just("");
        }
        return storage.signedUrl(props.supabase().processedBucket(), path, props.supabase().signedUrlTtl())
                .onErrorReturn("")
                .defaultIfEmpty("");
    }

    private Mono<Void> requireUser(UUID id) {
        return social.exists(id).flatMap(e -> e ? Mono.<Void>empty()
                : Mono.error(new ApiException(HttpStatus.NOT_FOUND, "USER_NOT_FOUND", "El usuario no existe")));
    }

    private Mono<Void> requireMember(UUID chatId, UUID me) {
        return social.isMember(chatId, me).flatMap(m -> m ? Mono.<Void>empty()
                : Mono.error(new ApiException(HttpStatus.NOT_FOUND, "CHAT_NOT_FOUND",
                "La conversación no existe o no participas en ella")));
    }

    private static SocialDtos.UserSummaryDto user(UserRow u) {
        return new SocialDtos.UserSummaryDto(u.id(), u.username(), u.displayName(), u.avatarUrl(), u.followedByMe());
    }

    private static SocialDtos.ChatDto chat(SocialRepository.ChatRow c) {
        String last = c.lastBody() != null ? c.lastBody() : (c.lastPostId() != null ? "Compartió una publicación" : null);
        return new SocialDtos.ChatDto(c.id(), user(c.other()), last, c.lastSenderId(), c.lastMessageAt(), c.unread());
    }

    private static ApiException bad(String message) {
        return new ApiException(HttpStatus.BAD_REQUEST, "INVALID_BODY", message);
    }

    private static UUID uuid(String value, String field) {
        try {
            return UUID.fromString(value);
        } catch (IllegalArgumentException e) {
            throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_ID", field + " no es un UUID válido");
        }
    }
}
