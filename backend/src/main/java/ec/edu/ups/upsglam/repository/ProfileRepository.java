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
        // Solo se actualizan los campos enviados (null = conservar). R2DBC exige bindNull para nulos.
        DatabaseClient.GenericExecuteSpec spec = db.sql("""
                        update public.profiles
                        set display_name = coalesce(:display_name, display_name),
                            bio          = coalesce(:bio, bio),
                            avatar_url   = coalesce(:avatar_url, avatar_url)
                        where id = :id
                        """)
                .bind("id", id);
        spec = displayName == null ? spec.bindNull("display_name", String.class) : spec.bind("display_name", displayName);
        spec = bio == null ? spec.bindNull("bio", String.class) : spec.bind("bio", bio);
        spec = avatarUrl == null ? spec.bindNull("avatar_url", String.class) : spec.bind("avatar_url", avatarUrl);
        return spec.fetch().rowsUpdated().then();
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
