package ec.edu.ups.upsglam.repository;

import ec.edu.ups.upsglam.domain.Rows;
import io.r2dbc.spi.Row;
import org.springframework.r2dbc.core.DatabaseClient;
import org.springframework.stereotype.Repository;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

import java.math.BigDecimal;
import java.util.UUID;

@Repository
public class ProcessingRepository {

    private static final String SELECT = """
            select r.id, r.user_id, r.request_id, r.filter_code, f.name as filter_name,
                   r.params::text as params, r.status, r.original_path, r.result_path,
                   r.result_content_type, r.input_format, r.width, r.height,
                   r.block::text as block, r.grid::text as grid, r.kernel_launches,
                   r.total_threads, r.gpu_time_ms, r.h2d_ms, r.d2h_ms,
                   r.launch_details::text as launch_details, r.timings_ms::text as timings,
                   r.extra::text as extra, r.error::text as error, r.created_at, r.finished_at
            from public.processing_requests r
            join public.filters f on f.code = r.filter_code
            """;

    private final DatabaseClient db;

    public ProcessingRepository(DatabaseClient db) {
        this.db = db;
    }

    public Mono<UUID> insertQueued(UUID userId, String requestId, String filterCode,
                                   String paramsJson, String originalPath) {
        return db.sql("""
                        insert into public.processing_requests
                            (user_id, request_id, filter_code, params, status, original_path)
                        values (:user_id, :request_id, :filter_code, cast(:params as jsonb), 'QUEUED', :original_path)
                        returning id
                        """)
                .bind("user_id", userId)
                .bind("request_id", requestId)
                .bind("filter_code", filterCode)
                .bind("params", paramsJson)
                .bind("original_path", originalPath)
                .map((row, meta) -> row.get("id", UUID.class))
                .one();
    }

    public Mono<Void> markProcessing(UUID id) {
        return db.sql("""
                        update public.processing_requests
                        set status = 'PROCESSING', started_at = now()
                        where id = :id and status = 'QUEUED'
                        """)
                .bind("id", id)
                .fetch().rowsUpdated().then();
    }

    public Mono<Void> markDone(UUID id, String resultPath, String resultContentType,
                               String inputFormat, Integer width, Integer height,
                               String blockJson, String gridJson, Integer kernelLaunches,
                               Long totalThreads, BigDecimal gpuTimeMs, BigDecimal h2dMs,
                               BigDecimal d2hMs, String launchDetailsJson, String timingsJson,
                               String extraJson) {
        DatabaseClient.GenericExecuteSpec spec = db.sql("""
                        update public.processing_requests set
                            status = 'DONE',
                            result_path = :result_path,
                            result_content_type = :result_content_type,
                            input_format = :input_format,
                            width = :width,
                            height = :height,
                            block = cast(:block as jsonb),
                            grid = cast(:grid as jsonb),
                            kernel_launches = :kernel_launches,
                            total_threads = :total_threads,
                            gpu_time_ms = :gpu_time_ms,
                            h2d_ms = :h2d_ms,
                            d2h_ms = :d2h_ms,
                            launch_details = cast(:launch_details as jsonb),
                            timings_ms = cast(:timings as jsonb),
                            extra = cast(:extra as jsonb),
                            error = null,
                            finished_at = now()
                        where id = :id
                        """)
                .bind("id", id);
        // Las métricas pueden faltar (p. ej. resultado sin extra): R2DBC exige bindNull para nulos.
        spec = Binds.opt(spec, "result_path", resultPath, String.class);
        spec = Binds.opt(spec, "result_content_type", resultContentType, String.class);
        spec = Binds.opt(spec, "input_format", inputFormat, String.class);
        spec = Binds.opt(spec, "width", width, Integer.class);
        spec = Binds.opt(spec, "height", height, Integer.class);
        spec = Binds.opt(spec, "block", blockJson, String.class);
        spec = Binds.opt(spec, "grid", gridJson, String.class);
        spec = Binds.opt(spec, "kernel_launches", kernelLaunches, Integer.class);
        spec = Binds.opt(spec, "total_threads", totalThreads, Long.class);
        spec = Binds.opt(spec, "gpu_time_ms", gpuTimeMs, java.math.BigDecimal.class);
        spec = Binds.opt(spec, "h2d_ms", h2dMs, java.math.BigDecimal.class);
        spec = Binds.opt(spec, "d2h_ms", d2hMs, java.math.BigDecimal.class);
        spec = Binds.opt(spec, "launch_details", launchDetailsJson, String.class);
        spec = Binds.opt(spec, "timings", timingsJson, String.class);
        spec = Binds.opt(spec, "extra", extraJson, String.class);
        return spec.fetch().rowsUpdated().then();
    }

    public Mono<Void> markFailed(UUID id, String status, String errorCode, String errorMessage) {
        return db.sql("""
                        update public.processing_requests set
                            status = :status,
                            error = jsonb_build_object('code', :code, 'message', :message),
                            finished_at = now()
                        where id = :id
                        """)
                .bind("id", id)
                .bind("status", status)
                .bind("code", errorCode == null ? "ERROR" : errorCode)
                .bind("message", errorMessage == null ? "" : errorMessage)
                .fetch().rowsUpdated().then();
    }

    public Mono<Rows.ProcessingRow> findByIdAndUser(UUID id, UUID userId) {
        return db.sql(SELECT + " where r.id = :id and r.user_id = :user_id")
                .bind("id", id)
                .bind("user_id", userId)
                .map((row, meta) -> map(row))
                .one();
    }

    public Flux<Rows.ProcessingRow> history(UUID userId, int limit, int offset) {
        return db.sql(SELECT + " where r.user_id = :user_id order by r.created_at desc limit :limit offset :offset")
                .bind("user_id", userId)
                .bind("limit", limit)
                .bind("offset", offset)
                .map((row, meta) -> map(row))
                .all();
    }

    private static Rows.ProcessingRow map(Row row) {
        return new Rows.ProcessingRow(
                row.get("id", UUID.class),
                row.get("user_id", UUID.class),
                row.get("request_id", String.class),
                row.get("filter_code", String.class),
                row.get("filter_name", String.class),
                row.get("params", String.class),
                row.get("status", String.class),
                row.get("original_path", String.class),
                row.get("result_path", String.class),
                row.get("result_content_type", String.class),
                row.get("input_format", String.class),
                row.get("width", Integer.class),
                row.get("height", Integer.class),
                row.get("block", String.class),
                row.get("grid", String.class),
                row.get("kernel_launches", Integer.class),
                row.get("total_threads", Long.class),
                row.get("gpu_time_ms", BigDecimal.class),
                row.get("h2d_ms", BigDecimal.class),
                row.get("d2h_ms", BigDecimal.class),
                row.get("launch_details", String.class),
                row.get("timings", String.class),
                row.get("extra", String.class),
                row.get("error", String.class),
                row.get("created_at", java.time.OffsetDateTime.class),
                row.get("finished_at", java.time.OffsetDateTime.class));
    }
}
