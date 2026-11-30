import { writeFile } from 'node:fs/promises';

const sampleRate = 22050;
let seed = 49;
function noise() {
  seed = (Math.imul(1664525, seed) + 1013904223) >>> 0;
  return seed / 2147483648 - 1;
}

function paper(size, events) {
  const samples = new Float64Array(Math.round(sampleRate * size));
  for (const [offset, span, weight, cut, impact] of events) {
    let grain = 0;
    let bass = 0;
    const first = Math.round(offset * sampleRate);
    const length = Math.round(span * sampleRate);
    for (let i = 0; i < length && i + first < samples.length; i++) {
      const t = i / sampleRate;
      const phase = t / span;
      grain += cut * (noise() - grain);
      bass += .016 * (grain - bass);
      const rub = (grain - bass * .83) * Math.sin(Math.PI * phase) ** 1.7;
      const contact = impact * Math.sin(t * 1060) * Math.exp(-t * 125)
        * Math.min(1, t / .002);
      samples[first + i] += weight * (rub + contact);
    }
  }
  return samples;
}

async function wav(name, samples) {
  const peak = samples.reduce((value, x) => Math.max(value, Math.abs(x)), .001);
  const data = Buffer.alloc(44 + samples.length * 2);
  data.write('RIFF', 0);
  data.writeUInt32LE(data.length - 8, 4);
  data.write('WAVEfmt ', 8);
  data.writeUInt32LE(16, 16);
  data.writeUInt16LE(1, 20);
  data.writeUInt16LE(1, 22);
  data.writeUInt32LE(sampleRate, 24);
  data.writeUInt32LE(sampleRate * 2, 28);
  data.writeUInt16LE(2, 32);
  data.writeUInt16LE(16, 34);
  data.write('data', 36);
  data.writeUInt32LE(samples.length * 2, 40);
  for (let i = 0; i < samples.length; i++) {
    data.writeInt16LE(Math.round(samples[i] / peak * 6200), 44 + i * 2);
  }
  await writeFile(new URL('../assets/sounds/' + name + '.wav', import.meta.url), data);
}

await Promise.all([
  wav('card_shuffle', paper(.29, [
    [.018, .064, .75, .24, .22], [.064, .059, .6, .26, .16],
    [.101, .067, .8, .28, .19], [.148, .056, .53, .25, .20],
    [.181, .089, .89, .18, .39],
  ])),
  wav('card_deal', paper(.15, [[.006, .079, .68, .20, .17], [.074, .058, 1, .21, .48]])),
  wav('card_draw', paper(.19, [[.013, .147, .85, .16, .12], [.138, .041, .45, .21, .24]])),
  wav('card_flip', paper(.15, [[.015, .066, .65, .28, .24], [.081, .052, .68, .25, .31]])),
  wav('pair_matched', paper(.19, [[.009, .095, .66, .2, .3], [.078, .099, .96, .19, .47]])),
]);
