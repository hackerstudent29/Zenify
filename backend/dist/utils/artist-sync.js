"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.ARTIST_PHOTOS = void 0;
exports.syncArtistMetadata = syncArtistMetadata;
const prisma_1 = require("./prisma");
const cloudinary_1 = require("./cloudinary");
exports.ARTIST_PHOTOS = {};
async function syncArtistMetadata(artist) {
    const photoData = exports.ARTIST_PHOTOS[artist.name];
    if (!photoData) {
        const needsSongCover = !artist.imageUrl || artist.imageUrl.includes('ui-avatars') || artist.imageUrl.includes('placeholder');
        if (needsSongCover) {
            const trackWithCover = await prisma_1.prisma.track.findFirst({
                where: { artistId: artist.id, deletedAt: null, coverUrl: { not: '' } },
                select: { coverUrl: true }
            });
            if (trackWithCover?.coverUrl && !trackWithCover.coverUrl.includes('logo.png')) {
                return await prisma_1.prisma.artist.update({
                    where: { id: artist.id },
                    data: { imageUrl: trackWithCover.coverUrl },
                    include: { _count: { select: { tracks: true, albums: true } } }
                }).catch(() => artist);
            }
        }
        return artist;
    }
    const needsFix = !artist.imageUrl ||
        artist.imageUrl.includes('ui-avatars') ||
        artist.imageUrl.includes('wikimedia') ||
        !artist.coverUrl ||
        artist.coverUrl.includes('wikimedia');
    if (needsFix) {
        console.log(`Auto-Sync: Updating metadata for ${artist.name}`);
        const profileToUpload = (artist.imageUrl?.includes('wikimedia') || !artist.imageUrl || artist.imageUrl.includes('ui-avatars')) ? photoData.profile : null;
        const bannerToUpload = (artist.coverUrl?.includes('wikimedia') || !artist.coverUrl) ? photoData.banner : null;
        const imageUrl = profileToUpload ? await (0, cloudinary_1.uploadUrlToCloudinary)(profileToUpload, 'zenify/artists/profile') : artist.imageUrl;
        const coverUrl = bannerToUpload ? await (0, cloudinary_1.uploadUrlToCloudinary)(bannerToUpload, 'zenify/artists/banner') : artist.coverUrl;
        return await prisma_1.prisma.artist.update({
            where: { id: artist.id },
            data: {
                imageUrl,
                coverUrl,
                verified: true
            },
            include: {
                _count: { select: { tracks: true, albums: true } }
            }
        });
    }
    return artist;
}
