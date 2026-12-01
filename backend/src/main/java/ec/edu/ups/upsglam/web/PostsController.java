package ec.edu.ups.upsglam.web;

import ec.edu.ups.upsglam.dto.Dtos;
import ec.edu.ups.upsglam.service.PostService;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

import java.util.UUID;

@RestController
@RequestMapping("/api")
public class PostsController {

    private final PostService posts;

    public PostsController(PostService posts) {
        this.posts = posts;
    }

    // ------------------------------------------------------------------ publicaciones
    @PostMapping("/posts")
    public Mono<ResponseEntity<Dtos.PostDto>> create(@AuthenticationPrincipal Jwt jwt,
                                                     @RequestBody Dtos.CreatePostRequest request) {
        return posts.create(CurrentUser.id(jwt), request)
                .map(body -> ResponseEntity.status(HttpStatus.CREATED).body(body));
    }

    @GetMapping("/feed")
    public Flux<Dtos.PostDto> feed(@AuthenticationPrincipal Jwt jwt,
                                   @RequestParam(defaultValue = "20") int limit,
                                   @RequestParam(defaultValue = "0") int offset) {
        return posts.feed(CurrentUser.id(jwt), limit, offset);
    }

    @GetMapping("/explore")
    public Flux<Dtos.PostDto> explore(@AuthenticationPrincipal Jwt jwt,
                                      @RequestParam(defaultValue = "30") int limit,
                                      @RequestParam(defaultValue = "0") int offset) {
        return posts.explore(CurrentUser.id(jwt), limit, offset);
    }

    @GetMapping("/me/saved")
    public Flux<Dtos.PostDto> saved(@AuthenticationPrincipal Jwt jwt,
                                    @RequestParam(defaultValue = "30") int limit,
                                    @RequestParam(defaultValue = "0") int offset) {
        return posts.saved(CurrentUser.id(jwt), limit, offset);
    }

    @PostMapping("/posts/{id}/save")
    public Mono<ResponseEntity<Void>> save(@AuthenticationPrincipal Jwt jwt, @PathVariable String id) {
        return posts.save(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"))
                .thenReturn(ResponseEntity.noContent().build());
    }

    @DeleteMapping("/posts/{id}/save")
    public Mono<ResponseEntity<Void>> unsave(@AuthenticationPrincipal Jwt jwt, @PathVariable String id) {
        return posts.unsave(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"))
                .thenReturn(ResponseEntity.noContent().build());
    }

    @GetMapping("/users/{id}/posts")
    public Flux<Dtos.PostDto> byUser(@AuthenticationPrincipal Jwt jwt,
                                     @PathVariable String id,
                                     @RequestParam(defaultValue = "20") int limit,
                                     @RequestParam(defaultValue = "0") int offset) {
        return posts.byUser(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"), limit, offset);
    }

    @GetMapping("/posts/{id}")
    public Mono<Dtos.PostDto> get(@AuthenticationPrincipal Jwt jwt, @PathVariable String id) {
        return posts.get(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"));
    }

    @PatchMapping("/posts/{id}")
    public Mono<Dtos.PostDto> update(@AuthenticationPrincipal Jwt jwt, @PathVariable String id,
                                     @RequestBody Dtos.UpdatePostRequest request) {
        return posts.update(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"), request);
    }

    @DeleteMapping("/posts/{id}")
    public Mono<ResponseEntity<Void>> delete(@AuthenticationPrincipal Jwt jwt, @PathVariable String id) {
        return posts.delete(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"))
                .thenReturn(ResponseEntity.noContent().build());
    }

    // ------------------------------------------------------------------ likes
    @PostMapping("/posts/{id}/likes")
    public Mono<ResponseEntity<Void>> like(@AuthenticationPrincipal Jwt jwt, @PathVariable String id) {
        return posts.like(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"))
                .thenReturn(ResponseEntity.noContent().build());
    }

    @DeleteMapping("/posts/{id}/likes")
    public Mono<ResponseEntity<Void>> unlike(@AuthenticationPrincipal Jwt jwt, @PathVariable String id) {
        return posts.unlike(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"))
                .thenReturn(ResponseEntity.noContent().build());
    }

    // ------------------------------------------------------------------ comentarios
    @GetMapping("/posts/{id}/comments")
    public Flux<Dtos.CommentDto> comments(@AuthenticationPrincipal Jwt jwt, @PathVariable String id) {
        return posts.comments(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"));
    }

    @PostMapping("/posts/{id}/comments")
    public Mono<ResponseEntity<Dtos.CommentDto>> addComment(@AuthenticationPrincipal Jwt jwt,
                                                            @PathVariable String id,
                                                            @RequestBody Dtos.CommentRequest request) {
        return posts.addComment(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"), request)
                .map(body -> ResponseEntity.status(HttpStatus.CREATED).body(body));
    }

    @DeleteMapping("/comments/{id}")
    public Mono<ResponseEntity<Void>> deleteComment(@AuthenticationPrincipal Jwt jwt, @PathVariable String id) {
        UUID commentId = CurrentUser.uuid(id, "id");
        return posts.deleteComment(CurrentUser.id(jwt), commentId)
                .thenReturn(ResponseEntity.noContent().build());
    }
}
