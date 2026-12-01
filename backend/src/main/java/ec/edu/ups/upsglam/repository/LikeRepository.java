package ec.edu.ups.upsglam.repository;

import org.springframework.r2dbc.core.DatabaseClient;
import org.springframework.stereotype.Repository;
import reactor.core.publisher.Mono;

import java.util.UUID;

@Repository
public class LikeRepository {

    private final DatabaseClient db;

    public LikeRepository(DatabaseClient db) {
        this.db = db;
    }

    public Mono<Long> add(UUID postId, UUID userId) {
        return db.sql("""
                        insert into public.likes (post_id, user_id)
                        values (:post_id, :user_id)
                        on conflict (post_id, user_id) do nothing
                        """)
                .bind("post_id", postId)
                .bind("user_id", userId)
                .fetch().rowsUpdated();
    }

    public Mono<Long> remove(UUID postId, UUID userId) {
        return db.sql("delete from public.likes where post_id = :post_id and user_id = :user_id")
                .bind("post_id", postId)
                .bind("user_id", userId)
                .fetch().rowsUpdated();
    }
}
