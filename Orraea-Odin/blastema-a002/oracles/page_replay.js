// Runs the page's own cell on the final lives and compares with the sealed table. usage: node page_replay.js PACKAGE_DIR LIVES_CSV
"use strict";
const fs = require("fs"), [, , pkg, table] = process.argv, M = (1n << 64n) - 1n;
const html = fs.readFileSync(pkg + "/demo/blastema.html", "utf8");
const part = (a, b) => html.slice(html.indexOf(a), html.indexOf(b));
const { born, read, step, see, ROWS, TEXT, NAMES } = new Function(part("const LANES", "let cells") + ";const TEXT=" + html.match(/TEXT=(\{.*?\}),NAMES=/s)[1] + ",NAMES=" + html.match(/,NAMES=(\{.*\});/)[1] + ";return{born,read,step,see,ROWS,TEXT,NAMES}")();
const mix = (h, w) => { let z = ((h ^ w) * 0x9E3779B97F4A7C15n) & M; z = ((z ^ (z >> 32n)) * 0xD6E8FEB86659FD93n) & M; z ^= z >> 29n; return ((((z << 23n) | (z >> 41n)) & M) + 0x632BE59BD9B4E019n) & M };
const luck = s => { const next = () => { s = (s + 0x9E3779B97F4A7C15n) & M; let z = s; z = ((z ^ (z >> 30n)) * 0xBF58476D1CE4E5B9n) & M; z = ((z ^ (z >> 27n)) * 0x94D049BB133111EBn) & M; return z ^ (z >> 31n) }; return n => Number((next() * BigInt(n)) >> 64n) };
const homes = [0, 1].flatMap(p => [1, 6, 11, 16, 22, 27, 32, 37].flatMap(n => [9, 18, 45, 130].map(d => [p, n, d])));
function* life(seed) {
	const below = luck(seed);
	let at = below(64), key = below(15) + 1, stay = below(homes[at][2]) + 1, left = 256 + below(513);
	for (let t = 0; t < 1536; t++) {
		if (!left) { at = (at + 1 + below(63)) % 64; left = 256 + below(513); stay = Math.min(stay, homes[at][2]) }
		const [prey, noise, dwell] = homes[at];
		if (!stay) { const k = below(14) + 1; key = k + (k >= key); stay = 1 + below(2 * dwell - 1) }
		left--; stay--;
		let mask;
		if (prey) { let lane = key; if (below(100) < noise) lane = (key + 1 + below(15)) & 15; mask = 1 << lane }
		else { mask = ROWS[key]; for (let i = 0; i < 16; i++) if (below(100) < noise) mask ^= 1 << i }
		yield [see(mask, prey), key];
	}
}
const [head, ...rows] = fs.readFileSync(table, "utf8").trim().split("\n").map(l => l.replaceAll('"', "").split(","));
let checks = 0, bad = 0;
for (let i = 0; i < 40; i++) {
	const cells = NAMES.cells.map(([f]) => [f, born(read(TEXT[f])), 0]);
	for (const [x, key] of life(mix(54n << 32n, BigInt(i)))) for (const c of cells) c[2] += step(c[1], x, key);
	for (const [f, , n] of cells) { checks++; if (n !== Number(rows[i][head.indexOf(f)])) { bad++; console.log("MISMATCH", f, i, n) } }
}
console.log(`page checks ${checks} mismatches ${bad}`);
process.exit(bad ? 1 : 0);
