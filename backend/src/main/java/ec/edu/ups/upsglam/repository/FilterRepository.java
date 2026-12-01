package ec.edu.ups.upsglam.repository;

import ec.edu.ups.upsglam.domain.Rows;
import org.springframework.r2dbc.core.DatabaseClient;
import org.springframework.stereotype.Repository;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

@Repository
public class FilterRepository {

    private final DatabaseClient db;

    public FilterRepository(DatabaseClient db) {
        this.db = db;
    }

    public Flux<Rows.FilterRow> findAll() {
        return db.sql("""
                        select code, name, category, description, official,
                               params_schema::text as params_schema, sort_order
                        from public.filters
                        order by sort_order
                        """)
                .map((row, meta) -> new Rows.FilterRow(
                        row.get("code", String.class),
                        row.get("name", String.class),
                        row.get("category", String.class),
                        row.get("description", String.class),
                        Boolean.TRUE.equals(row.get("official", Boolean.class)),
                        row.get("params_schema", String.class),
                        row.get("sort_order", Integer.class)))
                .all();
    }

    public Mono<Boolean> existsByCode(String code) {
        return db.sql("select exists(select 1 from public.filters where code = :code) as e")
                .bind("code", code)
                .map((row, meta) -> Boolean.TRUE.equals(row.get("e", Boolean.class)))
                .one();
    }
}
