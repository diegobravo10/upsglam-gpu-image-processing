package ec.edu.ups.upsglam.service;

import ec.edu.ups.upsglam.dto.MissionDtos;
import ec.edu.ups.upsglam.repository.MissionRepository;
import ec.edu.ups.upsglam.web.ApiException;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import reactor.core.publisher.Mono;

import java.util.UUID;

@Service
public class MissionService {

    /** Niveles: umbral de XP y nombre. */
    private static final int[] LEVEL_XP = {0, 100, 300, 500, 1000, 2000};
    private static final String[] LEVEL_NAMES = {
            "Principiante", "Explorador", "Fotógrafo", "Creativo", "Embajador UPS", "Leyenda UPS"};

    private final MissionRepository missions;

    public MissionService(MissionRepository missions) {
        this.missions = missions;
    }

    // ------------------------------------------------------------------ niveles
    public static MissionDtos.LevelDto level(int xp) {
        int i = 0;
        while (i + 1 < LEVEL_XP.length && xp >= LEVEL_XP[i + 1]) {
            i++;
        }
        Integer next = i + 1 < LEVEL_XP.length ? LEVEL_XP[i + 1] : null;
        return new MissionDtos.LevelDto(i + 1, LEVEL_NAMES[i], xp, LEVEL_XP[i], next,
                next == null ? null : LEVEL_NAMES[i + 1]);
    }

    // ------------------------------------------------------------------ consultas
    public Mono<MissionDtos.MissionBoardDto> board(UUID me) {
        return Mono.zip(missions.xp(me).defaultIfEmpty(0), missions.completedCount(me).defaultIfEmpty(0L),
                        missions.forUser(me).map(MissionService::dto).collectList())
                .map(t -> new MissionDtos.MissionBoardDto(level(t.getT1()), t.getT2().intValue(), t.getT3()));
    }

    public Mono<MissionDtos.MissionDto> participate(UUID me, UUID missionId) {
        return missions.forUser(me, missionId)
                .switchIfEmpty(Mono.error(notFound()))
                .flatMap(m -> missions.participate(me, missionId).then(missions.forUser(me, missionId)))
                .map(MissionService::dto);
    }

    // ------------------------------------------------------------------ publicación con misión
    /**
     * Valida ANTES de publicar: la misión existe y está vigente, no fue completada en este período
     * y la foto usa el filtro requerido.
     */
    public Mono<MissionRepository.MissionRow> checkEligible(UUID me, UUID missionId, String usedFilter) {
        return missions.forUser(me, missionId)
                .switchIfEmpty(Mono.error(notFound()))
                .flatMap(m -> {
                    if ("COMPLETED".equals(m.status())) {
                        return Mono.error(new ApiException(HttpStatus.CONFLICT, "MISSION_ALREADY_COMPLETED",
                                "Ya completaste \"" + m.title() + "\" en este período"));
                    }
                    if (m.requiredFilter() != null && !m.requiredFilter().equals(usedFilter)) {
                        return Mono.error(new ApiException(HttpStatus.UNPROCESSABLE_ENTITY, "MISSION_FILTER_REQUIRED",
                                "Esta misión requiere el filtro " + (m.requiredFilterName() != null
                                        ? m.requiredFilterName() : m.requiredFilter())));
                    }
                    return Mono.just(m);
                });
    }

    /** Completa la misión (atómico en la BD) y arma la recompensa, incluido si subió de nivel. */
    public Mono<MissionDtos.RewardDto> complete(UUID me, MissionRepository.MissionRow mission, UUID postId) {
        return missions.complete(me, mission.id(), postId).map(c -> {
            MissionDtos.LevelDto before = level(c.totalXp() - c.xpGained());
            MissionDtos.LevelDto after = level(c.totalXp());
            return new MissionDtos.RewardDto(mission.id(), mission.title(), c.xpGained(), after,
                    after.level() > before.level());
        });
    }

    // ------------------------------------------------------------------ mapeo
    private static MissionDtos.MissionDto dto(MissionRepository.MissionRow m) {
        String status = m.status() == null ? "AVAILABLE" : m.status();
        return new MissionDtos.MissionDto(m.id(), m.code(), m.title(), m.description(), m.xp(), m.kind(),
                m.icon(), m.requiredFilter(), m.requiredFilterName(), m.place(), m.endsAt(), status,
                m.postId(), m.completedAt());
    }

    private static ApiException notFound() {
        return new ApiException(HttpStatus.NOT_FOUND, "MISSION_NOT_FOUND", "La misión no existe o ya no está vigente");
    }
}
