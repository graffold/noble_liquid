/* Noble Liquid web data: starter identity, brew timing, fest, hops, cave, expansion. */
(function (global) {
	"use strict";

	const STARTER_BREWERY_NAMES = [
		"Liquid Bliss",
		"Hearth & Kettle",
		"Copper Kettleworks",
		"Willow & Wort",
		"North Barrel Brewing",
		"Sunday Mash House",
	];

	const STARTER_BREWER_PRESETS = [
		{ id: "hearth", label: "Hearth Brewer", outfit: "apron", hat: "brewcap" },
		{ id: "cellar", label: "Cellar Hand", outfit: "overalls", hat: "bandana" },
		{ id: "taproom", label: "Taproom Lead", outfit: "vest", hat: "none" },
		{ id: "orchard", label: "Orchard Brewer", outfit: "flannel", hat: "none" },
		{ id: "nightshift", label: "Night Shift", outfit: "hoodie", hat: "beanie" },
		{ id: "garden", label: "Garden Brewer", outfit: "henley", hat: "seedcap" },
	];

	const STARTER_LOGO_PRESETS = [
		{ id: "gold_hop", label: "Gold Hop", shape: "hop", base: "#d4a832", mark: "#2f5f78" },
		{ id: "copper_pint", label: "Copper Pint", shape: "pint", base: "#b5652c", mark: "#fbf5f0" },
		{ id: "teal_barrel", label: "Teal Barrel", shape: "barrel", base: "#2f5f78", mark: "#f2cf7e" },
		{ id: "orchard_leaf", label: "Orchard Leaf", shape: "leaf", base: "#2e7d32", mark: "#f4f1ea" },
		{ id: "night_moon", label: "Night Moon", shape: "moon", base: "#4a3b57", mark: "#f9d27a" },
		{ id: "hearth_sun", label: "Hearth Sun", shape: "sun", base: "#e3a345", mark: "#8b1e1e" },
	];

	const BREW_STEPS_5BBL = {
		grain: 20, mash_in: 15, mash_rest: 30, lauter: 72,
		heat: 15, boil: 60, whirlpool: 15, ko: 42,
	};
	const BATCH_MINUTES = 269;
	const CAUSTIC_CIP_MIN = 30;
	const PAA_SANITIZE_MIN = 15;
	const MIN_KO_BBL = 4.5;
	const TWO_VESSEL_DAY_MIN = BATCH_MINUTES * 2 + CAUSTIC_CIP_MIN + PAA_SANITIZE_MIN;

	const CATTY_LINES = [
		"Bold choice.",
		"That's certainly a beer.",
		"Imagine posting this unironically.",
		"Delete the brewery. We'll wait.",
	];
	const CATTY_TIER_AT = [0, 3, 6, 10];

	const PIPE_COLORS = {
		yeast: "#EBB838",
		airflow: "#59C7F2",
		cip: "#D147B3",
		transfer: "#C77A47",
	};

	const FRUIT_BOOSTS = {
		orange: { axis: "citrus", note: "+15% Citrus" },
		lemon: { axis: "citrus", note: "+15% Citrus" },
		mango: { axis: "tropical", note: "+15% Tropical" },
		strawberry: { axis: "berry_stonefruit", note: "+15% Berry/Stonefruit" },
	};

	const HOP_AXES = ["citrus", "tropical", "berry_stonefruit", "floral", "herbal_spicy", "pine_resin", "dank", "aa"];

	function pick(list, rng) {
		const n = rng ? rng() : Math.random();
		return list[Math.floor(n * list.length) % list.length];
	}

	function cattyTier(count) {
		let tier = 0;
		for (let i = 0; i < CATTY_TIER_AT.length; i += 1) {
			if (count >= CATTY_TIER_AT[i]) tier = i;
		}
		return Math.min(tier, 3);
	}

	function requiredBrewhouseBbl(tankBbl) {
		const need = Math.max(100, Math.ceil(tankBbl / 4));
		const tiers = [5, 15, 30, 50, 100, 250];
		for (let i = 0; i < tiers.length; i += 1) {
			if (tiers[i] >= need) return tiers[i];
		}
		return 500;
	}

	global.NLData = {
		STARTER_BREWERY_NAMES,
		STARTER_BREWER_PRESETS,
		STARTER_LOGO_PRESETS,
		BREW_STEPS_5BBL,
		BATCH_MINUTES,
		CAUSTIC_CIP_MIN,
		PAA_SANITIZE_MIN,
		MIN_KO_BBL,
		TWO_VESSEL_DAY_MIN,
		CATTY_LINES,
		CATTY_TIER_AT,
		PIPE_COLORS,
		FRUIT_BOOSTS,
		HOP_AXES,
		PREPARE_EXPANSION_COST: 150,
		HEAVY_FOUNDATION_COST: 450,
		ROOF_RETROFIT_COST: 350,
		FEST_WIN: 50,
		GOLD_PRESTIGE: 40,
		pick,
		cattyTier,
		requiredBrewhouseBbl,
	};
}(window));
