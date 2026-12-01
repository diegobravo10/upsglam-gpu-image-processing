package ec.edu.ups.upsglam.dto;

import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;

/** DTOs de las funciones sociales: usuarios, seguidores, actividad, historias y chats. */
public final class SocialDtos {

    private SocialDtos() {
    }

    public record UserSummaryDto(UUID id, String username, String displayName, String avatarUrl,
                                 boolean followedByMe) {
    }

    public record UserProfileDto(UUID id, String username, String displayName, String avatarUrl, String bio,
                                 int posts, int followers, int following,
                                 boolean followedByMe, boolean followsMe, boolean me,
                                 MissionDtos.LevelDto level) {
    }

    /** Notificación: like | comment | follow. */
    public record ActivityDto(String type, UserSummaryDto actor, UUID postId, String postImageUrl,
                              String text, OffsetDateTime createdAt) {
    }

    public record StoryDto(UUID id, String imageUrl, OffsetDateTime createdAt, OffsetDateTime expiresAt,
                           boolean seen, int views, Dtos.GpuDto gpu) {
    }

    public record StoryGroupDto(UserSummaryDto user, boolean me, boolean allSeen, List<StoryDto> stories) {
    }

    public record ChatDto(UUID id, UserSummaryDto other, String lastMessage, UUID lastSenderId,
                          OffsetDateTime lastMessageAt, boolean unread) {
    }

    public record SharedPostDto(UUID id, String imageUrl, String authorUsername, String caption) {
    }

    public record MessageDto(UUID id, UUID conversationId, UUID senderId, String body, SharedPostDto post,
                             OffsetDateTime createdAt) {
    }

    public record CreateStoryRequest(String processingId) {
    }

    public record OpenChatRequest(String userId) {
    }

    public record SendMessageRequest(String body, String postId) {
    }
}
