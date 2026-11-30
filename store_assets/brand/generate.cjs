// Install @resvg/resvg-js@2.6.2 (or make it available via NODE_PATH),
// then run: node store_assets/brand/generate.cjs
const fs = require('node:fs');
const path = require('node:path');
const { Resvg } = require('@resvg/resvg-js');

const root = path.resolve(__dirname, '../..');
const mobile = 'frontend/mobile';
const web = `${mobile}/web`;
const android = `${mobile}/android/app/src/main/res`;
const full = fs.readFileSync(path.join(__dirname, 'l2-a.svg'), 'utf8');
const small = fs.readFileSync(path.join(__dirname, 'l2-a-small.svg'), 'utf8');
const foreground = full.replace(/^[ \t]*<rect [^>]+\/>\r?\n/m, '');
const lime = full.match(/<rect [^>]+fill="(#[a-f0-9]{6})"/)[1];
const square = `<rect width="64" height="64" fill="${lime}"/>`;
const layer = (svg, scale, background) => svg.replace(
  /(<\/title>)([\s\S]*)(<\/svg>)/,
  `$1${background ? square : ''}<g transform="translate(32 32) scale(${scale}) translate(-32 -32)">$2</g>$3`,
);
const opaque = layer(foreground, 1, true);
const maskable = layer(foreground, 0.85, true);
// 108dp canvas; 0.69 keeps all ink inside the central 66dp circle.
const adaptive = layer(foreground, 0.69, false);

function save(relativePath, data) {
  const target = path.join(root, relativePath);
  fs.mkdirSync(path.dirname(target), { recursive: true });
  fs.writeFileSync(target, data);
}
function png(relativePath, svg, width) {
  const render = new Resvg(svg, { fitTo: { mode: 'width', value: width } }).render();
  save(relativePath, render.asPng());
}

for (const [density, size] of Object.entries({ mdpi: 48, hdpi: 72, xhdpi: 96, xxhdpi: 144, xxxhdpi: 192 })) {
  const dir = `${android}/mipmap-${density}`;
  png(`${dir}/ic_launcher.png`, full, size);
  png(`${dir}/ic_launcher_foreground.png`, adaptive, size * 108 / 48);
}
save(`${android}/values/launcher_icon.xml`, `<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <color name="launcher_background">${lime}</color>\n</resources>\n`);
save(`${web}/icons/app.svg`, full);
for (const size of [192, 512]) {
  png(`${web}/icons/Icon-${size}.png`, full, size);
  png(`${web}/icons/Icon-maskable-${size}.png`, maskable, size);
}
png(`${web}/icons/apple-touch-icon.png`, opaque, 180);
png(`${web}/favicon.png`, small, 32);
png(`${mobile}/assets/brand/home-mark.png`, small, 96);
png('store_assets/icon-512.png', opaque, 512);
