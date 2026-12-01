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
                   exists(select 1 from public.likes l where l.post_id = p.id and l.user_id = :viewer) as liked_by_me
            from public.posts p
            join public.profiles pr on pr.id = p.user_id
            """;

    private final DatabaseClient db;

    public PostRepository(DatabaseClient db) {
        this.db = db;
    }

    public Mono<UUID> insert(UUID userId, UUID processingId, String caption,
                             String imagePath, String visibility) {
        return db.sql("""
                        insert into public.posts (user_id, processing_id, caption, image_path, visibility)
                        values (:user_id, :processing_id, :caption, :image_path, :visibility)
                        returning id
                        """)
                .bind("user_id", userId)
                .bind("processing_id", processingId)
                .bind("caption", caption)
                .bind("image_path", imagePath)
                .bind("visibility", visibility)
                .map((row, meta) -> row.get("id", UUID.class))
                .one();
    }

    public Flux<Rows.PostRow> feed(UUID viewer, int limit, int offset) {
        return db.sql(SELECT + """
                where (p.visibility = 'public' or p.user_id = :viewer2)
                order by p.created_at desc
                limit :limit offset :offset
                """)
                .bind("viewer", viewer)
                .bind("viewer2", viewer)
                .bind("limit", limit)
                .bind("offset", offset)
                .map((row, meta) -> map(row))
                .all();
    }

    public Flux<Rows.PostRow> byUser(UUID userId, UUID viewer, int limit, int offset) {
        return db.sql(SELECT + """
                where p.user_id = :author and (p.visibility = 'public' or p.user_id = :viewer2)
                order by p.created_at desc
                limit :limit offset :offset
                """)
                .bind("viewer", viewer)
                .bind("viewer2", viewer)
                .bind("author", userId)
                .bind("limit", limit)
                .bind("offset", offset)
                .map((row, meta) -> map(row))
                .all();
    }

    public Mono<Rows.PostRow> findById(UUID id, UUID viewer) {
        return db.sql(SELECT + " where p.id = :id and (p.visibility = 'public' or p.user_id = :viewer2)")
                .bind("viewer", viewer)
                .bind("viewer2", viewer)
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
        return db.sql("""
                        update public.posts
                        set caption = :caption, visibility = :visibility
                        where id = :id and user_id = :user_id
                        """)
                .bind("id", id)
                .bind("user_id", userId)
                .bind("caption", caption)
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
                Boolean.TRUE.equals(row.get("liked_by_me", Boolean.class)));
    }

    private static int nz(Integer value) {
        return value == null ? 0 : value;
    }
}
