// Two players walk past one island at 1 m/s on crossing paths with 5 mm hand jitter. The ownership pass runs
// every 16 ticks at 64 Hz; this counts owner changes and ms per pass for hysteresis 0 against 2, and 1000 players.
import { pickOwner, sharedLevel } from "../../net/proximity.mjs";
const um = (x) => BigInt(Math.round(x * 1e6));
let seed = 7; const jitter = () => ((seed = (seed * 1103515245 + 12345) % 2147483648) / 2147483648 - 0.5) * 0.01;
const centre = [um(0.1), um(0.1), um(0.1)];
function run(hysteresis, players) {
	let owner = 0, flips = 0, ms = 0, passes = 0;
	for (let tick = 0; tick < 64 * 8; tick += 16) {
		const t = tick / 64, list = [];
		for (let p = 1; p <= players; p++) {
			const lane = p <= 2 ? 0 : 3 + p * 0.01, dir = p % 2 ? 1 : -1;
			list.push({ player: p, point: [um(-3.9 * dir + dir * t + jitter()), um(0.1 + lane + jitter()), um(0.1 + jitter())] });
		}
		const start = performance.now();
		const next = hysteresis ? pickOwner(centre, list, owner) : pickOwner(centre, list, 0);
		ms += performance.now() - start; passes++;
		if (next !== owner) flips++;
		owner = next;
	}
	return { flips, msPerPass: (ms / passes).toFixed(3) };
}
console.log("| players | hysteresis | owner changes in 8 s | ms per pass |\n|---|---|---|---|");
for (const players of [2, 1000]) for (const h of [0, 2]) {
	const r = run(h, players); console.log(`| ${players} | ${h ? 2 : 0} levels | ${r.flips} | ${r.msPerPass} |`);
}

// Two players standing either side of the island, 2 cm hand jitter: the case hysteresis exists for.
function stand(hysteresis, spread) {
	let owner = 0, flips = 0;
	for (let tick = 0; tick < 64 * 8; tick += 16) {
		const list = [1, 2].map((p) => ({ player: p,
			point: [um(0.1 + (p === 1 ? 0.13 : -0.13) + jitter() * spread), um(0.1 + jitter() * spread), um(0.1)] }));
		const next = pickOwner(centre, list, hysteresis ? owner : 0);
		if (next !== owner) flips++;
		owner = next;
	}
	return flips;
}
console.log("\n| standing, either side | hysteresis 0 | hysteresis 2 |\n|---|---|---|");
for (const spread of [1, 4]) console.log(`| hand jitter ${spread * 5} mm | ${stand(0, spread)} | ${stand(2, spread)} |`);
