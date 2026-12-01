package ec.edu.ups.upsglam.repository;

import ec.edu.ups.upsglam.domain.Rows;
import io.r2dbc.spi.Row;
import org.springframework.r2dbc.core.DatabaseClient;
import org.springframework.stereotype.Repository;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

import java.time.OffsetDateTime;
import java.util.UUID;

/** Consultas de seguidores, actividad, historias y chats (tablas de supabase/social.sql). */
@Repository
public class SocialRepository {

    private final DatabaseClient db;

    public SocialRepository(DatabaseClient db) {
        this.db = db;
    }

    // ================================================================== filas
    public record UserRow(UUID id, String username, String displayName, String avatarUrl, boolean followedByMe) {
    }

    public record ProfileStatsRow(UUID id, String username, String displayName, String avatarUrl, String bio,
                                  long posts, long followers, long following,
                                  boolean followedByMe, boolean followsMe, int xp) {
    }

    public record ActivityRow(String type, UserRow actor, UUID postId, String postImagePath, String body,
                              OffsetDateTime createdAt) {
    }

    public record StoryRow(UUID id, UserRow user, String imagePath, OffsetDateTime createdAt,
                           OffsetDateTime expiresAt, boolean seen, long views, Rows.GpuTrace gpu) {
    }

    public record ChatRow(UUID id, UserRow other, String lastBody, UUID lastPostId, UUID lastSenderId,
                          OffsetDateTime lastMessageAt, boolean unread) {
    }

    public record MessageRow(UUID id, UUID conversationId, UUID senderId, String body, UUID postId,
                             String postImagePath, String postCaption, String postAuthor,
                             OffsetDateTime createdAt) {
    }

    // ================================================================== usuarios
    public Flux<UserRow> search(UUID viewer, String query, int limit) {
        return db.sql("""
                        select p.id, p.username, p.display_name, p.avatar_url,
                               exists(select 1 from public.follows f
                                      where f.follower_id = :viewer and f.following_id = p.id) as followed
                        from public.profiles p
                        where p.id <> :viewer2
                          and (p.username::text ilike :q or coalesce(p.display_name, '') ilike :q2)
                        order by p.username
                        limit :limit
                        """)
                .bind("viewer", viewer).bind("viewer2", viewer)
                .bind("q", "%" + query + "%").bind("q2", "%" + query + "%")
                .bind("limit", limit)
                .map((row, meta) -> user(row, "id"))
                .all();
    }

    /** Sugerencias: personas que aún no sigo, las más seguidas primero. */
    public Flux<UserRow> suggested(UUID viewer, int limit) {
        return db.sql("""
                        select p.id, p.username, p.display_name, p.avatar_url, false as followed
                        from public.profiles p
                        where p.id <> :viewer
                          and not exists(select 1 from public.follows f
                                         where f.follower_id = :viewer2 and f.following_id = p.id)
                        order by (select count(*) from public.follows f2 where f2.following_id = p.id) desc,
                                 p.created_at desc
                        limit :limit
                        """)
                .bind("viewer", viewer).bind("viewer2", viewer).bind("limit", limit)
                .map((row, meta) -> user(row, "id"))
                .all();
    }

    public Mono<ProfileStatsRow> profile(UUID viewer, UUID id) {
        return db.sql("""
                        select p.id, p.username, p.display_name, p.avatar_url, p.bio, p.xp,
                               (select count(*) from public.posts x where x.user_id = p.id) as posts,
                               (select count(*) from public.follows x where x.following_id = p.id) as followers,
                               (select count(*) from public.follows x where x.follower_id = p.id) as following,
                               exists(select 1 from public.follows f
                                      where f.follower_id = :viewer and f.following_id = p.id) as followed,
                               exists(select 1 from public.follows f
                                      where f.follower_id = p.id and f.following_id = :viewer2) as follows_me
                        from public.profiles p where p.id = :id
                        """)
                .bind("viewer", viewer).bind("viewer2", viewer).bind("id", id)
                .map((row, meta) -> new ProfileStatsRow(
                        row.get("id", UUID.class), row.get("username", String.class),
                        row.get("display_name", String.class), row.get("avatar_url", String.class),
                        row.get("bio", String.class), nz(row.get("posts", Long.class)),
                        nz(row.get("followers", Long.class)), nz(row.get("following", Long.class)),
                        Boolean.TRUE.equals(row.get("followed", Boolean.class)),
                        Boolean.TRUE.equals(row.get("follows_me", Boolean.class)),
                        row.get("xp", Integer.class) == null ? 0 : row.get("xp", Integer.class)))
                .one();
    }

    public Mono<Boolean> exists(UUID id) {
        return db.sql("select exists(select 1 from public.profiles where id = :id) as e")
                .bind("id", id)
                .map((row, meta) -> Boolean.TRUE.equals(row.get("e", Boolean.class)))
                .one();
    }

    // ================================================================== seguidores
    public Mono<Long> follow(UUID follower, UUID following) {
        return db.sql("""
                        insert into public.follows (follower_id, following_id) values (:a, :b)
                        on conflict do nothing
                        """)
                .bind("a", follower).bind("b", following)
                .fetch().rowsUpdated();
    }

    public Mono<Long> unfollow(UUID follower, UUID following) {
        return db.sql("delete from public.follows where follower_id = :a and following_id = :b")
                .bind("a", follower).bind("b", following)
                .fetch().rowsUpdated();
    }

    /** Seguidores (followers=true) o seguidos (followers=false) del usuario {@code id}. */
    public Flux<UserRow> connections(UUID viewer, UUID id, boolean followers) {
        String join = followers
                ? "join public.follows c on c.follower_id = p.id and c.following_id = :id"
                : "join public.follows c on c.following_id = p.id and c.follower_id = :id";
        return db.sql("""
                        select p.id, p.username, p.display_name, p.avatar_url,
                               exists(select 1 from public.follows f
                                      where f.follower_id = :viewer and f.following_id = p.id) as followed
                        from public.profiles p
                        """ + join + " order by c.created_at desc limit 200")
                .bind("viewer", viewer).bind("id", id)
                .map((row, meta) -> user(row, "id"))
                .all();
    }

    // ================================================================== actividad
    public Flux<ActivityRow> activity(UUID me, int limit) {
        return db.sql("""
                        select a.type, a.actor_id, pr.username, pr.display_name, pr.avatar_url,
                               a.post_id, po.image_path, a.body, a.created_at,
                               exists(select 1 from public.follows f
                                      where f.follower_id = :me6 and f.following_id = a.actor_id) as followed
                        from (
                            select 'like' as type, l.user_id as actor_id, l.post_id, null::text as body, l.created_at
                            from public.likes l join public.posts p on p.id = l.post_id
                            where p.user_id = :me and l.user_id <> :me2
                            union all
                            select 'comment', c.user_id, c.post_id, c.body, c.created_at
                            from public.comments c join public.posts p on p.id = c.post_id
                            where p.user_id = :me3 and c.user_id <> :me4
                            union all
                            select 'follow', f.follower_id, null::uuid, null::text, f.created_at
                            from public.follows f where f.following_id = :me5
                        ) a
                        join public.profiles pr on pr.id = a.actor_id
                        left join public.posts po on po.id = a.post_id
                        order by a.created_at desc
                        limit :limit
                        """)
                .bind("me", me).bind("me2", me).bind("me3", me).bind("me4", me).bind("me5", me).bind("me6", me)
                .bind("limit", limit)
                .map((row, meta) -> new ActivityRow(
                        row.get("type", String.class), user(row, "actor_id"),
                        row.get("post_id", UUID.class), row.get("image_path", String.class),
                        row.get("body", String.class), row.get("created_at", OffsetDateTime.class)))
                .all();
    }

    // ================================================================== historias
    public Mono<UUID> insertStory(UUID userId, UUID processingId, String imagePath) {
        return db.sql("""
                        insert into public.stories (user_id, processing_id, image_path)
                        values (:user_id, :processing_id, :image_path) returning id
                        """)
                .bind("user_id", userId).bind("processing_id", processingId).bind("image_path", imagePath)
                .map((row, meta) -> row.get("id", UUID.class))
                .one();
    }

    /** Historias activas (no expiradas) mías y de las personas que sigo, en orden cronológico. */
    public Flux<StoryRow> activeStories(UUID me) {
        return db.sql("""
                        select s.id, s.user_id, s.image_path, s.created_at, s.expires_at,
                               pr.username, pr.display_name, pr.avatar_url, true as followed,
                               exists(select 1 from public.story_views v
                                      where v.story_id = s.id and v.viewer_id = :me) as seen,
                               (select count(*) from public.story_views v2 where v2.story_id = s.id) as views,
                               q.filter_code, f.name as filter_name, q.width, q.height,
                               q.block::text as block, q.grid::text as grid, q.kernel_launches, q.total_threads,
                               q.gpu_time_ms, q.h2d_ms, q.d2h_ms, q.launch_details::text as launch_details
                        from public.stories s
                        join public.profiles pr on pr.id = s.user_id
                        left join public.processing_requests q on q.id = s.processing_id
                        left join public.filters f on f.code = q.filter_code
                        where s.expires_at > now()
                          and (s.user_id = :me2 or s.user_id in (
                               select following_id from public.follows where follower_id = :me3))
                        order by s.created_at asc
                        """)
                .bind("me", me).bind("me2", me).bind("me3", me)
                .map((row, meta) -> new StoryRow(
                        row.get("id", UUID.class), user(row, "user_id"), row.get("image_path", String.class),
                        row.get("created_at", OffsetDateTime.class), row.get("expires_at", OffsetDateTime.class),
                        Boolean.TRUE.equals(row.get("seen", Boolean.class)), nz(row.get("views", Long.class)),
                        PostRepository.gpu(row)))
                .all();
    }

    public Mono<Long> markStoryViewed(UUID storyId, UUID viewer) {
        return db.sql("""
                        insert into public.story_views (story_id, viewer_id)
                        select :story, :viewer where exists(
                            select 1 from public.stories s where s.id = :story2 and s.user_id <> :viewer2)
                        on conflict do nothing
                        """)
                .bind("story", storyId).bind("story2", storyId).bind("viewer", viewer).bind("viewer2", viewer)
                .fetch().rowsUpdated();
    }

    public Mono<Long> deleteStory(UUID storyId, UUID userId) {
        return db.sql("delete from public.stories where id = :id and user_id = :user_id")
                .bind("id", storyId).bind("user_id", userId)
                .fetch().rowsUpdated();
    }

    // ================================================================== chats
    public Mono<UUID> findDirectChat(UUID me, UUID other) {
        return db.sql("""
                        select c.id from public.conversations c
                        join public.conversation_members a on a.conversation_id = c.id and a.user_id = :me
                        join public.conversation_members b on b.conversation_id = c.id and b.user_id = :other
                        where (select count(*) from public.conversation_members m where m.conversation_id = c.id) = 2
                        limit 1
                        """)
                .bind("me", me).bind("other", other)
                .map((row, meta) -> row.get("id", UUID.class))
                .one();
    }

    public Mono<UUID> createDirectChat(UUID me, UUID other) {
        return db.sql("insert into public.conversations default values returning id")
                .map((row, meta) -> row.get("id", UUID.class))
                .one()
                .flatMap(id -> db.sql("""
                                insert into public.conversation_members (conversation_id, user_id)
                                values (:c, :a), (:c2, :b)
                                """)
                        .bind("c", id).bind("c2", id).bind("a", me).bind("b", other)
                        .fetch().rowsUpdated().thenReturn(id));
    }

    private static final String CHAT_SELECT = """
            select c.id, c.last_message_at, o.user_id as other_id, pr.username, pr.display_name, pr.avatar_url,
                   exists(select 1 from public.follows f
                          where f.follower_id = :me and f.following_id = o.user_id) as followed,
                   lm.body as last_body, lm.post_id as last_post, lm.sender_id as last_sender,
                   coalesce(lm.sender_id <> :me2 and lm.created_at > mine.last_read_at, false) as unread
            from public.conversation_members mine
            join public.conversations c on c.id = mine.conversation_id
            join public.conversation_members o on o.conversation_id = c.id and o.user_id <> mine.user_id
            join public.profiles pr on pr.id = o.user_id
            left join lateral (
                select m.body, m.post_id, m.sender_id, m.created_at from public.messages m
                where m.conversation_id = c.id order by m.created_at desc limit 1
            ) lm on true
            where mine.user_id = :me3
            """;

    public Flux<ChatRow> chats(UUID me) {
        return db.sql(CHAT_SELECT + " order by c.last_message_at desc limit 100")
                .bind("me", me).bind("me2", me).bind("me3", me)
                .map((row, meta) -> chat(row))
                .all();
    }

    public Mono<ChatRow> chat(UUID me, UUID id) {
        return db.sql(CHAT_SELECT + " and c.id = :id")
                .bind("me", me).bind("me2", me).bind("me3", me).bind("id", id)
                .map((row, meta) -> chat(row))
                .one();
    }

    public Mono<Boolean> isMember(UUID conversationId, UUID userId) {
        return db.sql("""
                        select exists(select 1 from public.conversation_members
                                      where conversation_id = :c and user_id = :u) as e
                        """)
                .bind("c", conversationId).bind("u", userId)
                .map((row, meta) -> Boolean.TRUE.equals(row.get("e", Boolean.class)))
                .one();
    }

    public Flux<MessageRow> messages(UUID conversationId, int limit) {
        return db.sql("""
                        select m.id, m.conversation_id, m.sender_id, m.body, m.post_id, m.created_at,
                               po.image_path, po.caption, ppr.username as post_author
                        from public.messages m
                        left join public.posts po on po.id = m.post_id
                        left join public.profiles ppr on ppr.id = po.user_id
                        where m.conversation_id = :c
                        order by m.created_at desc
                        limit :limit
                        """)
                .bind("c", conversationId).bind("limit", limit)
                .map((row, meta) -> message(row))
                .all();
    }

    public Mono<UUID> insertMessage(UUID conversationId, UUID sender, String body, UUID postId) {
        DatabaseClient.GenericExecuteSpec spec = db.sql("""
                        insert into public.messages (conversation_id, sender_id, body, post_id)
                        values (:c, :s, :body, :post) returning id
                        """)
                .bind("c", conversationId).bind("s", sender);
        spec = body == null ? spec.bindNull("body", String.class) : spec.bind("body", body);
        spec = postId == null ? spec.bindNull("post", UUID.class) : spec.bind("post", postId);
        return spec.map((row, meta) -> row.get("id", UUID.class)).one();
    }

    public Mono<MessageRow> message(UUID id) {
        return db.sql("""
                        select m.id, m.conversation_id, m.sender_id, m.body, m.post_id, m.created_at,
                               po.image_path, po.caption, ppr.username as post_author
                        from public.messages m
                        left join public.posts po on po.id = m.post_id
                        left join public.profiles ppr on ppr.id = po.user_id
                        where m.id = :id
                        """)
                .bind("id", id)
                .map((row, meta) -> message(row))
                .one();
    }

    public Mono<Long> markRead(UUID conversationId, UUID userId) {
        return db.sql("""
                        update public.conversation_members set last_read_at = now()
                        where conversation_id = :c and user_id = :u
                        """)
                .bind("c", conversationId).bind("u", userId)
                .fetch().rowsUpdated();
    }

    // ================================================================== mapeo
    private static UserRow user(Row row, String idColumn) {
        return new UserRow(row.get(idColumn, UUID.class), row.get("username", String.class),
                row.get("display_name", String.class), row.get("avatar_url", String.class),
                Boolean.TRUE.equals(row.get("followed", Boolean.class)));
    }

    private static ChatRow chat(Row row) {
        return new ChatRow(row.get("id", UUID.class), user(row, "other_id"), row.get("last_body", String.class),
                row.get("last_post", UUID.class), row.get("last_sender", UUID.class),
                row.get("last_message_at", OffsetDateTime.class),
                Boolean.TRUE.equals(row.get("unread", Boolean.class)));
    }

    private static MessageRow message(Row row) {
        return new MessageRow(row.get("id", UUID.class), row.get("conversation_id", UUID.class),
                row.get("sender_id", UUID.class), row.get("body", String.class), row.get("post_id", UUID.class),
                row.get("image_path", String.class), row.get("caption", String.class),
                row.get("post_author", String.class), row.get("created_at", OffsetDateTime.class));
    }

    private static long nz(Long value) {
        return value == null ? 0 : value;
    }
}
