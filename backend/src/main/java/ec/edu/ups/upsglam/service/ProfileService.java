package ec.edu.ups.upsglam.service;

import ec.edu.ups.upsglam.domain.Rows;
import ec.edu.ups.upsglam.dto.Dtos;
import ec.edu.ups.upsglam.repository.ProfileRepository;
import ec.edu.ups.upsglam.web.ApiException;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import reactor.core.publisher.Mono;

import java.util.UUID;

@Service
public class ProfileService {

    private final ProfileRepository profiles;

    public ProfileService(ProfileRepository profiles) {
        this.profiles = profiles;
    }

    public Mono<Dtos.ProfileDto> me(UUID userId) {
        return profiles.findById(userId)
                .switchIfEmpty(Mono.error(new ApiException(HttpStatus.NOT_FOUND, "PROFILE_NOT_FOUND",
                        "No existe el perfil del usuario")))
                .map(this::toDto);
    }

    public Mono<Dtos.ProfileDto> byId(UUID id) {
        return me(id);
    }

    public Mono<Dtos.ProfileDto> update(UUID userId, Dtos.UpdateProfileRequest request) {
        String displayName = request == null ? null : request.displayName();
        String bio = request == null ? null : request.bio();
        String avatarUrl = request == null ? null : request.avatarUrl();
        if (displayName != null && displayName.length() > 120) {
            return Mono.error(new ApiException(HttpStatus.UNPROCESSABLE_ENTITY, "INVALID_BODY",
                    "display_name excede 120 caracteres"));
        }
        if (bio != null && bio.length() > 500) {
            return Mono.error(new ApiException(HttpStatus.UNPROCESSABLE_ENTITY, "INVALID_BODY",
                    "bio excede 500 caracteres"));
        }
        return profiles.update(userId, displayName, bio, avatarUrl).then(me(userId));
    }

    private Dtos.ProfileDto toDto(Rows.ProfileRow row) {
        return new Dtos.ProfileDto(row.id(), row.username(), row.displayName(),
                row.avatarUrl(), row.bio(), row.createdAt());
    }
}
