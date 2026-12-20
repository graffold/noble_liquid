/* Noble Liquid web2 data: brew timing, fest, hops, cave, catty lines. */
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

	const BREW_STEPS_5BBL = {
		grain: 20, mash_in: 15, mash_rest: 30, lauter: 72,
		heat: 15, boil: 60, whirlpool: 15, ko: 42,
	};
	const BATCH_MINUTES = 269;
	const MIN_KO_BBL = 4.5;

	const CATTY_LINES = [
		"Bold choice.",
		"That's certainly a beer.",
		"Imagine posting this unironically.",
		"Delete the brewery. We'll wait.",
	];
	const CATTY_TIER_AT = [0, 3, 6, 10];

	const HOP_AXES = ["citrus", "tropical", "berry_stonefruit", "floral", "herbal_spicy", "pine_resin", "dank", "aa"];

	const FRUIT_BOOSTS = {
		orange: { axis: "citrus", note: "+15% Citrus" },
	};

	function pick(list) {
		return list[Math.floor(Math.random() * list.length) % list.length];
	}

	function cattyTier(count) {
		let tier = 0;
		for (let i = 0; i < CATTY_TIER_AT.length; i += 1) {
			if (count >= CATTY_TIER_AT[i]) tier = i;
		}
		return Math.min(tier, 3);
	}

	global.NL2Data = {
		STARTER_BREWERY_NAMES,
		BREW_STEPS_5BBL,
		BATCH_MINUTES,
		MIN_KO_BBL,
		CATTY_LINES,
		HOP_AXES,
		FRUIT_BOOSTS,
		FEST_WIN: 50,
		GOLD_PRESTIGE: 40,
		pick,
		cattyTier,
	};
}(window));
