import test from "node:test";
import assert from "node:assert/strict";
import { composeHome, songsInLanguages } from "../src/lib/homeLayout.ts";

function song(id, language, name = id) {
  return { id, title: id, artist: { id: "artist-" + name, name }, language,
    album: { id: "album-" + id, title: id + " LP" } };
}
const shelf = (id, ...items) => ({ id, items });
const ids = (home, key) => home.shelves.find(s => s.id === key)?.items.map(t => t.id) ?? [];

test("all Home rows use the selected language, including derived artists and albums", () => {
  const tamil = song("a", "ta-IN", "A");
  const hindi = song("b", "Hindi", "B");
  const home = composeHome([shelf("new-releases", hindi)], [hindi, tamil],
    [hindi, song("unknown", ""), song("c", "Tamil", "C")], ["tamil"]);
  assert.deepEqual(ids(home, "listen-again"), ["a"]);
  assert.deepEqual(ids(home, "recommendations"), ["c"]);
  assert.deepEqual(ids(home, "artists"), ["artist-A", "artist-C"]);
  assert.deepEqual(ids(home, "albums"), ["album-a", "album-c"]);
  assert.deepEqual(home.picks.map(p => p.item.id), ["c", "a"]);
});

test("plays take priority over alternate provider IDs and generic charts", () => {
  const play = song("first", "english", "Sam");
  const again = { ...play, id: "second" };
  const home = composeHome([
    shelf("trending-now", song("unrelated", "english")),
    shelf("new-releases", song("single", "english", "Sam")),
    shelf("recommended-for-you", song("generic", "english"))
  ], [play, again], [again, song("radio", "english")], ["en"]);
  assert.deepEqual(ids(home, "listen-again"), ["first"]);
  assert.deepEqual(ids(home, "releases"), ["single"]);
  assert.deepEqual(ids(home, "recommendations"), ["radio"]);
  assert.equal(home.picks.length, 3);
});

test("new listeners see only language-matched releases and discovery", () => {
  const home = composeHome([shelf("new-releases", song("new", "tamil")),
    shelf("trending-now", song("foreign", "hindi"), song("local", "tamil"))], [], [], ["ta"]);
  assert.deepEqual(ids(home, "listen-again"), []);
  assert.deepEqual(ids(home, "recommendations"), ["local"]);
  assert.equal(home.picks.length, 2);
  assert.equal(composeHome([], [], [], ["ta"]).picks.length, 0);
});

test("mood queues keep only playable song types in the selected languages", () => {
  const rows = [song("a", "te"), song("b", "ta"), song("c", "en"),
    {...song("d", "te"), isAlbum: true}, song("a", "te")];
  assert.deepEqual(songsInLanguages(rows, ["telugu", "tamil"]).map(t => t.id), ["a", "b"]);
});
