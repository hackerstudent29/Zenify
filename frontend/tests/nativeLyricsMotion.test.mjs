import test from "node:test";
import assert from "node:assert/strict";
import {
  travel,
  normalMotion,
  waveSample,
  dotFrame,
  accentFor,
  timeline,
  lineEnd,
  LIFT,
  drift,
  prepareTimeline,
} from "../src/components/shared/nativeLyricsMotion.ts";
test("Flutter Hermite travel is monotonic and ends exactly at destination", () => {
  assert.equal(travel(0), 0);
  assert.equal(travel(1), 1);
  assert.equal(travel(0.22), 0.39);
  for (let i = 1; i <= 1000; i++) assert.ok(travel(i / 1000) >= travel((i - 1) / 1000) - 1e-12);
});
test("ordinary word pre-bends 110ms before start and retains lift", () => {
  assert.equal(normalMotion(-0.11).leading, 0);
  assert.ok(normalMotion(-0.04).leading > 0);
  assert.equal(normalMotion(0.5).leading, 1);
  assert.equal(normalMotion(2).trailing, 1);
});
test("only genuine sustained durations produce accents", () => {
  assert.equal(accentFor("hold", 0.3, false), 0);
  assert.equal(accentFor("torture", 2, false, 0), 0);
  assert.ok(accentFor("torture", 2, false) > 0.18);
});
test("mesh completes on the retained baseline without a falling tail", () => {
  for (const u of [0, 0.25, 0.5, 0.75, 1]) {
    const f = waveSample(u, 1, 2.34, 2, 0.6, 90);
    assert.ok(Math.abs(f.lift + LIFT) < 1e-8);
    assert.ok(Math.abs(f.scale - 1) < 1e-8);
    assert.ok(Math.abs(f.alpha - 1) < 1e-8);
  }
});
test("dots fill sequentially and vanish at closing time", () => {
  assert.ok(dotFrame(3, 0, 9, 0).alpha > dotFrame(3, 0, 9, 2).alpha);
  for (let i = 0; i < 3; i++) assert.equal(dotFrame(9, 0, 9, i).alpha, 0);
});
test("simultaneous voices stay active without premature focus shift", () => {
  const l = [
    { time: 0, endTime: 4 },
    { time: 2, endTime: 5, isBackground: true },
    { time: 6, endTime: 8 },
  ];
  assert.deepEqual(timeline(l, 3, true).active, [0, 1]);
  assert.equal(timeline(l, 4.5, true).focus, 0);
  assert.equal(timeline(l, 5.3, true).focus, 2);
  assert.equal(timeline(l, 5.3, false).focus, 0);
});
test("provider timing beyond a phrase end cannot be truncated", () => {
  assert.equal(lineEnd({ time: 0, endTime: 1, words: [{ time: 0.5, endTime: 2 }] }), 2);
});
test("time zero and backward seeks remain valid", () => {
  const l = [
    { time: 0, endTime: 2 },
    { time: 3, endTime: 4 },
  ];
  assert.deepEqual(timeline(l, 0, false).active, [0]);
  assert.equal(timeline(l, 3.5, false).focus, 1);
  assert.equal(timeline(l, 0, false).focus, 0);
});

test("following lines lag only during forward travel and meet at landing", () => {
  for (const d of [1, 2, 3, 4, 5, 6]) {
    assert.equal(drift(0, d, 105, 650), 0);
    assert.equal(drift(1, d, 105, 650), 0);
    assert.equal(drift(0.22, d, -105, 650), 0);
    assert.ok(drift(0.22, d, 105, 650) > 0 && drift(0.22, d, 105, 650) <= 16);
  }
  assert.equal(drift(0.25, 7, 105, 650), 0);
  assert.equal(drift(0.25, 1, 105, 650), drift(0.25, 6, 105, 650));
});
test("cue lookup reuses frames, supports reverse seeks and holds a grouped duet", () => {
  const track = prepareTimeline([
    { time: 1, endTime: 2, groupId: "a" },
    { time: 1.5, endTime: 3, groupId: "a" },
    { time: 4, endTime: 5 },
  ]);
  assert.equal(track.at(1.1, true), track.at(1.2, true));
  assert.deepEqual(track.at(2.8, true).active, [0, 1]);
  assert.equal(track.at(2.8, true).focus, 0);
  assert.equal(track.at(3.2, true).focus, 2);
  assert.equal(track.at(3.2, false).focus, 0);
  assert.deepEqual(track.at(0.1, true).active, []);
});
test("single backing row opens with its lead, releases after the phrase and skips a drift rank", () => {
  const track = prepareTimeline([
    { time: 1, endTime: 2 },
    { time: 3, endTime: 4, isBackground: true },
    { time: 5, endTime: 6 },
  ]);
  assert.deepEqual(track.at(0.77, true).shown, []);
  assert.deepEqual(track.at(0.79, true).shown, [1]);
  assert.equal(track.at(3.8, true).focus, 0);
  assert.deepEqual(track.at(4.13, true).shown, []);
  assert.equal(track.distance(2, 0), 1);
  assert.equal(track.rows[1].reserve, 12);
});
