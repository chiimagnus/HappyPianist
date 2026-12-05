import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { PerformanceTimeline, pieces } from '../music.ts';
import { scoreLayout, scoreMeasureAt } from './scoreLayout.ts';

const piece = pieces[0];
const digest = (path: string) => createHash('sha256')
  .update(readFileSync(new URL('../../' + path, import.meta.url))).digest('hex');

test('score regions cover the 47 original measures on the exact pinned PDF and page images', () => {
  assert.equal(digest('public/' + scoreLayout.scorePDF), scoreLayout.source.pdfSHA256);
  assert.equal(digest('scores/satie-gymnopedie-1.original.musicxml'), scoreLayout.source.originalMusicXMLSHA256);
  assert.equal(scoreLayout.pieceId, piece.id);
  assert.deepEqual(scoreLayout.measures.map((region) => region.number),
    Array.from({ length: 47 }, (_, index) => index + 1));
  assert.deepEqual(scoreLayout.systems.map((system) => system.firstMeasure), [1, 9, 18, 27, 36, 45]);
  assert.deepEqual(scoreLayout.systems.map((system) => system.lastMeasure), [8, 17, 26, 35, 44, 47]);
  for (const page of scoreLayout.pages) {
    assert.equal(digest('public/' + page.image), page.sha256);
    const png = readFileSync(new URL('../../public/' + page.image, import.meta.url));
    assert.equal(png.readUInt32BE(16), page.pixelWidth);
    assert.equal(png.readUInt32BE(20), page.pixelHeight);
  }
  for (const region of scoreLayout.measures) {
    assert.equal(region.page, region.number <= 44 ? 0 : 1);
    assert.ok(region.x >= 0 && region.y >= 0 && region.width > 0 && region.height > 0);
    assert.ok(region.x + region.width <= 1 && region.y + region.height <= 1);
    const page = scoreLayout.pages[region.page];
    const [left, top, right, bottom] = region.pdfBounds;
    assert.ok(Math.abs(region.x * page.width - left) < .00001);
    assert.ok(Math.abs(region.y * page.height - top) < .00001);
    assert.ok(Math.abs(region.width * page.width - (right - left)) < .00001);
    assert.ok(Math.abs(region.height * page.height - (bottom - top)) < .00001);
  }
});

test('every region is bounded by actual PDF barline ink, including opening and repeat double lines', () => {
  for (const system of scoreLayout.systems) {
    const regions = scoreLayout.measures.filter((region) => region.system === system.index);
    assert.equal(regions.length, system.lastMeasure - system.firstMeasure + 1);
    assert.equal(system.barlines.length, regions.length + 1);
    regions.forEach((region, index) => {
      const left = Math.max(...system.barlines[index].map((line) => line.x + line.width / 2));
      const right = Math.min(...system.barlines[index + 1].map((line) => line.x - line.width / 2));
      assert.ok(Math.abs(region.pdfBounds[0] - left) < .000001);
      assert.ok(Math.abs(region.pdfBounds[2] - right) < .000001);
    });
  }
  assert.equal(scoreLayout.systems[0].barlines[0].length, 2);
  assert.equal(scoreLayout.systems[4].barlines[4].length, 2); // Repeat boundary 39 → 40 in the printed score.
  assert.equal(scoreLayout.systems[5].barlines.at(-1)!.length, 2);
});

test('all 78 performed measures select their actual source region at start, middle and exclusive end', () => {
  for (let index = 0; index < piece.measures.length; index++) {
    const measure = piece.measures[index];
    for (const seconds of [measure.time, (measure.time + measure.end) / 2, measure.end - 1e-8]) {
      const selected = scoreMeasureAt(piece, seconds);
      assert.strictEqual(selected?.measure, measure);
      assert.equal(selected?.region.number, measure.number);
    }
    const next = piece.measures[index + 1] ?? measure;
    assert.strictEqual(scoreMeasureAt(piece, measure.end)?.measure, next);
  }
});

test('the real repeat returns to page one and the second ending skips the first-ending regions', () => {
  const first = scoreMeasureAt(piece, piece.measures[0].time)!;
  const repeat = scoreMeasureAt(piece, piece.measures[39].time)!;
  assert.equal(first.measure.number, 1);
  assert.equal(repeat.measure.number, 1);
  assert.notEqual(first.measure.index, repeat.measure.index);
  assert.strictEqual(first.region, repeat.region);
  assert.equal(scoreMeasureAt(piece, piece.measures[69].time)?.region.number, 31);
  assert.equal(scoreMeasureAt(piece, piece.measures[70].time)?.region.number, 40);
  assert.equal(scoreMeasureAt(piece, piece.measures[74].time)?.region.number, 44);
  assert.equal(scoreMeasureAt(piece, piece.measures[75].time)?.region.page, 1);
});

test('pause, every supported rate, and backwards seeks select from the same presentation timeline', () => {
  for (const rate of [.5, .75, 1, 1.25]) {
    const timeline = new PerformanceTimeline(piece.duration);
    timeline.setRate(rate, 0);
    timeline.play(10);
    const measure = piece.measures[75];
    const middle = (measure.time + measure.end) / 2;
    timeline.seek(middle, 20);
    assert.strictEqual(scoreMeasureAt(piece, timeline.presentationPosition(19.96))?.measure, measure);
    timeline.pause(20.01);
    const stopped = scoreMeasureAt(piece, timeline.presentationPosition(20.1));
    assert.strictEqual(stopped?.measure, measure);
    assert.strictEqual(scoreMeasureAt(piece, timeline.presentationPosition(40))?.region, stopped?.region);
    timeline.seek(piece.measures[39].time, 41);
    assert.equal(scoreMeasureAt(piece, timeline.presentationPosition(40.96))?.measure.index, 39);
    timeline.seek(0, 42);
    assert.equal(scoreMeasureAt(piece, timeline.presentationPosition(41.96)), undefined);
  }
});

test('preparation and invalid or unmatched editions never invent a score location', () => {
  for (const seconds of [-1, 0, .749, NaN, Infinity]) assert.equal(scoreMeasureAt(piece, seconds), undefined);
  assert.equal(scoreMeasureAt({ ...piece, id: 'another-score' }, 1), undefined);
  assert.equal(scoreMeasureAt({ ...piece, scorePDF: 'another-edition.pdf' }, 1), undefined);
  assert.equal(scoreMeasureAt({ ...piece, scorePages: [] }, 1), undefined);
  assert.equal(scoreMeasureAt({ ...piece, measures: [{ ...piece.measures[0], number: 999 }] }, 1), undefined);
  assert.equal(scoreMeasureAt(piece, piece.duration)?.region.number, 47);
});
