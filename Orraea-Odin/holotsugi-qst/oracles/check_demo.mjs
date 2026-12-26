// Runs the rule that stands in the demo page and compares it with the Odin run: the whole recorded life, and three wrong cells healing.
// Usage: node check_demo.mjs PAGE RUN_JSON
import { readFileSync } from "node:fs"
const page = readFileSync(process.argv[2], "utf8"), facts = JSON.parse(readFileSync(process.argv[3], "utf8")).facts
const rule = page.match(/<script id="rule">([\s\S]*?)<\/script>/)[1]
const { WORDS, LAWS, ones, see, rest, regrowOnce, read } = new Function(rule + "\nreturn { WORDS, LAWS, ones, see, rest, regrowOnce, read }")()
let checks = 0, wrong = 0
const check = (good, what) => { checks++; if (!good && wrong++ < 10) console.log("  wrong:", what) }
LAWS.forEach((laws, c) => check(laws.length === 13 && WORDS.every(w => laws.every(l => !(ones(w & l) & 1) && l >>> c & 1)), `laws of cell ${c}`))
const weights = Array(33).fill(0)
WORDS.forEach(w => weights[ones(w)]++)
check(weights.join() === facts.sheets_by_filled_cells.join(), "weights")
const flat = facts.trace_act_input_body_still_answer
let body = 0
for (let t = 0; t < flat.length; t += 5) {
  const [act, input, after, still, answer] = flat.slice(t, t + 5)
  let left = 0
  if (input > [2 ** 32 - 1, 2 ** 32 - 1, 0, 255, 2 ** 32 - 1][act]) { /* refused */ }
  else if (act === 0) body = input
  else if (act === 1) body = see(body, input)
  else if (act === 2) body = rest(body)
  else if (act === 3) body = (body ^ WORDS[input]) >>> 0
  else for (left = input, body = (body & ~left) >>> 0; left;) { const [w, still] = regrowOnce(body, left); body = w; if (still === left) break; left = still }
  check(body === after && left === still && read(body) === answer, `step ${t / 5}`)
}
for (let a = 0; a < 32; a++) for (let b = a; b < 32; b++) for (let c = b; c < 32; c++) {
  let w = (WORDS[75] ^ (1 << a | 1 << b | 1 << c)) >>> 0
  for (let i = 0; i < 6; i++) w = rest(w)
  check(w === WORDS[75], `three wrong cells ${a} ${b} ${c}`)
}
console.log(`DEMO_RULE_CHECKS=${checks} MISMATCHES=${wrong}`)
process.exit(wrong ? 1 : 0)
