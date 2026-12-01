package ec.edu.ups.upsglam.repository;

import org.springframework.r2dbc.core.DatabaseClient;

/** R2DBC no acepta {@code bind(name, null)}: hay que usar {@code bindNull} con el tipo. */
final class Binds {

    private Binds() {
    }

    static DatabaseClient.GenericExecuteSpec opt(DatabaseClient.GenericExecuteSpec spec, String name,
                                                 Object value, Class<?> type) {
        return value == null ? spec.bindNull(name, type) : spec.bind(name, value);
    }
}
