CREATE TABLE "TogetherQueueVote" ("roomCode" VARCHAR(12) NOT NULL,"itemId" VARCHAR(128) NOT NULL,"userId" VARCHAR(64) NOT NULL,"createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,PRIMARY KEY ("roomCode","itemId","userId"));
CREATE INDEX "TogetherQueueVote_roomCode_itemId_idx" ON "TogetherQueueVote"("roomCode","itemId");
