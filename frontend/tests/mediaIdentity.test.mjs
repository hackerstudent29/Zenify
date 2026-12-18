import test from "node:test";
import assert from "node:assert/strict";
import { matchesRelease, normalizeMedia, primaryCredit, releaseId } from "../src/lib/mediaIdentity.ts";

test("placeholder IDs never pass to a recovered artist", () => {
  const track = { id:"one", title:"Song", artist:{id:"bad", name:"Unknown Artist"},
    primaryArtist:{id:123, name:"Composer"} };
  normalizeMedia({sections:[{items:[track]}]});
  assert.equal(track.artist.name, "Composer");
  assert.equal(track.artistId, "123");
  assert.equal(primaryCredit({artistName:"Unknown Artist", artists:{primary:[{name:"Singer"}]}}).name,"Singer");
  assert.equal(primaryCredit({artist:"Unknown", album:{artist:{name:"Group"}}}).name,"Group");
});

test("nested playlist and saved album credits resolve without title guesses", () => {
  const track = {id:"one",title:"Song", trackArtists:[{artist:{id:"artist",name:"Singer"}}]};
  const album = {id:"two",title:"Release",artistName:"Unknown Artist",tracks:[track]};
  normalizeMedia({tracks:[{track}], albums:[album]});
  assert.equal(track.artist.name,"Singer");
  assert.equal(album.artist.name,"Singer");
  assert.equal(releaseId({albumTitle:"Same Title", id:"wrong"}), undefined);
  assert.equal(releaseId({album:{id:"saavn-album-hv1H8MG_"}}), undefined);
});

test("collection IDs retain the provider and wrong releases are rejected", () => {
  const item = {id:"itunes-1",title:"Song",collectionId:44,collectionName:"Release"};
  normalizeMedia(item);
  assert.equal(item.album.id,"itunes-album-44");
  assert.equal(releaseId({provider:"jiosaavn",albumId:44}),"saavn-album-44");
  const album = {id:"itunes-album-44",title:"Release",tracks:[]};
  assert.equal(matchesRelease("itunes-album-44",album),true);
  assert.equal(matchesRelease("saavn-album-44",album),false);
  assert.equal(matchesRelease("another",album),false);
});
