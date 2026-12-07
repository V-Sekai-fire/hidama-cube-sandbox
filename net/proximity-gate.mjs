// The Morton-proximity owner rule: nearest by shared prefix wins, the radius is a level, hysteresis holds,
// a holder pins, an absent owner returns the island to the server. Planted: a rule that ignores hysteresis flips.
import { suite } from "./check.mjs";
import { sharedLevel, pickOwner, RADIUS_LEVEL } from "./proximity.mjs";

const m = (x, y, z) => [BigInt(Math.round(x * 1e6)), BigInt(Math.round(y * 1e6)), BigInt(Math.round(z * 1e6))];
const centre = m(0.1, 0.1, 0.1);
const eq = (got, want, what) => { if (got !== want) throw new Error(`${what}: got ${got}, want ${want}`); };

const s = suite("proximity-gate");
s.test("a point shares all 64 levels with itself", () => eq(sharedLevel(centre, centre), 64, "level"));
s.test("the nearer of two players wins", () =>
	eq(pickOwner(centre, [{ player: 1, point: m(0.9, 0.1, 0.1) }, { player: 2, point: m(0.15, 0.1, 0.1) }]), 2, "owner"));
s.test("nobody within the radius level: the server owns it", () =>
	eq(pickOwner(centre, [{ player: 1, point: m(40, 0, 0) }]), 0, "owner"));
s.test("the current owner keeps it against a slightly nearer player", () => {
	const players = [{ player: 1, point: m(0.5, 0.1, 0.1) }, { player: 2, point: m(0.2, 0.1, 0.1) }];
	eq(pickOwner(centre, players, 1), 1, "owner");
});
s.test("a much nearer player takes it", () => {
	const players = [{ player: 1, point: m(0.9, 0.1, 0.1) }, { player: 2, point: m(0.1001, 0.1, 0.1) }];
	eq(pickOwner(centre, players, 1), 2, "owner");
});
s.test("a holder pins the island", () =>
	eq(pickOwner(centre, [{ player: 2, point: m(0.1, 0.1, 0.1) }], 0, 7), 7, "owner"));
s.test("an owner who left gives it back", () => eq(pickOwner(centre, [], 1), 0, "owner"));
s.test("planted: without hysteresis the slightly nearer player would take it", () => {
	const players = [{ player: 1, point: m(0.5, 0.1, 0.1) }, { player: 2, point: m(0.2, 0.1, 0.1) }];
	const levels = players.map((p) => sharedLevel(centre, p.point));
	if (!(levels[1] > levels[0])) throw new Error(`control is vacuous: levels ${levels}`);
	eq(pickOwner(centre, players, 0), 2, "owner with no incumbent");
});
s.test("the radius level is a 2^20 µm cell", () => eq(RADIUS_LEVEL, 44, "level"));
await s.run();
