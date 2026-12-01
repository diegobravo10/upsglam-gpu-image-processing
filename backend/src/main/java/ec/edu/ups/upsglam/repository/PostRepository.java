package ec.edu.ups.upsglam.repository;

import ec.edu.ups.upsglam.domain.Rows;
import io.r2dbc.spi.Row;
import org.springframework.r2dbc.core.DatabaseClient;
import org.springframework.stereotype.Repository;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

import java.util.UUID;

@Repository
public class PostRepository {

    private static final String SELECT = """
            select p.id, p.user_id, p.processing_id, p.caption, p.image_path, p.visibility,
                   p.like_count, p.comment_count, p.created_at,
                   pr.username as author_username,
                   pr.display_name as author_display_name,
                   pr.avatar_url as author_avatar_url,
                   exists(select 1 from public.likes l where l.post_id = p.id and l.user_id = :viewer) as liked_by_me,
                   exists(select 1 from public.saves s where s.post_id = p.id and s.user_id = :viewer3) as saved_by_me,
                   exists(select 1 from public.follows fo where fo.following_id = p.user_id
                          and fo.follower_id = :viewer4) as following_author,
                   q.filter_code, f.name as filter_name, q.width, q.height,
                   q.block::text as block, q.grid::text as grid, q.kernel_launches, q.total_threads,
                   q.gpu_time_ms, q.h2d_ms, q.d2h_ms, q.launch_details::text as launch_details,
                   mi.id as mission_id, mi.title as mission_title, mi.icon as mission_icon
            from public.posts p
            join public.profiles pr on pr.id = p.user_id
            left join public.processing_requests q on q.id = p.processing_id
            left join public.filters f on f.code = q.filter_code
            left join public.missions mi on mi.id = p.mission_id
            """;

    private final DatabaseClient db;

    public PostRepository(DatabaseClient db) {
        this.db = db;
    }

    public Mono<UUID> insert(UUID userId, UUID processingId, String caption,
                             String imagePath, String visibility, UUID missionId) {
        return Binds.opt(Binds.opt(db.sql("""
                        insert into public.posts (user_id, processing_id, caption, image_path, visibility, mission_id)
                        values (:user_id, :processing_id, :caption, :image_path, :visibility, :mission_id)
                        returning id
                        """), "caption", caption, String.class), "mission_id", missionId, UUID.class)
                .bind("user_id", userId)
                .bind("processing_id", processingId)
                .bind("image_path", imagePath)
                .bind("visibility", visibility)
                .map((row, meta) -> row.get("id", UUID.class))
                .one();
    }

    /** Inicio: mis publicaciones y las de las personas que sigo. */
    public Flux<Rows.PostRow> feed(UUID viewer, int limit, int offset) {
        return viewer(db.sql(SELECT + """
                where (p.user_id = :viewer2 or (p.visibility = 'public' and p.user_id in (
                    select following_id from public.follows where follower_id = :viewer5)))
                order by p.created_at desc
                limit :limit offset :offset
                """), viewer)
                .bind("viewer5", viewer)
                .bind("limit", limit)
                .bind("offset", offset)
                .map((row, meta) -> map(row))
                .all();
    }

    /** Explorar: todas las publicaciones públicas de otras personas, las más populares primero. */
    public Flux<Rows.PostRow> explore(UUID viewer, int limit, int offset) {
        return viewer(db.sql(SELECT + """
                where p.visibility = 'public' and p.user_id <> :viewer2
                order by (p.like_count * 2 + p.comment_count) desc, p.created_at desc
                limit :limit offset :offset
                """), viewer)
                .bind("limit", limit)
                .bind("offset", offset)
                .map((row, meta) -> map(row))
                .all();
    }

    /** Publicaciones que guardé. */
    public Flux<Rows.PostRow> saved(UUID viewer, int limit, int offset) {
        return viewer(db.sql(SELECT + """
                join public.saves sv on sv.post_id = p.id and sv.user_id = :viewer5
                where (p.visibility = 'public' or p.user_id = :viewer2)
                order by sv.created_at desc
                limit :limit offset :offset
                """), viewer)
                .bind("viewer5", viewer)
                .bind("limit", limit)
                .bind("offset", offset)
                .map((row, meta) -> map(row))
                .all();
    }

    public Mono<Long> save(UUID postId, UUID userId) {
        return db.sql("""
                        insert into public.saves (user_id, post_id) values (:user_id, :post_id)
                        on conflict do nothing
                        """)
                .bind("user_id", userId)
                .bind("post_id", postId)
                .fetch().rowsUpdated();
    }

    public Mono<Long> unsave(UUID postId, UUID userId) {
        return db.sql("delete from public.saves where user_id = :user_id and post_id = :post_id")
                .bind("user_id", userId)
                .bind("post_id", postId)
                .fetch().rowsUpdated();
    }

    /** Enlaza los parámetros del espectador usados por SELECT (likes, guardados, seguidos, visibilidad). */
    private static DatabaseClient.GenericExecuteSpec viewer(DatabaseClient.GenericExecuteSpec spec, UUID viewer) {
        return spec.bind("viewer", viewer)
                .bind("viewer2", viewer)
                .bind("viewer3", viewer)
                .bind("viewer4", viewer);
    }

    public Flux<Rows.PostRow> byUser(UUID userId, UUID viewer, int limit, int offset) {
        return viewer(db.sql(SELECT + """
                where p.user_id = :author and (p.visibility = 'public' or p.user_id = :viewer2)
                order by p.created_at desc
                limit :limit offset :offset
                """), viewer)
                .bind("author", userId)
                .bind("limit", limit)
                .bind("offset", offset)
                .map((row, meta) -> map(row))
                .all();
    }

    public Mono<Rows.PostRow> findById(UUID id, UUID viewer) {
        return viewer(db.sql(SELECT + " where p.id = :id and (p.visibility = 'public' or p.user_id = :viewer2)"), viewer)
                .bind("id", id)
                .map((row, meta) -> map(row))
                .one();
    }

    public Mono<Boolean> isVisible(UUID id, UUID viewer) {
        return db.sql("""
                        select exists(
                            select 1 from public.posts
                            where id = :id and (visibility = 'public' or user_id = :viewer)
                        ) as e
                        """)
                .bind("id", id)
                .bind("viewer", viewer)
                .map((row, meta) -> Boolean.TRUE.equals(row.get("e", Boolean.class)))
                .one();
    }

    public Mono<Long> update(UUID id, UUID userId, String caption, String visibility) {
        return Binds.opt(db.sql("""
                        update public.posts
                        set caption = :caption, visibility = :visibility
                        where id = :id and user_id = :user_id
                        """), "caption", caption, String.class)
                .bind("id", id)
                .bind("user_id", userId)
                .bind("visibility", visibility)
                .fetch().rowsUpdated();
    }

    public Mono<Long> delete(UUID id, UUID userId) {
        return db.sql("delete from public.posts where id = :id and user_id = :user_id")
                .bind("id", id)
                .bind("user_id", userId)
                .fetch().rowsUpdated();
    }

    public Mono<String> imagePathOf(UUID id) {
        return db.sql("select image_path from public.posts where id = :id")
                .bind("id", id)
                .map((row, meta) -> row.get("image_path", String.class))
                .one();
    }

    private static Rows.PostRow map(Row row) {
        return new Rows.PostRow(
                row.get("id", UUID.class),
                row.get("user_id", UUID.class),
                row.get("processing_id", UUID.class),
                row.get("caption", String.class),
                row.get("image_path", String.class),
                row.get("visibility", String.class),
                nz(row.get("like_count", Integer.class)),
                nz(row.get("comment_count", Integer.class)),
                row.get("created_at", java.time.OffsetDateTime.class),
                row.get("author_username", String.class),
                row.get("author_display_name", String.class),
                row.get("author_avatar_url", String.class),
                Boolean.TRUE.equals(row.get("liked_by_me", Boolean.class)),
                Boolean.TRUE.equals(row.get("saved_by_me", Boolean.class)),
                Boolean.TRUE.equals(row.get("following_author", Boolean.class)),
                gpu(row),
                row.get("mission_id", UUID.class),
                row.get("mission_title", String.class),
                row.get("mission_icon", String.class));
    }

    /** "Huella GPU" del post: cómo se procesó la imagen publicada (null si no hay métricas). */
    public static Rows.GpuTrace gpu(Row row) {
        String filter = row.get("filter_code", String.class);
        if (filter == null) {
            return null;
        }
        return new Rows.GpuTrace(
                filter,
                row.get("filter_name", String.class),
                row.get("width", Integer.class),
                row.get("height", Integer.class),
                row.get("block", String.class),
                row.get("grid", String.class),
                row.get("kernel_launches", Integer.class),
                row.get("total_threads", Long.class),
                toDouble(row.get("gpu_time_ms", java.math.BigDecimal.class)),
                toDouble(row.get("h2d_ms", java.math.BigDecimal.class)),
                toDouble(row.get("d2h_ms", java.math.BigDecimal.class)),
                row.get("launch_details", String.class));
    }

    private static Double toDouble(java.math.BigDecimal value) {
        return value == null ? null : value.doubleValue();
    }

    private static int nz(Integer value) {
        return value == null ? 0 : value;
    }
}
