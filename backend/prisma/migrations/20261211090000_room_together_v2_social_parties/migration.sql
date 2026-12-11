CREATE TABLE "TogetherFriendship" ("senderId" VARCHAR(64) NOT NULL, "receiverId" VARCHAR(64) NOT NULL, "status" VARCHAR(16) NOT NULL DEFAULT 'PENDING', "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY ("senderId","receiverId"));
CREATE INDEX "TogetherFriendship_receiverId_status_idx" ON "TogetherFriendship"("receiverId","status");
CREATE TABLE "TogetherFollow" ("followerId" VARCHAR(64) NOT NULL, "followedId" VARCHAR(64) NOT NULL, "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY ("followerId","followedId"));
CREATE INDEX "TogetherFollow_followedId_idx" ON "TogetherFollow"("followedId");
CREATE TABLE "TogetherParty" ("id" TEXT NOT NULL, "hostId" VARCHAR(64) NOT NULL, "name" VARCHAR(100) NOT NULL, "mode" VARCHAR(16) NOT NULL, "startsAt" TIMESTAMP(3) NOT NULL, "durationMinutes" INTEGER NOT NULL, "status" VARCHAR(16) NOT NULL DEFAULT 'UPCOMING', "roomCode" VARCHAR(12), "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY ("id"));
CREATE INDEX "TogetherParty_hostId_startsAt_idx" ON "TogetherParty"("hostId","startsAt");
CREATE TABLE "TogetherPartyInvite" ("partyId" TEXT NOT NULL, "userId" VARCHAR(64) NOT NULL, "status" VARCHAR(16) NOT NULL DEFAULT 'PENDING', "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY ("partyId","userId"));
CREATE INDEX "TogetherPartyInvite_userId_status_idx" ON "TogetherPartyInvite"("userId","status");
