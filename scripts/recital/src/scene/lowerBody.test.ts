import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { createServer, type ViteDevServer } from 'vite';
import { pieces } from '../music.ts';

let server: ViteDevServer;
let pedalDepth: typeof import('./lowerBody.ts').pedalDepth;
before(async () => {
  server = await createServer({ logLevel: 'silent', server: { middlewareMode: true }, appType: 'custom' });
  ({ pedalDepth } = await server.ssrLoadModule('/src/scene/lowerBody.ts'));
});
after(async () => { await server?.close(); });

test('rapid release and re-pedal has no mechanical jump at interval boundaries', () => {
  for (const gap of [.005, .02, .05, .08, .2]) {
    const events = [{ time: 1, value: 1 }, { time: 2, value: 0 }, { time: 2 + gap, value: 1 }];
    let previous = pedalDepth(events, 1.94);
    for (let time = 1.9401; time <= 2 + gap + .05; time += .0001) {
      const depth = pedalDepth(events, time);
      assert.ok(depth >= 0 && depth <= 1, 'mechanical depth stays within travel');
      assert.ok(Math.abs(depth - previous) < .02, 'no discontinuous 100µs jump');
      previous = depth;
    }
    assert.equal(pedalDepth(events, 2 + gap + .05), 1);
  }
});

test('all actual score pedal transitions are finite, bounded and continuous', () => {
  const events = pieces[0].pedals;
  for (let i = 1; i < events.length; i++) assert.ok(events[i].time > events[i - 1].time);
  for (const event of events) {
    let previous = pedalDepth(events, event.time - .06);
    for (let t = event.time - .0599; t <= event.time + .06; t += .0001) {
      const depth = pedalDepth(events, t);
      assert.ok(Number.isFinite(depth) && depth >= 0 && depth <= 1);
      assert.ok(Math.abs(depth - previous) < .02);
      previous = depth;
    }
  }
});

test('paused and reverse-seek sampling is deterministic with stable endpoints', () => {
  const events = [{ time: 1, value: 1 }, { time: 2, value: 0 }];
  const values = [0, .97, 1, 1.1, 1.99, 2.03, 4].map((time) => [time, pedalDepth(events, time)]);
  for (const [time, expected] of values.reverse()) assert.equal(pedalDepth(events, time), expected);
  assert.equal(pedalDepth(events, 0), 0);
  assert.equal(pedalDepth(events, 1.1), 1);
  assert.equal(pedalDepth(events, 4), 0);
  assert.equal(pedalDepth([], 10), 0);
  assert.equal(pedalDepth(events, NaN), 0);
});
