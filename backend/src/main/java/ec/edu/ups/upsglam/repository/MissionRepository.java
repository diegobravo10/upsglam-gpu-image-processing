package ec.edu.ups.upsglam.repository;

import io.r2dbc.spi.Row;
import org.springframework.r2dbc.core.DatabaseClient;
import org.springframework.stereotype.Repository;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

import java.time.OffsetDateTime;
import java.util.UUID;

/** Misiones Universitarias (tablas de supabase/missions.sql). */
@Repository
public class MissionRepository {

    private final DatabaseClient db;

    public MissionRepository(DatabaseClient db) {
        this.db = db;
    }

    /** Misión + estado del usuario en el período vigente (null = disponible). */
    public record MissionRow(UUID id, String code, String title, String description, int xp, String kind,
                             String icon, String requiredFilter, String requiredFilterName, String place,
                             OffsetDateTime endsAt, String status, UUID postId, OffsetDateTime completedAt) {
    }

    public record CompletionRow(int xpGained, int totalXp) {
    }

    private static final String SELECT = """
            select m.id, m.code, m.title, m.description, m.xp, m.kind, m.icon, m.required_filter,
                   f.name as filter_name, m.place, m.ends_at,
                   um.status, um.post_id, um.completed_at
            from public.missions m
            left join public.filters f on f.code = m.required_filter
            left join public.user_missions um
                   on um.mission_id = m.id and um.user_id = :me
                  and um.period_key = public.mission_period_key(m.kind)
            where m.active and m.starts_at <= now() and (m.ends_at is null or m.ends_at > now())
            """;

    public Flux<MissionRow> forUser(UUID me) {
        return db.sql(SELECT + " order by m.sort_order")
                .bind("me", me)
                .map((row, meta) -> map(row))
                .all();
    }

    public Mono<MissionRow> forUser(UUID me, UUID missionId) {
        return db.sql(SELECT + " and m.id = :id")
                .bind("me", me).bind("id", missionId)
                .map((row, meta) -> map(row))
                .one();
    }

    /** Marca la misión como "En progreso" en el período vigente (idempotente). */
    public Mono<Long> participate(UUID me, UUID missionId) {
        return db.sql("""
                        insert into public.user_missions (user_id, mission_id, period_key)
                        select :me, m.id, public.mission_period_key(m.kind)
                        from public.missions m where m.id = :id and m.active
                        on conflict (user_id, mission_id, period_key) do nothing
                        """)
                .bind("me", me).bind("id", missionId)
                .fetch().rowsUpdated();
    }

    /** Completa la misión y suma XP en una sola transacción (función complete_mission). */
    public Mono<CompletionRow> complete(UUID me, UUID missionId, UUID postId) {
        return db.sql("select xp_gained, total_xp from public.complete_mission(:me, :mission, :post)")
                .bind("me", me).bind("mission", missionId).bind("post", postId)
                .map((row, meta) -> new CompletionRow(nz(row.get("xp_gained", Integer.class)),
                        nz(row.get("total_xp", Integer.class))))
                .one();
    }

    public Mono<Integer> xp(UUID me) {
        return db.sql("select xp from public.profiles where id = :me")
                .bind("me", me)
                .map((row, meta) -> nz(row.get("xp", Integer.class)))
                .one();
    }

    public Mono<Long> completedCount(UUID me) {
        return db.sql("select count(*) as n from public.user_missions where user_id = :me and status = 'COMPLETED'")
                .bind("me", me)
                .map((row, meta) -> {
                    Long n = row.get("n", Long.class);
                    return n == null ? 0L : n;
                })
                .one();
    }

    private static MissionRow map(Row row) {
        return new MissionRow(
                row.get("id", UUID.class), row.get("code", String.class), row.get("title", String.class),
                row.get("description", String.class), nz(row.get("xp", Integer.class)),
                row.get("kind", String.class), row.get("icon", String.class),
                row.get("required_filter", String.class), row.get("filter_name", String.class),
                row.get("place", String.class), row.get("ends_at", OffsetDateTime.class),
                row.get("status", String.class), row.get("post_id", UUID.class),
                row.get("completed_at", OffsetDateTime.class));
    }

    private static int nz(Integer v) {
        return v == null ? 0 : v;
    }
}
