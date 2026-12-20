/* Playable brewery state and Phase 1–3 systems for the web client. */
(function (global) {
	"use strict";

	const D = global.NLData;

	function tank(id, kind, capacity, x, y, stack) {
		return {
			id, kind, capacity, x, y,
			currentBbl: 0,
			fillLevel: 0,
			beer: "",
			quality: 0,
			stack: stack || 0,
			rotation: 0,
		};
	}

	function freshPlayer(area) {
		const spawn = D.AREA_SPAWNS[area || "floor"] || D.AREA_SPAWNS.floor;
		return {
			x: spawn.x,
			y: spawn.y,
			vx: 0,
			vy: 0,
			facing: spawn.facing,
			moving: false,
			anim: 0,
			frame: 0,
			target: null,
			dest: null,
			carried: D.CARRY_BY_AREA[area || "floor"] || "sack",
		};
	}

	function freshState() {
		return {
			screen: "title",
			area: "floor",
			breweryName: "Liquid Bliss",
			logo: D.STARTER_LOGO_PRESETS[0],
			brewer: D.STARTER_BREWER_PRESETS[0],
			setupTier: "fast",
			cash: 2400,
			prestige: 0,
			month: 3,
			day: 1,
			minute: 6 * 60,
			time: 0,
			viewW: 960,
			viewH: 640,
			brewhouses: 1,
			brewhouseBbl: 5,
			player: freshPlayer("floor"),
			input: { left: false, right: false, up: false, down: false, interact: false },
			touchDir: { x: 0, y: 0 },
			near: null,
			npcs: [],
			thorne: { x: 168, y: 268, anim: 0, facing: "down" },
			brew: {
				active: false,
				step: "idle",
				elapsed: 0,
				batch: 0,
				koBbl: 0,
				quality: 0,
				cip: "",
			},
			tanks: [
				tank("fv1", "FV", 5, 220, 210, 0),
				tank("fv2", "FV", 5, 300, 210, 0),
				tank("filter", "Filter", 5, 390, 250, 0),
				tank("bbt1", "BBT", 5, 480, 210, 0),
			],
			beers: [],
			tutorial: { x: 16, y: 16, step: "Weigh grain, mash, boil, then knockout at 4.5 BBL." },
			place: { active: false, kind: "FV", x: 260, y: 280, rotation: 0, valid: true, w: 48, h: 72 },
			stackPick: null,
			orders: [],
			selectedOrder: -1,
			comments: [],
			commentSeq: 0,
			cattyCount: 0,
			fest: { prompted: false, entered: null, awards: null, answered: "" },
			forest: {
				mapOpen: false,
				pump: true,
				springs: [
					{ id: "willow", name: "Willow Spring", x: 180, y: 140 },
					{ id: "gypsum", name: "Gypsum Spring", x: 520, y: 360 },
				],
				clearings: [
					{ id: "moss", name: "Moss Clearing", x: 90, y: 300 },
					{ id: "fern", name: "Fern Hollow", x: 610, y: 120 },
					{ id: "cedar", name: "Cedar Nook", x: 400, y: 420 },
				],
				plants: [
					{ id: "yarrow", name: "Yarrow", x: 240, y: 200, cue: true },
					{ id: "mint", name: "Wild Mint", x: 330, y: 260, cue: true },
				],
			},
			breeding: {
				mother: hopGenome("XX", "Cascade", 7.2, 4.1),
				father: hopGenome("XY", "Male Donor", 3.4, 6.8),
				child: null,
				fruit: "orange",
			},
			cave: {
				zoom: 1,
				loop: { id: "north", name: "North Cellar", tanks: ["fv1", "fv2", "bbt1"], upgrades: [], ops: [] },
				pipes: [
					{ role: "yeast", x1: 80, y1: 80, x2: 220, y2: 80 },
					{ role: "airflow", x1: 80, y1: 120, x2: 220, y2: 160 },
					{ role: "cip", x1: 80, y1: 200, x2: 260, y2: 200 },
					{ role: "transfer", x1: 80, y1: 250, x2: 280, y2: 250 },
				],
				decor: [],
			},
			site: {
				building: [[0, 0], [1, 0], [0, 1], [1, 1]],
				prepared: [],
				heavy: [],
				roofs: [],
			},
			toast: "",
			downloadOpen: false,
		};
	}

	function hopGenome(karyotype, name, citrus, dank) {
		return {
			karyotype,
			name,
			axes: {
				citrus, tropical: 4.2, berry_stonefruit: 3.6, floral: 5.1,
				herbal_spicy: 3.8, pine_resin: 4.4, dank, aa: 6.5,
			},
		};
	}

	function applyFill(t) {
		t.fillLevel = t.capacity <= 0 ? 0 : Math.max(0, Math.min(1, t.currentBbl / t.capacity));
		return t;
	}

	function toast(state, message) {
		state.toast = message;
		return message;
	}

	function placePlayer(state, area) {
		const spawn = D.AREA_SPAWNS[area] || D.AREA_SPAWNS.floor;
		state.player.x = spawn.x;
		state.player.y = spawn.y;
		state.player.facing = spawn.facing;
		state.player.vx = 0;
		state.player.vy = 0;
		state.player.moving = false;
		state.player.target = null;
		state.player.dest = null;
		state.player.carried = D.CARRY_BY_AREA[area] || "sack";
	}

	function applyIdentity(state, name, logo, brewer, tier) {
		state.breweryName = (name || "").trim() || D.STARTER_BREWERY_NAMES[0];
		state.logo = logo || D.STARTER_LOGO_PRESETS[0];
		state.brewer = brewer || D.STARTER_BREWER_PRESETS[0];
		state.setupTier = tier;
		state.screen = "play";
		state.area = "floor";
		placePlayer(state, "floor");
		seedTaproom(state);
		maybeFestMorning(state);
		return state;
	}

	function quickStart(state) {
		return applyIdentity(
			state,
			D.pick(D.STARTER_BREWERY_NAMES),
			D.pick(D.STARTER_LOGO_PRESETS),
			D.pick(D.STARTER_BREWER_PRESETS),
			"fast",
		);
	}

	function startBrew(state) {
		if (state.brew.active) return toast(state, "A batch is already on the brewhouse.");
		state.brew.active = true;
		state.brew.step = "grain";
		state.brew.elapsed = 0;
		state.brew.batch += 1;
		state.tutorial.step = "Hold the mash, watch the boil, knockout at ≥ 4.5 BBL.";
		return toast(state, "Brew day started · 269 min batch on the 2-vessel 5 BBL.");
	}

	function tickBrew(state, minutes) {
		if (!state.brew.active) return;
		state.brew.elapsed += minutes;
		state.minute += minutes;
		const e = state.brew.elapsed;
		if (e < 20) state.brew.step = "grain";
		else if (e < 65) state.brew.step = "mash";
		else if (e < 137) state.brew.step = "lauter";
		else if (e < 152) state.brew.step = "heat";
		else if (e < 212) state.brew.step = "boil";
		else if (e < 227) state.brew.step = "whirlpool";
		else state.brew.step = "ko";
		if (e >= D.BATCH_MINUTES) completeKnockout(state, 4.7, 86);
	}

	function completeKnockout(state, koBbl, quality) {
		if (koBbl < D.MIN_KO_BBL) {
			return toast(state, "Knockout needs at least 4.5 BBL.");
		}
		const fv = state.tanks.find((t) => t.kind === "FV" && t.currentBbl <= 0.01) || state.tanks[0];
		fv.currentBbl = Math.min(fv.capacity, koBbl);
		fv.beer = state.breweryName + " Pale";
		fv.quality = quality;
		applyFill(fv);
		state.brew.active = false;
		state.brew.step = "idle";
		state.brew.koBbl = koBbl;
		state.brew.quality = quality;
		state.beers.push({ brand: fv.beer, style: "Pale Ale", quality, area: "cellar", bbl: koBbl });
		state.tutorial.step = "Filter FV → BBT, then pour in the taproom.";
		return toast(state, "Knockout complete · " + koBbl.toFixed(1) + " BBL · quality " + quality);
	}

	function runCip(state, kind) {
		state.brew.cip = kind;
		const mins = kind === "PAA" ? D.PAA_SANITIZE_MIN : D.CAUSTIC_CIP_MIN;
		state.minute += mins;
		return toast(state, kind + " cycle · " + mins + " min");
	}

	function filterPartial(state, bbl) {
		const fv = state.tanks.find((t) => t.kind === "FV" && t.currentBbl > 0);
		const filter = state.tanks.find((t) => t.kind === "Filter");
		const bbt = state.tanks.find((t) => t.kind === "BBT");
		if (!fv || fv.currentBbl <= 0) return toast(state, "No beer in the FV to filter.");
		const move = Math.min(bbl, fv.currentBbl, bbt.capacity - bbt.currentBbl);
		fv.currentBbl -= move;
		filter.currentBbl = move;
		bbt.currentBbl += move;
		bbt.beer = fv.beer;
		bbt.quality = fv.quality;
		applyFill(fv); applyFill(filter); applyFill(bbt);
		if (fv.currentBbl <= 0.01) fv.beer = "";
		return toast(state, "Filtered " + move.toFixed(2) + " BBL · partial fills live on FV / Filter / BBT.");
	}

	function footprintValid(state, x, y) {
		return x >= 40 && y >= 80 && x <= 700 && y <= 420;
	}

	function moveGhost(state, x, y, rotation) {
		state.place.active = true;
		state.place.x = x;
		state.place.y = y;
		state.place.rotation = rotation || 0;
		state.place.valid = footprintValid(state, x, y);
		return state.place;
	}

	function confirmPlace(state) {
		if (!state.place.valid) return toast(state, "Footprint blocked.");
		const id = "fv" + (state.tanks.filter((t) => t.kind === "FV").length + 1);
		const stackMates = state.tanks.filter((t) => t.kind === "FV" && Math.abs(t.x - state.place.x) < 8);
		const stack = Math.min(2, stackMates.length);
		state.tanks.push(tank(id, "FV", 5, state.place.x, state.place.y - stack * 28, stack));
		state.place.active = false;
		return toast(state, "Placed fermentor on tier " + ["Bottom", "Middle", "Top"][stack] + ".");
	}

	function sellBrewhouse(state) {
		if (state.brewhouses <= 1) return toast(state, "You must keep at least 1 brewhouse.");
		state.brewhouses -= 1;
		state.cash += 800;
		return toast(state, "Sold extra brewhouse.");
	}

	function buyBrewhouse(state) {
		state.brewhouses += 1;
		state.cash -= 1200;
		return toast(state, "Second brewhouse ready to Move or Sell.");
	}

	function doorPoint(state) {
		return { x: Math.max(80, (state.viewW || 960) * 0.5), y: Math.max(120, (state.viewH || 640) - 72) };
	}

	function spawnPatron(state, order, index) {
		const door = doorPoint(state);
		const look = D.PATRON_LOOKS[index % D.PATRON_LOOKS.length];
		return {
			id: "npc-" + order.id,
			orderId: order.id,
			badge: order.badge,
			name: order.badge + " Regular",
			beer: order.beer,
			x: door.x + (index - 1) * 18,
			y: door.y,
			tx: order.x,
			ty: order.y + 18,
			phase: "enter",
			facing: "up",
			moving: true,
			anim: 0,
			frame: 0,
			sip: 0,
			hearts: 0,
			look,
			remain: order.remain,
		};
	}

	function seedTaproom(state) {
		const seats = D.TAPROOM_SEATS;
		state.orders = [
			{ id: 1, badge: "T1", remain: 42, beer: "Pale Ale", x: seats[0].x, y: seats[0].y },
			{ id: 2, badge: "B2", remain: 18, beer: "Pale Ale", x: seats[5].x, y: seats[5].y },
			{ id: 3, badge: "T2", remain: 70, beer: "Pale Ale", x: seats[1].x, y: seats[1].y },
		];
		state.orders.sort((a, b) => a.remain - b.remain || a.id - b.id);
		state.comments = [];
		state.cattyCount = 0;
		state.npcs = state.orders.map((order, i) => spawnPatron(state, order, i));
	}

	function serveOrder(state, orderId) {
		const order = state.orders.find((o) => o.id === orderId);
		if (!order) return;
		state.orders = state.orders.filter((o) => o.id !== orderId);
		state.commentSeq += 1;
		state.comments.push({
			id: state.commentSeq,
			who: order.badge + " Regular",
			text: order.beer + " · Q" + (state.tanks.find((t) => t.kind === "BBT").quality || 80) + " — Loved it.",
			crossed: false,
		});
		state.cash += 8;
		state.selectedOrder = -1;
		const npc = state.npcs.find((n) => n.orderId === orderId);
		if (npc) {
			npc.phase = "celebrate";
			npc.hearts = 1.6;
			npc.moving = false;
		}
		return toast(state, "Served " + order.badge);
	}

	function crossComment(state, id) {
		const row = state.comments.find((c) => c.id === id);
		if (row) row.crossed = true;
	}

	function noteCatty(state) {
		state.cattyCount += 1;
		const tier = D.cattyTier(state.cattyCount);
		return D.CATTY_LINES[tier];
	}

	function maybeFestMorning(state) {
		const key = state.month + "-" + state.day;
		if (state.month === 3 && state.day === 20 && state.fest.answered !== key) {
			state.fest.prompted = true;
		}
	}

	function skipToFest(state) {
		state.month = 3;
		state.day = 20;
		state.fest.answered = "";
		maybeFestMorning(state);
		return toast(state, "Irish FEST morning · Beer Fest entries open.");
	}

	function enterFest(state, brand) {
		const beers = aggregateBeers(state);
		const pickBeer = beers.find((b) => b.brand === brand) || beers[0];
		state.fest.entered = pickBeer || { brand: state.breweryName + " Pale", quality: 86, style: "Pale Ale" };
		state.fest.prompted = false;
		state.fest.answered = state.month + "-" + state.day;
		const score = state.fest.entered.quality;
		const medal = score >= 90 ? "Gold" : score >= 80 ? "Silver" : score >= 70 ? "Bronze" : "";
		const festWin = score >= 84;
		let prestige = 0;
		if (festWin) prestige += D.FEST_WIN;
		if (medal === "Gold") prestige += D.GOLD_PRESTIGE;
		else if (medal === "Silver") prestige += 24;
		else if (medal === "Bronze") prestige += 12;
		state.prestige += prestige;
		state.fest.awards = { medal, festWin, prestige, flagship: festWin || medal === "Gold" };
		const bits = [];
		if (festWin) bits.push("Flagship · +50 Fest");
		if (medal === "Gold") bits.push("+40 Gold");
		return toast(state, "Fest Day awards · " + (bits.join(" · ") || medal || "Entered"));
	}

	function aggregateBeers(state) {
		const sources = {
			cellar: state.beers.filter((b) => b.area === "cellar"),
			taproom: state.beers.filter((b) => b.area === "taproom"),
			warehouse: state.beers.filter((b) => b.area === "warehouse"),
		};
		const byBrand = {};
		Object.keys(sources).forEach((area) => {
			sources[area].forEach((row) => {
				if (!byBrand[row.brand]) byBrand[row.brand] = Object.assign({ areas: [area] }, row);
				else if (row.quality > byBrand[row.brand].quality) byBrand[row.brand].quality = row.quality;
			});
		});
		return Object.keys(byBrand).map((k) => byBrand[k]).sort((a, b) => b.quality - a.quality);
	}

	function crossHop(state) {
		const mother = state.breeding.mother;
		const father = state.breeding.father;
		const axes = {};
		D.HOP_AXES.forEach((axis) => {
			axes[axis] = (mother.axes[axis] + father.axes[axis]) / 2;
		});
		const fruit = D.FRUIT_BOOSTS[state.breeding.fruit];
		const notes = [];
		if (fruit) {
			axes[fruit.axis] = Math.min(10, axes[fruit.axis] * 1.15);
			notes.push(fruit.note);
		}
		let xFlavor = Math.round(axes.citrus - axes.dank);
		xFlavor = Math.max(-10, Math.min(10, xFlavor));
		state.breeding.child = {
			karyotype: Math.random() < 0.5 ? "XX" : "XY",
			name: "F1 " + mother.name,
			axes,
			aa: axes.aa,
			xFlavor,
			notes,
		};
		return toast(state, "Dr. Aris Thorne crossed XX × XY · X-Flavor " + xFlavor);
	}

	function combineLoopTank(state, tankId) {
		if (state.cave.loop.tanks.indexOf(tankId) < 0) state.cave.loop.tanks.push(tankId);
	}

	function installUpgrade(state, upgrade) {
		if (state.cave.loop.upgrades.indexOf(upgrade) < 0) state.cave.loop.upgrades.push(upgrade);
		return toast(state, "Installed " + upgrade.replace(/_/g, " "));
	}

	function craftDecor(state, id, label) {
		state.cave.decor.push({ id, label });
		state.cash -= 120;
		return toast(state, "Crafted " + label);
	}

	function adjacentPlots(state) {
		const set = {};
		state.site.building.forEach((c) => { set[c[0] + "," + c[1]] = true; });
		const out = [];
		state.site.building.forEach((c) => {
			[[1, 0], [-1, 0], [0, 1], [0, -1]].forEach((d) => {
				const n = [c[0] + d[0], c[1] + d[1]];
				const key = n[0] + "," + n[1];
				if (!set[key]) {
					set[key] = "adj";
					out.push(n);
				}
			});
		});
		return out;
	}

	function prepareExpansion(state, cell) {
		state.cash -= D.PREPARE_EXPANSION_COST;
		state.site.building.push(cell);
		state.site.prepared.push(cell);
		return toast(state, "Prepare for Expansion · $150");
	}

	function heavyFoundation(state, cell) {
		state.cash -= D.HEAVY_FOUNDATION_COST;
		state.site.heavy.push(cell);
		return toast(state, "Reinforced earth · $450");
	}

	function retrofitRoof(state, cell) {
		state.cash -= D.ROOF_RETROFIT_COST;
		state.site.roofs.push(cell);
		return toast(state, "Roof retrofit · $350");
	}

	function outdoorLockReason(state, tankBbl) {
		const need = D.requiredBrewhouseBbl(tankBbl);
		if (state.brewhouseBbl < need) return "Needs a " + need + " BBL brewhouse";
		return "";
	}

	function walkBounds(state) {
		const w = state.viewW || 960;
		const h = state.viewH || 640;
		return { minX: 36, minY: 96, maxX: w - 36, maxY: h - 48 };
	}

	function clampPlayer(state) {
		const b = walkBounds(state);
		state.player.x = Math.max(b.minX, Math.min(b.maxX, state.player.x));
		state.player.y = Math.max(b.minY, Math.min(b.maxY, state.player.y));
	}

	function facingFrom(dx, dy, fallback) {
		if (Math.abs(dx) < 0.01 && Math.abs(dy) < 0.01) return fallback;
		if (Math.abs(dx) > Math.abs(dy)) return dx < 0 ? "left" : "right";
		return dy < 0 ? "up" : "down";
	}

	function walkTo(state, x, y) {
		const b = walkBounds(state);
		state.player.target = {
			x: Math.max(b.minX, Math.min(b.maxX, x)),
			y: Math.max(b.minY, Math.min(b.maxY, y)),
		};
		state.player.dest = { x: state.player.target.x, y: state.player.target.y, t: 0.7 };
		return state.player.target;
	}

	function stationsFor(state) {
		const area = state.area;
		const list = [];
		if (area === "floor") {
			list.push({ id: "mash", x: 128, y: 188, prompt: "[E] Mash In", action: "mash" });
			list.push({ id: "scale", x: 620, y: 250, prompt: "[E] Weigh Grain", action: "mash" });
			state.tanks.forEach((t) => {
				list.push({
					id: t.id,
					x: t.x + 26,
					y: t.y + 40,
					prompt: t.kind === "BBT" ? "[E] Filter to BBT" : "[E] Check " + t.kind,
					action: t.kind === "BBT" ? "filter" : "tanks",
				});
			});
		} else if (area === "taproom") {
			D.TAPROOM_SEATS.forEach((seat) => {
				const order = state.orders.find((o) => o.badge === seat.badge);
				list.push({
					id: seat.badge,
					x: seat.x,
					y: seat.y,
					prompt: order ? "[E] Serve " + seat.badge : "[E] Check " + seat.badge,
					action: "serve",
					orderId: order ? order.id : -1,
				});
			});
			list.push({ id: "taps", x: 340, y: 188, prompt: "[E] Pour Pint", action: "taps" });
		} else if (area === "breeding") {
			list.push({ id: "bench", x: 280, y: 210, prompt: "[E] Cross Hops", action: "cross" });
			list.push({ id: "thorne", x: state.thorne.x, y: state.thorne.y, prompt: "[E] Ask Dr. Aris Thorne", action: "cross" });
		} else if (area === "cave") {
			list.push({ id: "loop", x: 220, y: 220, prompt: "[E] Inspect Pipe Loop", action: "cave" });
		} else if (area === "forest") {
			list.push({ id: "pump", x: 78, y: (state.viewH || 640) - 102, prompt: "[E] Work Water Pump", action: "pump" });
			state.forest.plants.forEach((p) => {
				list.push({ id: p.id, x: p.x, y: p.y, prompt: "[E] Forage " + p.name, action: "forage" });
			});
			state.forest.springs.forEach((s) => {
				list.push({ id: s.id, x: s.x, y: s.y, prompt: "[E] Taste " + s.name, action: "spring" });
			});
		} else if (area === "yard") {
			list.push({ id: "expand", x: 176, y: 196, prompt: "[E] Prepare for Expansion", action: "expand" });
		}
		return list;
	}

	function nearestStation(state) {
		const px = state.player.x;
		const py = state.player.y;
		let best = null;
		let bestD = D.INTERACT_REACH;
		stationsFor(state).forEach((st) => {
			const d = Math.hypot(st.x - px, st.y - py);
			if (d <= bestD) {
				bestD = d;
				best = st;
			}
		});
		return best;
	}

	function interactNearest(state) {
		const st = nearestStation(state);
		state.near = st;
		if (!st) return toast(state, "Walk closer to a station, table, or pump.");
		if (st.action === "mash") return startBrew(state);
		if (st.action === "filter") return filterPartial(state, 1.5);
		if (st.action === "tanks") return toast(state, st.prompt.replace("[E] ", "") + " · use Tanks for fills.");
		if (st.action === "serve") {
			if (st.orderId > 0) return serveOrder(state, st.orderId);
			return toast(state, st.id + " is waiting on the next guest.");
		}
		if (st.action === "taps") return toast(state, "Pint poured · walk it to a waiting table.");
		if (st.action === "cross") return crossHop(state);
		if (st.action === "cave") return toast(state, state.cave.loop.name + " · Yeast amber, Airflow cyan, CIP magenta, Transfer copper.");
		if (st.action === "pump") return toast(state, "Hand pump primed · forest water is ready.");
		if (st.action === "forage") return toast(state, "Foraged a sprig for the next brew.");
		if (st.action === "spring") return toast(state, "Spring water tasted · clean and cold.");
		if (st.action === "expand") {
			const ring = adjacentPlots(state);
			return ring[0] ? prepareExpansion(state, ring[0]) : toast(state, "No adjacent plot left.");
		}
		return toast(state, st.prompt);
	}

	function stationAt(state, x, y) {
		let best = null;
		let bestD = 42;
		stationsFor(state).forEach((st) => {
			const d = Math.hypot(st.x - x, st.y - y);
			if (d <= bestD) {
				bestD = d;
				best = st;
			}
		});
		return best;
	}

	function enterArea(state, area) {
		state.area = area;
		placePlayer(state, area);
		state.near = null;
		if (area === "taproom" && (!state.npcs || !state.npcs.length) && state.orders.length) {
			state.npcs = state.orders.map((order, i) => spawnPatron(state, order, i));
		}
		return state;
	}

	function tickWalker(body, tx, ty, speed, dt) {
		const dx = tx - body.x;
		const dy = ty - body.y;
		const dist = Math.hypot(dx, dy);
		if (dist <= 6) {
			body.moving = false;
			body.vx = 0;
			body.vy = 0;
			return true;
		}
		body.vx = (dx / dist) * speed;
		body.vy = (dy / dist) * speed;
		body.x += body.vx * dt;
		body.y += body.vy * dt;
		body.facing = facingFrom(dx, dy, body.facing);
		body.moving = true;
		body.anim = (body.anim || 0) + dt;
		if (body.anim >= 0.12) {
			body.anim = 0;
			body.frame = ((body.frame || 0) + 1) % 4;
		}
		return false;
	}

	function tickPlayer(state, dt) {
		const p = state.player;
		let dx = 0;
		let dy = 0;
		if (state.input.left) dx -= 1;
		if (state.input.right) dx += 1;
		if (state.input.up) dy -= 1;
		if (state.input.down) dy += 1;
		if (state.touchDir && (Math.abs(state.touchDir.x) > 0.18 || Math.abs(state.touchDir.y) > 0.18)) {
			dx = state.touchDir.x;
			dy = state.touchDir.y;
			p.target = null;
		}
		if (dx || dy) {
			p.target = null;
			const len = Math.hypot(dx, dy) || 1;
			dx /= len;
			dy /= len;
			p.vx = dx * D.WALK_SPEED;
			p.vy = dy * D.WALK_SPEED;
			p.x += p.vx * dt;
			p.y += p.vy * dt;
			p.facing = facingFrom(dx, dy, p.facing);
			p.moving = true;
			p.anim += dt;
			if (p.anim >= 0.12) {
				p.anim = 0;
				p.frame = (p.frame + 1) % 4;
			}
		} else if (p.target) {
			const arrived = tickWalker(p, p.target.x, p.target.y, D.WALK_SPEED, dt);
			if (arrived) p.target = null;
		} else {
			p.moving = false;
			p.vx = 0;
			p.vy = 0;
		}
		if (p.dest) {
			p.dest.t -= dt;
			if (p.dest.t <= 0 || (!p.target && !p.moving)) p.dest = p.target ? p.dest : null;
			if (p.dest && p.dest.t <= 0) p.dest = null;
		}
		clampPlayer(state);
		state.near = nearestStation(state);
	}

	function tickNpcs(state, dt) {
		const door = doorPoint(state);
		state.npcs.forEach((npc) => {
			npc.sip = (npc.sip || 0) + dt;
			if (npc.hearts > 0) npc.hearts -= dt;
			if (npc.phase === "enter" || npc.phase === "walk") {
				const arrived = tickWalker(npc, npc.tx, npc.ty, 132, dt);
				if (arrived) {
					npc.phase = "sit";
					npc.facing = "up";
				}
			} else if (npc.phase === "sit") {
				npc.moving = false;
				npc.phase = "sip";
			} else if (npc.phase === "sip") {
				npc.moving = false;
				const order = state.orders.find((o) => o.id === npc.orderId);
				if (order) npc.remain = order.remain;
			} else if (npc.phase === "celebrate") {
				npc.moving = false;
				if (npc.hearts <= 0) {
					npc.phase = "leave";
					npc.tx = door.x;
					npc.ty = door.y;
				}
			} else if (npc.phase === "leave" || npc.phase === "storm") {
				const arrived = tickWalker(npc, door.x, door.y, npc.phase === "storm" ? 168 : 124, dt);
				if (arrived) npc.phase = "gone";
			}
		});
		state.npcs = state.npcs.filter((n) => n.phase !== "gone");
	}

	function tickOrders(state, dt) {
		const expired = [];
		state.orders.forEach((order) => {
			order.remain = Math.max(0, order.remain - dt * 3.2);
			if (order.remain <= 0) expired.push(order.id);
		});
		expired.forEach((id) => {
			const order = state.orders.find((o) => o.id === id);
			state.orders = state.orders.filter((o) => o.id !== id);
			const npc = state.npcs.find((n) => n.orderId === id);
			if (npc) {
				npc.phase = "storm";
				const door = doorPoint(state);
				npc.tx = door.x;
				npc.ty = door.y;
			}
			if (order) {
				state.commentSeq += 1;
				state.comments.push({
					id: state.commentSeq,
					who: order.badge + " Regular",
					text: "Waited too long and left.",
					crossed: false,
				});
			}
		});
	}

	function tickWorld(state, dt) {
		if (state.screen !== "play") return;
		state.time += dt;
		tickPlayer(state, dt);
		tickNpcs(state, dt);
		if (state.area === "taproom") tickOrders(state, dt);
		state.thorne.anim += dt;
		if (state.input.interact) {
			state.input.interact = false;
			interactNearest(state);
		}
	}

	function setView(state, w, h) {
		state.viewW = w;
		state.viewH = h;
		clampPlayer(state);
	}

	global.NLState = {
		freshState,
		freshPlayer,
		applyIdentity,
		quickStart,
		startBrew,
		tickBrew,
		completeKnockout,
		runCip,
		filterPartial,
		moveGhost,
		confirmPlace,
		sellBrewhouse,
		buyBrewhouse,
		serveOrder,
		crossComment,
		noteCatty,
		maybeFestMorning,
		skipToFest,
		enterFest,
		aggregateBeers,
		crossHop,
		combineLoopTank,
		installUpgrade,
		craftDecor,
		adjacentPlots,
		prepareExpansion,
		heavyFoundation,
		retrofitRoof,
		outdoorLockReason,
		applyFill,
		toast,
		placePlayer,
		enterArea,
		walkTo,
		stationsFor,
		nearestStation,
		stationAt,
		interactNearest,
		tickWorld,
		tickPlayer,
		setView,
		seedTaproom,
	};
}(window));
