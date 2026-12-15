// 生成带上箭头的键帽图标和双音通知声，无外部素材或依赖。
const fs = require('node:fs');
const path = require('node:path');
const dir = path.resolve(__dirname, '../assets');
fs.mkdirSync(dir, { recursive: true });

const size = 32;
const ico = Buffer.alloc(22 + 40 + size * size * 4 + 128);
ico.writeUInt16LE(1, 2);
ico.writeUInt16LE(1, 4);
ico[6] = ico[7] = size;
ico.writeUInt16LE(1, 10);
ico.writeUInt16LE(32, 12);
ico.writeUInt32LE(ico.length - 22, 14);
ico.writeUInt32LE(22, 18);
ico.writeUInt32LE(40, 22);
ico.writeUInt32LE(size, 26);
ico.writeUInt32LE(size * 2, 30);
ico.writeUInt16LE(1, 34);
ico.writeUInt16LE(32, 36);
for (let y = 0; y < size; y++) {
  for (let x = 0; x < size; x++) {
    const dx = Math.abs(x - 15.5);
    const dy = Math.abs(y - 15.5);
    if (Math.hypot(Math.max(0, dx - 8), Math.max(0, dy - 8)) > 7) continue;
    const arrow = (y >= 6 && y <= 15 && dx <= y - 5.5) ||
      (dx < 4 && y >= 15 && y <= 20) || (dx < 8 && y >= 23 && y <= 25);
    const bgra = arrow ? [255, 255, 255, 255] : [156 + x, 156 - 2 * y, 15, 255];
    ico.set(bgra, 62 + ((31 - y) * size + x) * 4);
  }
}
fs.writeFileSync(path.join(dir, 'capsflow.ico'), ico);

const rate = 24000;
const wav = Buffer.alloc(44 + rate / 2);
wav.write('RIFF');
wav.writeUInt32LE(wav.length - 8, 4);
wav.write('WAVEfmt ', 8);
wav.writeUInt32LE(16, 16);
wav.writeUInt16LE(1, 20);
wav.writeUInt16LE(1, 22);
wav.writeUInt32LE(rate, 24);
wav.writeUInt32LE(rate * 2, 28);
wav.writeUInt16LE(2, 32);
wav.writeUInt16LE(16, 34);
wav.write('data', 36);
wav.writeUInt32LE(wav.length - 44, 40);
for (let i = 0; i < rate / 4; i++) {
  const t = i / rate;
  const tone = (time, hz) => time <= 0 ? 0 :
    Math.sin(2 * Math.PI * time * hz) * Math.min(1, time * 160) * Math.exp(-25 * time);
  const sample = (tone(t, 660) + tone(t - 0.075, 990)) * Math.min(1, (0.25 - t) * 80);
  wav.writeInt16LE(Math.round(4800 * sample), 44 + i * 2);
}
fs.writeFileSync(path.join(dir, 'startup.wav'), wav);
