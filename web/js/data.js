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

	/* Handcrafted cozy brewery palette — aged oak, copper, lantern amber, cave slate. */
	const PALETTE = {
		navy: "#1B3342",
		slate: "#24506A",
		board: "#2F5F78",
		gold: "#F2CF7E",
		goldHot: "#FFF4D2",
		wood: "#8B5A3C",
		cream: "#FBF5F0",
		ink: "#22303A",
		peach: "#F5B5A8",
		epoxy: "#5E7A72",
		oak: "#7A4A2C",
		oakLight: "#A56B3C",
		oakDark: "#4A2C1A",
		cedar: "#6B3E28",
		copper: "#C77A47",
		copperHot: "#E8A86A",
		copperDark: "#8A4A28",
		steel: "#C5D0D6",
		steelDark: "#7E8C94",
		amber: "#E0A03A",
		amberDeep: "#B86A1C",
		lantern: "#F2C56A",
		parchment: "#F3E2C4",
		chalkboard: "#24382C",
		limestone: "#6A645C",
		cave: "#2A2622",
		moss: "#4F6B3A",
		hop: "#3E7A3A",
		hopGold: "#C9A227",
		pine: "#1E3A28",
		pineLight: "#3F6A42",
		foam: "#F7F1E4",
		rug: "#8B2E2A",
		rugGold: "#C9A24A",
	};

	const BREWER_LOOKS = {
		hearth: { skin: "#E8B892", hair: "#6B3A22", shirt: "#C45C3A", apron: "#F0E2C8", pants: "#3A4A5C", hat: "#3D2A22", accent: "#F2CF7E" },
		cellar: { skin: "#D4A574", hair: "#2A1C14", shirt: "#4A6A58", apron: "#6B5344", pants: "#3D4A3A", hat: "#C45C3A", accent: "#C77A47" },
		taproom: { skin: "#F0C8A0", hair: "#C9A227", shirt: "#2F5F78", apron: "#8B5A3C", pants: "#2A2420", hat: "#2F5F78", accent: "#F2CF7E" },
		orchard: { skin: "#E0B080", hair: "#8B4518", shirt: "#B84A32", apron: "#5A7A3A", pants: "#4A3A28", hat: "#5A7A3A", accent: "#C9A227" },
		nightshift: { skin: "#C9956C", hair: "#1A1410", shirt: "#3A3A48", apron: "#2A2830", pants: "#1E1E28", hat: "#4A3B57", accent: "#F9D27A" },
		garden: { skin: "#F2D0B0", hair: "#D4A017", shirt: "#E8DCC8", apron: "#6A8A4A", pants: "#4A5A3A", hat: "#C9A227", accent: "#7DCEA0" },
	};

	const TAPROOM_SEATS = [
		{ badge: "T1", x: 170, y: 392, kind: "table" },
		{ badge: "T2", x: 330, y: 392, kind: "table" },
		{ badge: "T3", x: 490, y: 392, kind: "table" },
		{ badge: "T4", x: 650, y: 392, kind: "table" },
		{ badge: "B1", x: 300, y: 248, kind: "stool" },
		{ badge: "B2", x: 390, y: 248, kind: "stool" },
	];

	const PATRON_LOOKS = [
		{ skin: "#E8B892", hair: "#3A2418", shirt: "#8B3A32", pants: "#2C3340" },
		{ skin: "#D4A574", hair: "#C9A227", shirt: "#2F5F78", pants: "#3A2A22" },
		{ skin: "#F0C8A0", hair: "#6B3A22", shirt: "#4F6B3A", pants: "#3A3228" },
		{ skin: "#C9956C", hair: "#1A1410", shirt: "#6B3E58", pants: "#243028" },
		{ skin: "#E0B080", hair: "#8B4518", shirt: "#C77A47", pants: "#2A2420" },
		{ skin: "#F2D0B0", hair: "#4A3020", shirt: "#24506A", pants: "#3D2A22" },
	];

	const AREA_SPAWNS = {
		floor: { x: 210, y: 430, facing: "up" },
		taproom: { x: 470, y: 520, facing: "up" },
		forest: { x: 140, y: 470, facing: "right" },
		breeding: { x: 220, y: 390, facing: "up" },
		cave: { x: 180, y: 430, facing: "right" },
		yard: { x: 200, y: 400, facing: "right" },
	};

	const CARRY_BY_AREA = {
		floor: "sack",
		taproom: "pint",
		forest: "can",
		breeding: "bines",
		cave: "lantern",
		yard: "mallet",
	};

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

	function brewerLook(brewer) {
		const id = brewer && brewer.id ? brewer.id : "hearth";
		return BREWER_LOOKS[id] || BREWER_LOOKS.hearth;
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
		PALETTE,
		BREWER_LOOKS,
		TAPROOM_SEATS,
		PATRON_LOOKS,
		AREA_SPAWNS,
		CARRY_BY_AREA,
		PREPARE_EXPANSION_COST: 150,
		HEAVY_FOUNDATION_COST: 450,
		ROOF_RETROFIT_COST: 350,
		FEST_WIN: 50,
		GOLD_PRESTIGE: 40,
		WALK_SPEED: 188,
		INTERACT_REACH: 78,
		pick,
		cattyTier,
		requiredBrewhouseBbl,
		brewerLook,
	};
}(window));
