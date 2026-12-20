/* Playable brewery state for the 2D pixel-sprite web edition. */
(function (global) {
	"use strict";

	const D = global.NL2Data;

	function tank(id, kind, capacity) {
		return { id, kind, capacity, currentBbl: 0, fillLevel: 0, beer: "", quality: 0 };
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

	function freshState() {
		return {
			screen: "title",
			room: "brewhouse",
			breweryName: "Liquid Bliss",
			cash: 2400,
			prestige: 0,
			month: 3,
			day: 1,
			minute: 6 * 60,
			brew: { active: false, step: "idle", elapsed: 0, batch: 0, koBbl: 0, quality: 0 },
			tanks: [
				tank("fv1", "FV", 5),
				tank("filter", "Filter", 5),
				tank("bbt1", "BBT", 5),
			],
			beers: [],
			holdingPint: false,
			orders: [],
			comments: [],
			commentSeq: 0,
			cattyCount: 0,
			fest: { prompted: false, entered: null, awards: null, answered: "" },
			hops: { harvested: 0, watered: false, hopStage: 2 },
			breeding: {
				mother: hopGenome("XX", "Cascade", 7.2, 4.1),
				father: hopGenome("XY", "Male Donor", 3.4, 6.8),
				child: null,
				fruit: "orange",
			},
			forest: {
				mapOpen: false,
				pump: true,
				watered: false,
				foundClearings: [],
				foraged: 0,
				springs: ["Willow Spring", "Gypsum Spring"],
				clearings: ["Moss Clearing", "Fern Hollow", "Cedar Nook", "Oak Ring"],
			},
			cave: {
				inspected: false,
				decor: [],
			},
			dialog: null,
			toast: "",
		};
	}

	function toast(state, message) {
		state.toast = message;
		return message;
	}

	function say(state, name, copy) {
		state.dialog = { name, copy };
		return copy;
	}

	function quickStart(state) {
		state.breweryName = D.pick(D.STARTER_BREWERY_NAMES);
		state.screen = "play";
		state.room = "brewhouse";
		seedTaproom(state);
		maybeFestMorning(state);
		return state;
	}

	function startBrew(state) {
		if (state.brew.active) return toast(state, "A batch is already on the 2-vessel 5 BBL.");
		state.brew.active = true;
		state.brew.step = "grain";
		state.brew.elapsed = 0;
		state.brew.batch += 1;
		return toast(state, "Brew day started · 269 min batch.");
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
		if (koBbl < D.MIN_KO_BBL) return toast(state, "Knockout needs at least 4.5 BBL.");
		const fv = state.tanks.find((t) => t.kind === "FV" && t.currentBbl <= 0.01) || state.tanks[0];
		fv.currentBbl = Math.min(fv.capacity, koBbl);
		fv.beer = state.breweryName + " Pale";
		fv.quality = quality;
		applyFill(fv);
		state.brew.active = false;
		state.brew.step = "idle";
		state.brew.koBbl = koBbl;
		state.brew.quality = quality;
		state.beers.push({ brand: fv.beer, style: "Pale Ale", quality, bbl: koBbl });
		return toast(state, "Knockout · " + koBbl.toFixed(1) + " BBL · quality " + quality);
	}

	function filterToBbt(state) {
		const fv = state.tanks.find((t) => t.kind === "FV" && t.currentBbl > 0);
		const filter = state.tanks.find((t) => t.kind === "Filter");
		const bbt = state.tanks.find((t) => t.kind === "BBT");
		if (!fv || fv.currentBbl <= 0) return toast(state, "No beer in the FV to filter.");
		const move = Math.min(fv.currentBbl, bbt.capacity - bbt.currentBbl);
		fv.currentBbl -= move;
		filter.currentBbl = move;
		bbt.currentBbl += move;
		bbt.beer = fv.beer;
		bbt.quality = fv.quality;
		applyFill(fv); applyFill(filter); applyFill(bbt);
		if (fv.currentBbl <= 0.01) fv.beer = "";
		filter.currentBbl = 0;
		applyFill(filter);
		return toast(state, "Filtered and racked " + move.toFixed(2) + " BBL to the BBT.");
	}

	function pourPint(state) {
		const bbt = state.tanks.find((t) => t.kind === "BBT");
		if (!bbt || bbt.currentBbl <= 0) return toast(state, "BBT is empty. Rack a batch first.");
		state.holdingPint = true;
		bbt.currentBbl = Math.max(0, bbt.currentBbl - 0.02);
		applyFill(bbt);
		return toast(state, "Poured a pint. Walk it to a table.");
	}

	function seedTaproom(state) {
		state.orders = [
			{ id: 1, badge: "T1", remain: 42, beer: "Pale Ale", seated: true },
			{ id: 2, badge: "B2", remain: 18, beer: "Pale Ale", seated: true },
			{ id: 3, badge: "T2", remain: 70, beer: "Pale Ale", seated: true },
			{ id: 4, badge: "B1", remain: 55, beer: "Pale Ale", seated: true },
		];
		state.orders.sort((a, b) => a.remain - b.remain || a.id - b.id);
		state.comments = [];
		state.cattyCount = 0;
	}

	function serveOrder(state, badge) {
		if (!state.holdingPint) return toast(state, "Pour a pint at the brass taps first.");
		const order = state.orders.find((o) => o.badge === badge);
		if (!order) return toast(state, "No one waiting at " + badge + ".");
		state.orders = state.orders.filter((o) => o.id !== order.id);
		state.holdingPint = false;
		state.commentSeq += 1;
		const bbt = state.tanks.find((t) => t.kind === "BBT");
		state.comments.push({
			id: state.commentSeq,
			who: order.badge + " Regular",
			text: order.beer + " · Q" + ((bbt && bbt.quality) || 80) + " — Loved it.",
			crossed: false,
		});
		state.cash += 8;
		return toast(state, "Served " + order.badge);
	}

	function tickPatience(state, dt) {
		state.orders.forEach((o) => { o.remain = Math.max(0, o.remain - dt * 3); });
		const late = state.orders.filter((o) => o.remain <= 0);
		if (late.length) {
			state.orders = state.orders.filter((o) => o.remain > 0);
			noteCatty(state);
		}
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
		return toast(state, "Beer Fest morning · entries open.");
	}

	function enterFest(state, brand) {
		const pickBeer = state.beers.find((b) => b.brand === brand) || state.beers[0];
		if (!pickBeer) return toast(state, "Finish a batch before Beer Fest.");
		state.fest.entered = pickBeer;
		state.fest.prompted = false;
		state.fest.answered = state.month + "-" + state.day;
		const score = pickBeer.quality;
		const medal = score >= 90 ? "Gold" : score >= 80 ? "Silver" : score >= 70 ? "Bronze" : "";
		const festWin = score >= 84;
		let prestige = 0;
		if (festWin) prestige += D.FEST_WIN;
		if (medal === "Gold") prestige += D.GOLD_PRESTIGE;
		else if (medal === "Silver") prestige += 24;
		else if (medal === "Bronze") prestige += 12;
		state.prestige += prestige;
		state.fest.awards = { medal, festWin, prestige };
		const bits = [];
		if (festWin) bits.push("Flagship · +50 Fest");
		if (medal === "Gold") bits.push("+40 Gold");
		return toast(state, "Fest Day awards · " + (bits.join(" · ") || medal || "Entered"));
	}

	function harvestHops(state) {
		state.hops.harvested += 1;
		state.hops.hopStage = 1;
		state.cash += 6;
		return toast(state, "Harvested hop cones · " + state.hops.harvested);
	}

	function waterBeds(state) {
		state.hops.watered = true;
		state.hops.hopStage = Math.min(3, state.hops.hopStage + 1);
		return toast(state, "Raised beds watered. Bines climbing.");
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

	function usePump(state) {
		state.forest.watered = true;
		return toast(state, "Forest water pump primed. Springs marked on the map.");
	}

	function forage(state, name) {
		state.forest.foraged += 1;
		return toast(state, "Foraged " + name + ".");
	}

	function findClearing(state, name) {
		if (state.forest.foundClearings.indexOf(name) < 0) state.forest.foundClearings.push(name);
		return toast(state, "Hidden clearing · " + name);
	}

	function inspectCave(state) {
		state.cave.inspected = true;
		return toast(state, "Cave loops · Yeast copper, Airflow blue, CIP green.");
	}

	function craftDecor(state) {
		if (state.cave.decor.indexOf("Hammered Copper Bar Top") < 0) {
			state.cave.decor.push("Hammered Copper Bar Top");
			state.cash -= 120;
		}
		return toast(state, "Crafted Hammered Copper Bar Top.");
	}

	global.NL2State = {
		freshState, quickStart, startBrew, tickBrew, completeKnockout, filterToBbt,
		pourPint, seedTaproom, serveOrder, tickPatience, crossComment, noteCatty,
		maybeFestMorning, skipToFest, enterFest, harvestHops, waterBeds, crossHop,
		usePump, forage, findClearing, inspectCave, craftDecor, applyFill, toast, say,
	};
}(window));
