"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.UserSettingsService = void 0;
const prisma_1 = require("../utils/prisma");
class UserSettingsService {
    /**
     * Retrieve full user settings and sync timestamps
     */
    static async getSettings(userId) {
        const [user, preferences] = await Promise.all([
            prisma_1.prisma.user.findUnique({
                where: { id: userId },
                select: {
                    id: true,
                    email: true,
                    name: true,
                    displayName: true,
                    username: true,
                    avatarUrl: true,
                    bio: true,
                    country: true,
                    age: true,
                    isGuest: true,
                    createdAt: true,
                    identities: {
                        select: {
                            provider: true,
                            email: true,
                            createdAt: true,
                        },
                    },
                },
            }),
            prisma_1.prisma.userPreferences.findUnique({
                where: { userId },
            }),
        ]);
        const syncTimestamps = preferences?.syncTimestamps || {};
        return {
            user: {
                id: user?.id,
                email: user?.email,
                name: user?.name,
                displayName: user?.displayName || user?.name || '',
                username: user?.username || '',
                avatarUrl: user?.avatarUrl,
                bio: user?.bio || '',
                country: user?.country || preferences?.selectedCountryCode || null,
                age: user?.age || null,
                isGuest: user?.isGuest ?? false,
                identities: user?.identities || [],
            },
            settings: {
                // Mobile extended settings (crossfadeSeconds, glass, qualities, etc.)
                ...(preferences?.mobileSettings || {}),
                // Audio
                audioQuality: preferences?.audioQuality ?? 'high',
                cellularQuality: preferences?.cellularQuality ?? 'high',
                downloadQuality: preferences?.downloadQuality ?? 'lossless',
                normalizeVolume: preferences?.normalizeVolume ?? true,
                explicitFilter: preferences?.explicitFilter ?? false,
                gaplessPlayback: preferences?.gaplessPlayback ?? true,
                // Playback
                crossfade: preferences?.crossfade ?? false,
                autoplay: preferences?.autoplay ?? true,
                autoHideDetails: preferences?.autoHideDetails ?? true,
                lyricsDefaultScript: preferences?.lyricsDefaultScript ?? 'original',
                // Aesthetics
                accentColor: preferences?.accentColor ?? 'red',
                theme: preferences?.theme ?? 'dark',
                // Notifications
                emailNotifications: preferences?.emailNotifications ?? false,
                weeklySummaryEmail: preferences?.weeklySummaryEmail ?? false,
                newReleaseAlerts: preferences?.newReleaseAlerts ?? false,
                playlistUpdates: preferences?.playlistUpdates ?? false,
                // Privacy
                personalizationEnabled: preferences?.personalizationEnabled ?? true,
                listeningActivity: preferences?.listeningActivity ?? true,
                saveListeningHistory: preferences?.saveListeningHistory ?? true,
                profileVisibility: preferences?.profileVisibility ?? 'public',
                showTopArtists: preferences?.showTopArtists ?? true,
                // Social
                defaultRoomMode: preferences?.defaultRoomMode ?? 'dj',
                whoCanInvite: preferences?.whoCanInvite ?? 'everyone',
                // Region / Languages
                selectedCountryCode: preferences?.selectedCountryCode ?? user?.country ?? 'IN',
                selectedCountryName: preferences?.selectedCountryName ?? 'India',
                languages: preferences?.languages ?? ['ta', 'en', 'hi'],
            },
            syncTimestamps,
        };
    }
    /**
     * Optimistic update with per-key timestamp conflict resolution
     */
    static async updateSettings(userId, updates, clientTimestamps = {}) {
        // 1. Fetch current preferences and timestamps
        const currentPrefs = await prisma_1.prisma.userPreferences.findUnique({
            where: { userId },
        });
        const existingTimestamps = currentPrefs?.syncTimestamps || {};
        const updatedTimestamps = { ...existingTimestamps };
        const nowIso = new Date().toISOString();
        const allowedPrefFields = [
            'audioQuality',
            'cellularQuality',
            'downloadQuality',
            'normalizeVolume',
            'explicitFilter',
            'gaplessPlayback',
            'crossfade',
            'autoplay',
            'autoHideDetails',
            'lyricsDefaultScript',
            'accentColor',
            'theme',
            'emailNotifications',
            'weeklySummaryEmail',
            'newReleaseAlerts',
            'playlistUpdates',
            'personalizationEnabled',
            'listeningActivity',
            'saveListeningHistory',
            'profileVisibility',
            'showTopArtists',
            'defaultRoomMode',
            'whoCanInvite',
            'selectedCountryCode',
            'selectedCountryName',
            'languages',
        ];
        const existingMobileSettings = currentPrefs?.mobileSettings || {};
        const mobileSettingsToUpdate = {
            ...existingMobileSettings,
        };
        let hasMobileSettingUpdates = false;
        const prefDataToUpdate = {};
        const userDataToUpdate = {};
        const reservedKeys = new Set(['id', 'userId', 'createdAt', 'updatedAt', 'syncTimestamps', 'mobileSettings']);
        for (const [key, value] of Object.entries(updates)) {
            if (value === undefined || reservedKeys.has(key))
                continue;
            const incomingTimeStr = clientTimestamps[key] || nowIso;
            const incomingTime = new Date(incomingTimeStr).getTime();
            const existingTime = existingTimestamps[key] ? new Date(existingTimestamps[key]).getTime() : 0;
            // Last-write-wins: incoming time must be newer or equal to existing
            if (incomingTime < existingTime) {
                continue; // Server has a newer update for this field, discard client change
            }
            updatedTimestamps[key] = incomingTimeStr;
            if (allowedPrefFields.includes(key)) {
                prefDataToUpdate[key] = value;
            }
            else if (['displayName', 'bio', 'country', 'age'].includes(key)) {
                userDataToUpdate[key] = value;
                if (key === 'displayName') {
                    userDataToUpdate['name'] = value;
                }
            }
            else {
                mobileSettingsToUpdate[key] = value;
                hasMobileSettingUpdates = true;
            }
        }
        // 2. Perform atomic updates
        const operations = [];
        if (Object.keys(prefDataToUpdate).length > 0 ||
            hasMobileSettingUpdates ||
            Object.keys(updatedTimestamps).length > 0) {
            const mobilePatch = hasMobileSettingUpdates
                ? { mobileSettings: mobileSettingsToUpdate }
                : {};
            operations.push(prisma_1.prisma.userPreferences.upsert({
                where: { userId },
                create: {
                    userId,
                    ...prefDataToUpdate,
                    ...mobilePatch,
                    syncTimestamps: updatedTimestamps,
                },
                update: {
                    ...prefDataToUpdate,
                    ...mobilePatch,
                    syncTimestamps: updatedTimestamps,
                },
            }));
        }
        if (Object.keys(userDataToUpdate).length > 0) {
            operations.push(prisma_1.prisma.user.update({
                where: { id: userId },
                data: userDataToUpdate,
            }));
        }
        await Promise.all(operations);
        return this.getSettings(userId);
    }
}
exports.UserSettingsService = UserSettingsService;
