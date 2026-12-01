package ec.edu.ups.upsglam.web;

import ec.edu.ups.upsglam.dto.SocialDtos;
import ec.edu.ups.upsglam.service.SocialService;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

/** Seguidores, búsqueda de personas, actividad, historias y mensajes directos. */
@RestController
@RequestMapping("/api")
public class SocialController {

    private final SocialService social;

    public SocialController(SocialService social) {
        this.social = social;
    }

    // ------------------------------------------------------------------ usuarios
    @GetMapping("/users/search")
    public Flux<SocialDtos.UserSummaryDto> search(@AuthenticationPrincipal Jwt jwt,
                                                  @RequestParam(defaultValue = "") String q) {
        return social.search(CurrentUser.id(jwt), q);
    }

    @GetMapping("/users/{id}")
    public Mono<SocialDtos.UserProfileDto> profile(@AuthenticationPrincipal Jwt jwt, @PathVariable String id) {
        return social.profile(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"));
    }

    @PostMapping("/users/{id}/follow")
    public Mono<SocialDtos.UserProfileDto> follow(@AuthenticationPrincipal Jwt jwt, @PathVariable String id) {
        return social.follow(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"));
    }

    @DeleteMapping("/users/{id}/follow")
    public Mono<SocialDtos.UserProfileDto> unfollow(@AuthenticationPrincipal Jwt jwt, @PathVariable String id) {
        return social.unfollow(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"));
    }

    @GetMapping("/users/{id}/followers")
    public Flux<SocialDtos.UserSummaryDto> followers(@AuthenticationPrincipal Jwt jwt, @PathVariable String id) {
        return social.connections(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"), true);
    }

    @GetMapping("/users/{id}/following")
    public Flux<SocialDtos.UserSummaryDto> following(@AuthenticationPrincipal Jwt jwt, @PathVariable String id) {
        return social.connections(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"), false);
    }

    // ------------------------------------------------------------------ actividad
    @GetMapping("/me/activity")
    public Flux<SocialDtos.ActivityDto> activity(@AuthenticationPrincipal Jwt jwt) {
        return social.activity(CurrentUser.id(jwt));
    }

    // ------------------------------------------------------------------ historias
    @GetMapping("/stories")
    public Flux<SocialDtos.StoryGroupDto> stories(@AuthenticationPrincipal Jwt jwt) {
        return social.stories(CurrentUser.id(jwt));
    }

    @PostMapping("/stories")
    public Mono<ResponseEntity<SocialDtos.StoryGroupDto>> createStory(
            @AuthenticationPrincipal Jwt jwt, @RequestBody SocialDtos.CreateStoryRequest request) {
        return social.createStory(CurrentUser.id(jwt), request)
                .map(body -> ResponseEntity.status(HttpStatus.CREATED).body(body));
    }

    @PostMapping("/stories/{id}/view")
    public Mono<ResponseEntity<Void>> viewStory(@AuthenticationPrincipal Jwt jwt, @PathVariable String id) {
        return social.viewStory(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"))
                .thenReturn(ResponseEntity.noContent().build());
    }

    @DeleteMapping("/stories/{id}")
    public Mono<ResponseEntity<Void>> deleteStory(@AuthenticationPrincipal Jwt jwt, @PathVariable String id) {
        return social.deleteStory(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"))
                .thenReturn(ResponseEntity.noContent().build());
    }

    // ------------------------------------------------------------------ chats
    @GetMapping("/chats")
    public Flux<SocialDtos.ChatDto> chats(@AuthenticationPrincipal Jwt jwt) {
        return social.chats(CurrentUser.id(jwt));
    }

    @PostMapping("/chats")
    public Mono<SocialDtos.ChatDto> openChat(@AuthenticationPrincipal Jwt jwt,
                                             @RequestBody SocialDtos.OpenChatRequest request) {
        return social.openChat(CurrentUser.id(jwt), request);
    }

    @GetMapping("/chats/{id}/messages")
    public Flux<SocialDtos.MessageDto> messages(@AuthenticationPrincipal Jwt jwt, @PathVariable String id,
                                                @RequestParam(defaultValue = "100") int limit) {
        return social.messages(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"), limit);
    }

    @PostMapping("/chats/{id}/messages")
    public Mono<ResponseEntity<SocialDtos.MessageDto>> send(@AuthenticationPrincipal Jwt jwt,
                                                            @PathVariable String id,
                                                            @RequestBody SocialDtos.SendMessageRequest request) {
        return social.send(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"), request)
                .map(body -> ResponseEntity.status(HttpStatus.CREATED).body(body));
    }

    @PostMapping("/chats/{id}/read")
    public Mono<ResponseEntity<Void>> read(@AuthenticationPrincipal Jwt jwt, @PathVariable String id) {
        return social.markRead(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"))
                .thenReturn(ResponseEntity.noContent().build());
    }
}
