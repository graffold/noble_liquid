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
			brewhouses: 1,
			brewhouseBbl: 5,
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

	function applyIdentity(state, name, logo, brewer, tier) {
		state.breweryName = (name || "").trim() || D.STARTER_BREWERY_NAMES[0];
		state.logo = logo || D.STARTER_LOGO_PRESETS[0];
		state.brewer = brewer || D.STARTER_BREWER_PRESETS[0];
		state.setupTier = tier;
		state.screen = "play";
		state.area = "floor";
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

	function seedTaproom(state) {
		state.orders = [
			{ id: 1, badge: "T1", remain: 42, beer: "Pale Ale", x: 180, y: 300 },
			{ id: 2, badge: "B2", remain: 18, beer: "Pale Ale", x: 320, y: 340 },
			{ id: 3, badge: "T2", remain: 70, beer: "Pale Ale", x: 460, y: 300 },
		];
		state.orders.sort((a, b) => a.remain - b.remain || a.id - b.id);
		state.comments = [];
		state.cattyCount = 0;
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

	global.NLState = {
		freshState,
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
	};
}(window));
