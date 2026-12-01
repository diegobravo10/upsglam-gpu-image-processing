package ec.edu.ups.upsglam.web;

import ec.edu.ups.upsglam.dto.Dtos;
import ec.edu.ups.upsglam.service.ProfileService;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import reactor.core.publisher.Mono;

@RestController
@RequestMapping("/api")
public class ProfileController {

    private final ProfileService profiles;

    public ProfileController(ProfileService profiles) {
        this.profiles = profiles;
    }

    @GetMapping("/me")
    public Mono<Dtos.ProfileDto> me(@AuthenticationPrincipal Jwt jwt) {
        return profiles.me(CurrentUser.id(jwt));
    }

    @PatchMapping("/me")
    public Mono<Dtos.ProfileDto> update(@AuthenticationPrincipal Jwt jwt,
                                        @RequestBody Dtos.UpdateProfileRequest request) {
        return profiles.update(CurrentUser.id(jwt), request);
    }

    @GetMapping("/users/{id}")
    public Mono<Dtos.ProfileDto> byId(@PathVariable String id) {
        return profiles.byId(CurrentUser.uuid(id, "id"));
    }
}
