package ec.edu.ups.upsglam.web;

import ec.edu.ups.upsglam.dto.MissionDtos;
import ec.edu.ups.upsglam.service.MissionService;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import reactor.core.publisher.Mono;

/** Misiones Universitarias: tablero del usuario y participación. */
@RestController
@RequestMapping("/api/missions")
public class MissionController {

    private final MissionService missions;

    public MissionController(MissionService missions) {
        this.missions = missions;
    }

    @GetMapping
    public Mono<MissionDtos.MissionBoardDto> board(@AuthenticationPrincipal Jwt jwt) {
        return missions.board(CurrentUser.id(jwt));
    }

    @PostMapping("/{id}/participate")
    public Mono<MissionDtos.MissionDto> participate(@AuthenticationPrincipal Jwt jwt, @PathVariable String id) {
        return missions.participate(CurrentUser.id(jwt), CurrentUser.uuid(id, "id"));
    }
}
