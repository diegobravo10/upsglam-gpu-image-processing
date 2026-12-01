package ec.edu.ups.upsglam.repository;

import ec.edu.ups.upsglam.domain.Rows;
import io.r2dbc.spi.Row;
import org.springframework.r2dbc.core.DatabaseClient;
import org.springframework.stereotype.Repository;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

import java.util.UUID;

@Repository
public class CommentRepository {

    private final DatabaseClient db;

    public CommentRepository(DatabaseClient db) {
        this.db = db;
    }

    public Mono<Rows.CommentRow> insert(UUID postId, UUID userId, String body) {
        return db.sql("""
                        insert into public.comments (post_id, user_id, body)
                        values (:post_id, :user_id, :body)
                        returning id, post_id, user_id, body, created_at,
                                  (select username from public.profiles where id = :user_id) as author_username,
                                  (select display_name from public.profiles where id = :user_id) as author_display_name,
                                  (select avatar_url from public.profiles where id = :user_id) as author_avatar_url
                        """)
                .bind("post_id", postId)
                .bind("user_id", userId)
                .bind("body", body)
                .map((row, meta) -> map(row))
                .one();
    }

    public Flux<Rows.CommentRow> list(UUID postId) {
        return db.sql("""
                        select c.id, c.post_id, c.user_id, c.body, c.created_at,
                               pr.username as author_username,
                               pr.display_name as author_display_name,
                               pr.avatar_url as author_avatar_url
                        from public.comments c
                        join public.profiles pr on pr.id = c.user_id
                        where c.post_id = :post_id
                        order by c.created_at asc
                        """)
                .bind("post_id", postId)
                .map((row, meta) -> map(row))
                .all();
    }

    public Mono<Long> delete(UUID id, UUID userId) {
        return db.sql("delete from public.comments where id = :id and user_id = :user_id")
                .bind("id", id)
                .bind("user_id", userId)
                .fetch().rowsUpdated();
    }

    private static Rows.CommentRow map(Row row) {
        return new Rows.CommentRow(
                row.get("id", UUID.class),
                row.get("post_id", UUID.class),
                row.get("user_id", UUID.class),
                row.get("body", String.class),
                row.get("created_at", java.time.OffsetDateTime.class),
                row.get("author_username", String.class),
                row.get("author_display_name", String.class),
                row.get("author_avatar_url", String.class));
    }
}
