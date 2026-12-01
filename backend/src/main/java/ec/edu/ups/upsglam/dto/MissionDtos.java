package ec.edu.ups.upsglam.dto;

import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;

/** DTOs de Misiones Universitarias. */
public final class MissionDtos {

    private MissionDtos() {
    }

    /** status: AVAILABLE | IN_PROGRESS | COMPLETED (en el período vigente). */
    public record MissionDto(UUID id, String code, String title, String description, int xp, String kind,
                             String icon, String requiredFilter, String requiredFilterName, String place,
                             OffsetDateTime endsAt, String status, UUID postId, OffsetDateTime completedAt) {
    }

    public record LevelDto(int level, String name, int xp, int levelXp, Integer nextLevelXp, String nextName) {
    }

    public record MissionBoardDto(LevelDto level, int completed, List<MissionDto> missions) {
    }

    /** Recompensa al publicar la foto de una misión. */
    public record RewardDto(UUID missionId, String missionTitle, int xpGained, LevelDto level, boolean leveledUp) {
    }

    /** Etiqueta de misión que muestra la publicación. */
    public record MissionTagDto(UUID id, String title, String icon) {
    }
}
