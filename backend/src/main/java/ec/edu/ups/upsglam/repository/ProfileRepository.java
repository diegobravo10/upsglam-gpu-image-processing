package ec.edu.ups.upsglam.repository;

import ec.edu.ups.upsglam.domain.Rows;
import io.r2dbc.spi.Row;
import org.springframework.r2dbc.core.DatabaseClient;
import org.springframework.stereotype.Repository;
import reactor.core.publisher.Mono;

import java.util.UUID;

@Repository
public class ProfileRepository {

    private final DatabaseClient db;

    public ProfileRepository(DatabaseClient db) {
        this.db = db;
    }

    public Mono<Rows.ProfileRow> findById(UUID id) {
        return db.sql("""
                        select id, username, display_name, avatar_url, bio, created_at
                        from public.profiles where id = :id
                        """)
                .bind("id", id)
                .map((row, meta) -> map(row))
                .one();
    }

    public Mono<Void> update(UUID id, String displayName, String bio, String avatarUrl) {
        return db.sql("""
                        update public.profiles
                        set display_name = :display_name, bio = :bio, avatar_url = :avatar_url
                        where id = :id
                        """)
                .bind("id", id)
                .bind("display_name", displayName)
                .bind("bio", bio)
                .bind("avatar_url", avatarUrl)
                .fetch().rowsUpdated().then();
    }

    private static Rows.ProfileRow map(Row row) {
        return new Rows.ProfileRow(
                row.get("id", UUID.class),
                row.get("username", String.class),
                row.get("display_name", String.class),
                row.get("avatar_url", String.class),
                row.get("bio", String.class),
                row.get("created_at", java.time.OffsetDateTime.class));
    }
}
