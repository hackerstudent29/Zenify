import test from "node:test";
import assert from "node:assert/strict";
import { matchArtwork } from "../src/services/apple-artwork.service";

const query = { kind:"song" as const, title:"Lights", artist:"First Artist", album:"Deluxe", id:"" };
const cdn = "https://is1-ssl.mzstatic.com/image/thumb/Music211/v4/";
const row = {kind:"song", trackName:"Lights", artistName:"First Artist & Guest", collectionName:"Deluxe",
  artworkUrl100:cdn+"correct/100x100bb.jpg"};
const other = { ...row, artworkUrl100:cdn+"other/100x100bb.jpg" };

test("uses the credited artist and requested album for duplicate song titles", () => {
  assert.equal(matchArtwork(query,[{...other,collectionName:"Original"},row]),cdn+"correct/800x800bb.jpg");
  assert.equal(matchArtwork(query,[{...other,artistName:"Another Artist"}]),null);
});
test("rejects unrelated and ambiguous results", () => {
  assert.equal(matchArtwork(query,[{...row,trackName:"Lights Remix"}]),null);
  assert.equal(matchArtwork({...query,artist:"",album:""},[row,other]),null);
  assert.equal(matchArtwork(query,[{...row,artworkUrl100:"https://example.org/preview.m4a"}]),null);
});
test("matches soundtrack albums and Apple catalogue IDs", () => {
  const album = {...query,kind:"album" as const};
  const record = {...row, wrapperType:"collection",collectionName:"Lights (Original Motion Picture Soundtrack)"};
  assert.equal(matchArtwork(album,[record]),cdn+"correct/800x800bb.jpg");
  assert.equal(matchArtwork({...album,id:"123",title:"Localized title"},[{...record,collectionId:123}]),cdn+"correct/800x800bb.jpg");
});
