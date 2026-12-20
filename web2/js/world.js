/* Connected top-down rooms: brewhouse, taproom, hop yard, forest, cave cellar. */
(function (global) {
	"use strict";

	const TILE = 16;
	const COLS = 20;
	const ROWS = 15;

	function grid(fill) {
		const rows = [];
		for (let y = 0; y < ROWS; y += 1) {
			let row = "";
			for (let x = 0; x < COLS; x += 1) {
				const edge = x === 0 || y === 0 || x === COLS - 1 || y === ROWS - 1;
				row += edge ? "#" : fill;
			}
			rows.push(row);
		}
		return rows;
	}

	function setCell(rows, x, y, ch) {
		rows[y] = rows[y].slice(0, x) + ch + rows[y].slice(x + 1);
	}

	function brewhouseMap() {
		const rows = grid(".");
		setCell(rows, 9, 14, "D");
		setCell(rows, 10, 14, "D");
		setCell(rows, 19, 7, "E");
		setCell(rows, 19, 8, "E");
		setCell(rows, 3, 12, "S");
		return rows;
	}

	function taproomMap() {
		const rows = grid(",");
		setCell(rows, 9, 0, "D");
		setCell(rows, 10, 0, "D");
		for (let x = 6; x <= 13; x += 1) setCell(rows, x, 10, "r");
		for (let x = 7; x <= 12; x += 1) setCell(rows, x, 11, "r");
		return rows;
	}

	function yardMap() {
		const rows = grid("g");
		for (let y = 1; y < ROWS - 1; y += 1) {
			setCell(rows, 9, y, "d");
			setCell(rows, 10, y, "d");
		}
		setCell(rows, 0, 7, "W");
		setCell(rows, 0, 8, "W");
		setCell(rows, 9, 0, "N");
		setCell(rows, 10, 0, "N");
		return rows;
	}

	function forestMap() {
		const rows = grid("g");
		for (let y = 1; y < ROWS - 1; y += 1) {
			setCell(rows, 9, y, "d");
			setCell(rows, 10, y, "d");
		}
		for (let x = 2; x < 18; x += 1) setCell(rows, x, 7, "d");
		setCell(rows, 9, 14, "N");
		setCell(rows, 10, 14, "N");
		setCell(rows, 3, 3, "~");
		setCell(rows, 4, 3, "~");
		setCell(rows, 16, 11, "~");
		setCell(rows, 2, 12, "c");
		setCell(rows, 17, 2, "c");
		setCell(rows, 2, 2, "c");
		setCell(rows, 17, 12, "c");
		return rows;
	}

	function caveMap() {
		const rows = [];
		for (let y = 0; y < ROWS; y += 1) {
			let row = "";
			for (let x = 0; x < COLS; x += 1) {
				const edge = x === 0 || y === 0 || x === COLS - 1 || y === ROWS - 1;
				row += edge ? "C" : "l";
			}
			rows.push(row);
		}
		setCell(rows, 3, 1, "S");
		return rows;
	}

	const ROOMS = {
		brewhouse: {
			id: "brewhouse",
			name: "Brewhouse",
			floor: "wood",
			wall: "wall_timber",
			map: brewhouseMap(),
			spawn: { x: 152, y: 176 },
			props: [
				{ kind: "mash", x: 40, y: 28, w: 32, h: 40, solid: true, interact: "mash" },
				{ kind: "kettle", x: 88, y: 28, w: 32, h: 40, solid: true, interact: "kettle" },
				{ kind: "sack", x: 24, y: 48, w: 16, h: 16, solid: true, interact: "mash" },
				{ kind: "fv", x: 48, y: 88, w: 24, h: 36, solid: true, interact: "fv" },
				{ kind: "filter", x: 120, y: 88, w: 24, h: 36, solid: true, interact: "filter" },
				{ kind: "bbt", x: 192, y: 88, w: 24, h: 36, solid: true, interact: "bbt" },
				{ kind: "barrel", x: 248, y: 48, w: 20, h: 24, solid: true },
				{ kind: "barrel_h", x: 248, y: 80, w: 20, h: 24, solid: true },
				{ kind: "lantern", x: 16, y: 16, w: 12, h: 20, solid: false },
				{ kind: "lantern", x: 288, y: 16, w: 12, h: 20, solid: false },
				{ kind: "stairs", x: 48, y: 176, w: 16, h: 24, solid: false, interact: "stairs" },
				{ kind: "chalkboard", x: 250, y: 176, w: 28, h: 24, solid: true, interact: "fest" },
			],
			doors: [
				{ x: 9, y: 14, to: "taproom", spawn: { x: 152, y: 28 } },
				{ x: 10, y: 14, to: "taproom", spawn: { x: 160, y: 28 } },
				{ x: 19, y: 7, to: "yard", spawn: { x: 28, y: 120 } },
				{ x: 19, y: 8, to: "yard", spawn: { x: 28, y: 128 } },
			],
		},
		taproom: {
			id: "taproom",
			name: "Taproom",
			floor: "timber",
			wall: "wall_timber",
			map: taproomMap(),
			spawn: { x: 152, y: 28 },
			props: [
				{ kind: "tapwall", x: 136, y: 20, w: 48, h: 32, solid: true, interact: "taps" },
				{ kind: "chalkboard", x: 24, y: 20, w: 28, h: 24, solid: true, interact: "menu" },
				{ kind: "table", x: 40, y: 96, w: 24, h: 20, solid: true, interact: "T1", badge: "T1" },
				{ kind: "table", x: 104, y: 96, w: 24, h: 20, solid: true, interact: "T2", badge: "T2" },
				{ kind: "table", x: 184, y: 96, w: 24, h: 20, solid: true, interact: "B1", badge: "B1" },
				{ kind: "table", x: 248, y: 96, w: 24, h: 20, solid: true, interact: "B2", badge: "B2" },
				{ kind: "stool", x: 48, y: 120, w: 12, h: 16, solid: true },
				{ kind: "stool", x: 112, y: 120, w: 12, h: 16, solid: true },
				{ kind: "stool", x: 192, y: 120, w: 12, h: 16, solid: true },
				{ kind: "stool", x: 256, y: 120, w: 12, h: 16, solid: true },
				{ kind: "lantern", x: 16, y: 16, w: 12, h: 20, solid: false },
				{ kind: "lantern", x: 288, y: 16, w: 12, h: 20, solid: false },
			],
			doors: [
				{ x: 9, y: 0, to: "brewhouse", spawn: { x: 152, y: 196 } },
				{ x: 10, y: 0, to: "brewhouse", spawn: { x: 160, y: 196 } },
			],
			seats: {
				T1: { x: 44, y: 88 },
				T2: { x: 108, y: 88 },
				B1: { x: 188, y: 88 },
				B2: { x: 252, y: 88 },
			},
		},
		yard: {
			id: "yard",
			name: "Hop Yard",
			floor: "grass",
			wall: "wall_timber",
			map: yardMap(),
			spawn: { x: 28, y: 120 },
			props: [
				{ kind: "hop", x: 48, y: 32, w: 16, h: 32, solid: true, interact: "harvest" },
				{ kind: "hop", x: 80, y: 32, w: 16, h: 32, solid: true, interact: "harvest" },
				{ kind: "hop", x: 208, y: 32, w: 16, h: 32, solid: true, interact: "harvest" },
				{ kind: "hop", x: 240, y: 32, w: 16, h: 32, solid: true, interact: "harvest" },
				{ kind: "bed", x: 40, y: 160, w: 24, h: 16, solid: true, interact: "water" },
				{ kind: "bed", x: 72, y: 160, w: 24, h: 16, solid: true, interact: "water" },
				{ kind: "bench", x: 200, y: 168, w: 32, h: 20, solid: true, interact: "bench" },
				{ kind: "well", x: 248, y: 96, w: 20, h: 20, solid: true, interact: "water" },
			],
			npcs: [
				{ kind: "thorne", x: 208, y: 140, facing: "down", interact: "thorne" },
			],
			doors: [
				{ x: 0, y: 7, to: "brewhouse", spawn: { x: 288, y: 120 } },
				{ x: 0, y: 8, to: "brewhouse", spawn: { x: 288, y: 128 } },
				{ x: 9, y: 0, to: "forest", spawn: { x: 152, y: 196 } },
				{ x: 10, y: 0, to: "forest", spawn: { x: 160, y: 196 } },
			],
		},
		forest: {
			id: "forest",
			name: "Forest",
			floor: "grass",
			wall: "pinewall",
			map: forestMap(),
			spawn: { x: 152, y: 196 },
			props: [
				{ kind: "pine", x: 24, y: 24, w: 16, h: 32, solid: true },
				{ kind: "pine", x: 56, y: 40, w: 16, h: 32, solid: true },
				{ kind: "pine", x: 248, y: 24, w: 16, h: 32, solid: true },
				{ kind: "pine", x: 272, y: 56, w: 16, h: 32, solid: true },
				{ kind: "pine", x: 32, y: 168, w: 16, h: 32, solid: true },
				{ kind: "pine", x: 264, y: 168, w: 16, h: 32, solid: true },
				{ kind: "pump", x: 136, y: 40, w: 16, h: 24, solid: true, interact: "pump" },
				{ kind: "plant", x: 64, y: 120, w: 12, h: 12, solid: false, interact: "forage", label: "Yarrow" },
				{ kind: "plant", x: 220, y: 88, w: 12, h: 12, solid: false, interact: "forage", label: "Wild Mint" },
				{ kind: "wild_hop", x: 40, y: 176, w: 16, h: 20, solid: false, interact: "clearing", label: "Moss Clearing" },
				{ kind: "wild_hop", x: 272, y: 24, w: 16, h: 20, solid: false, interact: "clearing", label: "Fern Hollow" },
				{ kind: "wild_hop", x: 24, y: 24, w: 16, h: 20, solid: false, interact: "clearing", label: "Cedar Nook" },
				{ kind: "wild_hop", x: 280, y: 176, w: 16, h: 20, solid: false, interact: "clearing", label: "Oak Ring" },
			],
			doors: [
				{ x: 9, y: 14, to: "yard", spawn: { x: 152, y: 28 } },
				{ x: 10, y: 14, to: "yard", spawn: { x: 160, y: 28 } },
			],
		},
		cave: {
			id: "cave",
			name: "Cave Cellar",
			floor: "lime",
			wall: "wall_cave",
			map: caveMap(),
			spawn: { x: 56, y: 36 },
			props: [
				{ kind: "loop_copper", x: 64, y: 48, w: 24, h: 24, solid: false, interact: "pipes" },
				{ kind: "loop_blue", x: 120, y: 48, w: 24, h: 24, solid: false, interact: "pipes" },
				{ kind: "loop_green", x: 176, y: 48, w: 24, h: 24, solid: false, interact: "pipes" },
				{ kind: "barrel", x: 48, y: 120, w: 20, h: 24, solid: true },
				{ kind: "barrel", x: 80, y: 128, w: 20, h: 24, solid: true },
				{ kind: "barrel_h", x: 220, y: 140, w: 20, h: 24, solid: true },
				{ kind: "rock", x: 250, y: 48, w: 16, h: 16, solid: true },
				{ kind: "rock", x: 40, y: 180, w: 16, h: 16, solid: true },
				{ kind: "fv", x: 140, y: 120, w: 24, h: 36, solid: true, interact: "fv" },
				{ kind: "bbt", x: 180, y: 120, w: 24, h: 36, solid: true, interact: "bbt" },
				{ kind: "stairs", x: 48, y: 16, w: 16, h: 24, solid: false, interact: "stairs_up" },
				{ kind: "chalkboard", x: 240, y: 180, w: 28, h: 24, solid: true, interact: "decor" },
			],
			doors: [],
		},
	};

	function tileAt(room, px, py) {
		const tx = Math.floor(px / TILE);
		const ty = Math.floor(py / TILE);
		if (ty < 0 || tx < 0 || ty >= ROWS || tx >= COLS) return "#";
		return room.map[ty][tx];
	}

	function solidTile(ch) {
		return ch === "#" || ch === "C" || ch === "~";
	}

	function blocked(room, x, y, w, h) {
		const samples = [
			[x + 2, y + h - 2],
			[x + w - 3, y + h - 2],
			[x + 2, y + h - 8],
			[x + w - 3, y + h - 8],
		];
		for (let i = 0; i < samples.length; i += 1) {
			if (solidTile(tileAt(room, samples[i][0], samples[i][1]))) return true;
		}
		const props = room.props || [];
		for (let i = 0; i < props.length; i += 1) {
			const p = props[i];
			if (!p.solid) continue;
			if (x < p.x + p.w && x + w > p.x && y + h - 8 < p.y + p.h && y + h > p.y + 8) return true;
		}
		const npcs = room.npcs || [];
		for (let i = 0; i < npcs.length; i += 1) {
			const n = npcs[i];
			if (x < n.x + 14 && x + w > n.x + 2 && y + h > n.y + 8 && y < n.y + 22) return true;
		}
		return false;
	}

	function doorAt(room, x, y) {
		const tx = Math.floor((x + 8) / TILE);
		const ty = Math.floor((y + 20) / TILE);
		const doors = room.doors || [];
		for (let i = 0; i < doors.length; i += 1) {
			if (doors[i].x === tx && doors[i].y === ty) return doors[i];
		}
		return null;
	}

	function nearestInteract(room, player, extras) {
		const cx = player.x + 8;
		const cy = player.y + 16;
		let best = null;
		let bestD = 28;
		function consider(item, ix, iy) {
			const d = Math.hypot(cx - ix, cy - iy);
			if (d < bestD) {
				bestD = d;
				best = item;
			}
		}
		(room.props || []).forEach((p) => {
			if (p.interact) consider(p, p.x + p.w / 2, p.y + p.h / 2);
		});
		(room.npcs || []).forEach((n) => {
			if (n.interact) consider(n, n.x + 8, n.y + 16);
		});
		(extras || []).forEach((n) => consider(n, n.x + 8, n.y + 16));
		return best;
	}

	global.NL2World = {
		TILE, COLS, ROWS, ROOMS,
		tileAt, blocked, doorAt, nearestInteract,
	};
}(window));
