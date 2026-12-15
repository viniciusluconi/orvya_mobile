// Monta as capturas da App Store do iPad (13", 2064 x 2752) no estilo das do iPhone (ios/store/screenshots/pt-BR):
// fundo azul-marinho, rótulo, título com destaque em azul, o iPad com a tela real e recortes ampliados da tela.
// As telas vêm do passo "Telas da loja no iPad" do CI (LayoutPreviewTests.testStoreScreens, artefato store-ipad/):
//   python3 prepare.py <artefato>/ios/build/store-ipad /tmp/telas
//   PW_PATH=$(node -e "console.log(require.resolve('playwright'))") node compose.mjs /tmp/telas ../screenshots-ipad/pt-BR
// Uso: node compose.mjs <pasta-das-telas> <pasta-de-saída> [slide...]
import { createRequire } from 'node:module';
const { chromium } = createRequire(import.meta.url)(require_resolve());
function require_resolve() { return process.env.PW_PATH || 'playwright'; }
import fs from 'node:fs';
import path from 'node:path';

const here = path.dirname(new URL(import.meta.url).pathname);
const [rawDir, outDir, ...only] = process.argv.slice(2);
const W = 2064, H = 2752;
const asset = (f) => 'data:' + (f.endsWith('.svg') ? 'image/svg+xml' : 'image/png') + ';base64,' + fs.readFileSync(f).toString('base64');
const logo = asset(path.join(here, 'assets/logo.svg'));
const emblem = asset(path.join(here, 'assets/captain-emblem.png'));
const shot = (name) => asset(path.join(rawDir, name + '.png'));

// Tela do iPad 13" (2064 x 2752 px) desenhada na escala `s`, com a moldura preta e os cantos arredondados.
function ipad({ img, x, y, w, rot = 0, z = 1 }) {
  const s = w / 2064, h = Math.round(2752 * s), bezel = Math.round(w * 0.028), r = Math.round(w * 0.06);
  return `<div class="ipad" style="left:${x}px;top:${y}px;width:${w + 2 * bezel}px;height:${h + 2 * bezel}px;border-radius:${r + bezel}px;padding:${bezel}px;transform:rotate(${rot}deg);z-index:${z}">
    <img src="${img}" style="width:${w}px;height:${h}px;border-radius:${r}px"></div>`;
}

// Recorte ampliado de uma área da tela (coordenadas em px da captura), num cartão branco com sombra e o marcador azul.
function callout({ img, crop: [cx, cy, cw, ch], x, y, w, marker = 'right', pad = 0 }) {
  const s = w / cw, h = Math.round(ch * s);
  const m = marker === 'right' ? `<span class="marker" style="right:-26px;top:-26px"></span>` :
            marker === 'left' ? `<span class="marker" style="left:-26px;top:-26px"></span>` : '';
  return `<div class="callout" style="left:${x}px;top:${y}px;width:${w + 2 * pad}px;height:${h + 2 * pad}px;padding:${pad}px">
    <div style="width:${w}px;height:${h}px;overflow:hidden;border-radius:${pad ? 18 : 34}px;position:relative">
      <img src="${img}" style="position:absolute;left:${-cx * s}px;top:${-cy * s}px;width:${2064 * s}px;height:${2752 * s}px"></div>${m}</div>`;
}

const tag = (t) => `<div class="tag"><span></span>${t}</div>`;

const css = `
* { margin:0; padding:0; box-sizing:border-box }
body { width:${W}px; height:${H}px; overflow:hidden; font-family:'Inter Display','Inter',sans-serif; -webkit-font-smoothing:antialiased }
.bg { position:absolute; inset:0; background:
  radial-gradient(1400px 1100px at 0% 0%, #1c3d63 0%, rgba(28,61,99,0) 70%),
  linear-gradient(165deg, #12304f 0%, #0c2540 38%, #081d33 70%, #061626 100%) }
.tile { position:absolute; border-radius:96px; background:linear-gradient(150deg, rgba(31,82,140,.55), rgba(22,62,112,.35)); border:3px solid rgba(90,150,220,.18) }
.ring { position:absolute; border-radius:38%; border:150px solid rgba(40,90,150,.16) }
.head { position:absolute; left:150px; right:150px; top:250px; color:#fff }
.tag { display:flex; align-items:center; gap:30px; font:700 50px 'Inter'; letter-spacing:.2em; color:#7cbcff; margin-bottom:46px }
.tag span { width:44px; height:44px; border-radius:11px; background:#2781f6 }
h1 { font:700 150px/1.06 'Inter Display'; letter-spacing:-.02em }
h1 em { font-style:normal; color:#7ac0ff }
p.sub { margin-top:46px; font:500 62px/1.3 'Inter'; color:#c3d2e3 }
.logo { height:96px; margin-bottom:70px; display:block }
.ipad { position:absolute; background:#0d0f12; box-shadow: 0 0 0 4px #2b2f36, 0 0 0 9px #0a0b0d, 0 60px 140px rgba(0,0,0,.55) }
.ipad img { display:block }
.callout { position:absolute; background:#fff; border-radius:40px; z-index:5; box-shadow:0 40px 90px rgba(0,0,0,.45), 0 6px 18px rgba(0,0,0,.25) }
.marker { position:absolute; width:62px; height:62px; border-radius:16px; background:#2781f6; box-shadow:0 10px 30px rgba(39,129,246,.5) }
.dot { position:absolute; width:62px; height:62px; border-radius:50%; background:#2781f6; border:8px solid #fff; box-shadow:0 10px 30px rgba(39,129,246,.5); z-index:6 }
/* Captain */
.cap .bg { background: radial-gradient(1500px 1200px at 50% 12%, #2b2e6e 0%, rgba(43,46,110,0) 70%), linear-gradient(180deg, #0f1f3e 0%, #12193d 45%, #070d1c 100%) }
.cap .head { text-align:center; top:860px }
.pill { display:inline-flex; gap:20px; align-items:center; padding:22px 44px; border-radius:60px; background:rgba(255,255,255,.07); border:2px solid rgba(255,255,255,.22); font:700 44px 'Inter'; letter-spacing:.18em; color:#dfe6f5; margin-bottom:60px }
.cap h1 { font-size:176px }
.cap h1 em { background:linear-gradient(90deg,#7cc4ff,#a98bff); -webkit-background-clip:text; color:transparent }
.cap h2 { font:700 104px/1.1 'Inter Display'; color:#e7ecf7; margin-top:14px }
.cap p.sub { color:#c9d0e6 }
.emblem { position:absolute; left:50%; top:20px; width:1500px; transform:translateX(-50%) }
.star { position:absolute; color:#fff; font-size:60px; text-shadow:0 0 30px #9fb8ff }
`;

// Slide de uma tela: rótulo, título e subtítulo no topo; o iPad embaixo, à direita, saindo pela borda de baixo;
// recortes ampliados por cima (cada um com `crop` em px da captura e a posição no slide).
function single({ label, logoTop = false, title, sub, img, calls = [], deco = '' }) {
  return `<div class="bg"></div>${deco}
    <div class="head">${logoTop ? `<img class="logo" src="${logo}">` : tag(label)}<h1>${title}</h1><p class="sub">${sub}</p></div>
    ${ipad({ img, x: 330, y: 1010, w: 1560 })}
    ${calls.map((c) => callout({ img, ...c })).join('')}`;
}

const tiles = (list) => list.map(([x, y, s]) => `<div class="tile" style="left:${x}px;top:${y}px;width:${s}px;height:${s}px"></div>`).join('');

const slides = {
  '01-captain': () => `<div class="cap"><div class="bg"></div>
    <img class="emblem" src="${emblem}">
    <span class="star" style="left:140px;top:1760px;font-size:40px">✦</span><span class="star" style="right:150px;top:1620px">✦</span>
    <div class="head"><div class="pill">✦ NOVIDADE NO ORVYA</div>
      <h1>Chegou o <em>Captain</em>,</h1><h2>o agente de IA do Orvya</h2>
      <p class="sub">Prazos, resumos e minutas: é só pedir.</p></div>
    ${ipad({ img: shot('loja-01-captain-nova'), x: 60, y: 1760, w: 1030, rot: -5, z: 1 })}
    ${ipad({ img: shot('loja-01-captain-conversa'), x: 890, y: 1660, w: 1090, rot: 4, z: 2 })}
  </div>`,
  '02-processos': () => single({
    logoTop: true, title: 'Todos os seus<br>processos <em>à mão</em>',
    sub: 'Busque, filtre e consulte cada caso onde estiver.', img: shot('loja-02-processos'),
    deco: `<div class="ring" style="left:1180px;top:-260px;width:1300px;height:1300px"></div>`,
    calls: [{ crop: [280, 280, 1440, 215], x: 100, y: 1235, w: 1520, marker: 'right' }],
  }),
  '03-publicacoes': () => single({
    label: 'INTIMAÇÕES', title: 'Publicações<br>monitoradas <em>todo dia</em>',
    sub: 'Receba, leia e trate cada intimação pelo iPad.', img: shot('loja-03-publicacoes'),
    deco: tiles([[-120, 60, 300], [1480, 140, 380]]),
    calls: [{ crop: [330, 445, 1400, 290], x: 90, y: 1345, w: 1620, marker: 'right' }],
  }),
  '04-agenda': () => single({
    label: 'CALENDÁRIO', title: 'Agenda e prazos<br><em>sempre à vista</em>',
    sub: 'Audiências, prazos e compromissos do escritório, dia a dia.', img: shot('loja-04-agenda'),
    deco: tiles([[1560, 90, 340], [-140, 1900, 300]]),
    calls: [{ crop: [330, 200, 1410, 330], x: 90, y: 1150, w: 1520, marker: 'right' },
            { crop: [330, 628, 1410, 118], x: 470, y: 1640, w: 1460, marker: 'left' }],
  }),
  '05-lembretes': () => single({
    label: 'LEMBRETES', title: 'Seja avisado antes<br>de <em>cada audiência</em>',
    sub: 'Escolha com quantas horas ou dias de antecedência quer ser avisado.', img: shot('loja-05-audiencia'),
    deco: tiles([[1520, 110, 350], [-150, 1500, 300]]),
    calls: [{ crop: [470, 860, 1130, 170], x: 150, y: 1600, w: 1420, marker: 'none', pad: 44 },
            { crop: [470, 1440, 1130, 220], x: 520, y: 2040, w: 1380, marker: 'right', pad: 44 }],
  }),
  '06-assinatura': () => single({
    label: 'DOCUMENTOS', title: 'Assinatura eletrônica<br><em>sem sair do app</em>',
    sub: 'Escolha documentos do Orvya e envie para assinatura em poucos toques.', img: shot('loja-06-envelope'),
    deco: tiles([[1500, 120, 360], [-160, 700, 280]]),
    calls: [{ crop: [470, 1318, 1120, 132], x: 300, y: 1960, w: 1400, marker: 'right' },
            { crop: [840, 1866, 770, 140], x: 980, y: 2380, w: 960, marker: 'none' }],
  }),
};

const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: W, height: H }, deviceScaleFactor: 1 });
fs.mkdirSync(outDir, { recursive: true });
for (const [name, html] of Object.entries(slides)) {
  if (only.length && !only.includes(name)) continue;
  await page.setContent(`<!doctype html><html><head><meta charset="utf-8"><style>${css}</style></head><body>${html()}</body></html>`);
  await page.evaluate(() => document.fonts.ready);
  await page.screenshot({ path: path.join(outDir, name + '.png') });
  console.log('ok', name);
}
await browser.close();
