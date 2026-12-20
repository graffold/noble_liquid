/* Noble Liquid playable web client: Quick Start, Phases 1–3, download banner. */
(function (global) {
	"use strict";

	const D = global.NLData;
	const S = global.NLState;
	const R = global.NLRender;
	const canvas = document.getElementById("game-canvas");
	let state = S.freshState();
	let toastTimer = 0;
	let lastTs = 0;

	const $ = (id) => document.getElementById(id);

	function show(id, on) {
		const el = $(id);
		if (!el) return;
		el.classList.toggle("open", !!on);
	}

	function toast(message) {
		const el = $("toast");
		el.textContent = message;
		el.classList.add("show");
		clearTimeout(toastTimer);
		toastTimer = setTimeout(() => el.classList.remove("show"), 1800);
	}

	function setArea(area) {
		state.area = area;
		show("order-dropdown", area === "taproom");
		show("comment-log", area === "taproom");
		show("catty-meter", area === "taproom");
		show("forest-map", area === "forest" && state.forest.mapOpen);
		show("cave-loops", area === "cave");
		show("spider-wrap", area === "breeding");
		show("expand-panel", area === "yard");
		if (area !== "floor") show("place-panel", false);
		renderHud();
		paintLists();
	}

	function enterPlay() {
		show("title-screen", false);
		show("setup-tier", false);
		show("medium-setup", false);
		show("detailed-setup", false);
		show("hud", true);
		show("area-nav", true);
		show("brew-tutorial", true);
		show("download-banner", true);
		show("place-panel", false);
		setArea("floor");
		toast("Welcome to " + state.breweryName);
	}

	function renderHud() {
		$("hud-name").textContent = state.breweryName;
		$("hud-cash").textContent = "$" + Math.round(state.cash);
		$("hud-day").textContent = "Mar " + state.day + " · " + Math.floor(state.minute / 60) + ":00";
		$("hud-prestige").textContent = "Prestige " + state.prestige;
		$("tutorial-copy").textContent = state.tutorial.step;
		const tier = D.cattyTier(state.cattyCount);
		$("catty-meter").textContent = "Catty Social Media · tier " + (tier + 1) + "/4 · " + D.CATTY_LINES[tier];
	}

	function paintLists() {
		const tankScroll = $("tank-menu-scroll");
		tankScroll.innerHTML = state.tanks.map((t) => (
			"<p><strong>" + t.kind + " " + t.id + "</strong> · " + t.currentBbl.toFixed(2) +
			" / " + t.capacity + " BBL · fill " + Math.round(t.fillLevel * 100) + "% (partial fills live)</p>"
		)).join("");

		const orders = state.orders.slice().sort((a, b) => a.remain - b.remain || a.id - b.id);
		$("order-list").innerHTML = orders.map((o) => (
			"<div class='order-row" + (state.selectedOrder === o.id ? " selected" : "") + "' data-order='" + o.id + "'>" +
			"<div class='badge'>" + o.badge + "</div><div>" + o.beer +
			"<div class='patience'><span style='width:" + Math.max(8, o.remain) + "%'></span></div></div></div>"
		)).join("");

		$("comment-scroll").innerHTML = state.comments.map((c) => (
			"<div class='comment" + (c.crossed ? " crossed" : "") + "' data-comment='" + c.id + "'>" +
			c.who + " — " + c.text + "</div>"
		)).join("") || "<p>No comments yet.</p>";

		const beers = S.aggregateBeers(state);
		$("fest-beers").innerHTML = beers.map((b) => (
			"<button type='button' class='secondary' data-beer='" + b.brand + "'>" + b.brand + " · Q" + b.quality + "</button>"
		)).join("") || "<p>Brew a batch first, then enter Beer Fest.</p>";

		if (state.breeding.child) {
			$("spider-notes").textContent = (state.breeding.child.notes || []).join(" · ") +
				" · AA% " + state.breeding.child.aa.toFixed(1) +
				" · X-Flavor " + state.breeding.child.xFlavor;
			R.drawSpider($("spider-graph"), state.breeding.child);
		} else {
			R.drawSpider($("spider-graph"), null);
		}

		$("lock-tip").textContent = S.outdoorLockReason(state, 400) || "Outdoor tanks unlocked.";
		$("loop-name").textContent = state.cave.loop.name + " · tanks " + state.cave.loop.tanks.join(", ");
	}

	function fillPresets(rowId, items, selectedId, onPick) {
		const row = $(rowId);
		row.innerHTML = "";
		items.forEach((item) => {
			const btn = document.createElement("button");
			btn.type = "button";
			btn.className = "preset" + (item.id === selectedId ? " selected" : "");
			btn.textContent = item.label || item;
			btn.addEventListener("click", () => onPick(item));
			row.appendChild(btn);
		});
	}

	function openBrand() {
		show("brand-panel", true);
		$("brand-name").value = state.breweryName;
		fillPresets("brand-logos", D.STARTER_LOGO_PRESETS, state.logo.id, (logo) => { state.logo = logo; });
		fillPresets("brand-brewers", D.STARTER_BREWER_PRESETS, state.brewer.id, (brewer) => { state.brewer = brewer; });
	}

	function bindUi() {
		$("btn-quick-start").addEventListener("click", () => {
			S.quickStart(state);
			enterPlay();
		});
		$("btn-new-game").addEventListener("click", () => {
			show("title-screen", false);
			show("setup-tier", true);
		});
		$("btn-fast").addEventListener("click", () => {
			S.quickStart(state);
			enterPlay();
		});
		$("btn-medium").addEventListener("click", () => {
			show("setup-tier", false);
			show("medium-setup", true);
			fillPresets("medium-names", D.STARTER_BREWERY_NAMES.map((n) => ({ id: n, label: n })), D.STARTER_BREWERY_NAMES[0], (item) => {
				$("medium-name").value = item.label;
			});
			fillPresets("medium-logos", D.STARTER_LOGO_PRESETS, D.STARTER_LOGO_PRESETS[0].id, (logo) => { state.logo = logo; });
			fillPresets("medium-brewers", D.STARTER_BREWER_PRESETS, D.STARTER_BREWER_PRESETS[0].id, (brewer) => { state.brewer = brewer; });
		});
		$("btn-detailed").addEventListener("click", () => {
			show("setup-tier", false);
			show("detailed-setup", true);
		});
		$("btn-medium-open").addEventListener("click", () => {
			S.applyIdentity(state, $("medium-name").value, state.logo, state.brewer, "medium");
			enterPlay();
		});
		$("btn-detailed-open").addEventListener("click", () => {
			S.applyIdentity(state, $("detailed-name").value, D.STARTER_LOGO_PRESETS[1], D.STARTER_BREWER_PRESETS[2], "detailed");
			enterPlay();
		});
		$("btn-brand").addEventListener("click", openBrand);
		if ($("btn-equipment")) {
			$("btn-equipment").addEventListener("click", () => {
				const panel = $("place-panel");
				show("place-panel", !panel.classList.contains("open"));
			});
		}
		$("btn-brand-save").addEventListener("click", () => {
			state.breweryName = $("brand-name").value.trim() || state.breweryName;
			show("brand-panel", false);
			renderHud();
			toast("Brand updated");
		});
		$("btn-download").addEventListener("click", () => show("download-modal", true));
		$("btn-keep").addEventListener("click", () => show("download-modal", false));
		$("btn-releases").addEventListener("click", () => {
			window.open("https://github.com/graffold/noble_liquid/releases/latest", "_blank");
		});
		$("btn-brew-start").addEventListener("click", () => { toast(S.startBrew(state)); });
		$("btn-ko").addEventListener("click", () => { toast(S.completeKnockout(state, 4.7, 86)); });
		$("btn-filter").addEventListener("click", () => { toast(S.filterPartial(state, 1.5)); paintLists(); });
		$("btn-cip-caustic").addEventListener("click", () => { toast(S.runCip(state, "Caustic")); });
		$("btn-cip-paa").addEventListener("click", () => { toast(S.runCip(state, "PAA")); });
		$("btn-tanks").addEventListener("click", () => { show("tank-menu", true); paintLists(); });
		$("tank-menu-close").addEventListener("click", () => show("tank-menu", false));
		$("btn-place").addEventListener("click", () => { S.moveGhost(state, 260, 280, state.place.rotation); });
		$("btn-rotate").addEventListener("click", () => { S.moveGhost(state, state.place.x, state.place.y, (state.place.rotation + 90) % 360); });
		$("btn-place-ok").addEventListener("click", () => { toast(S.confirmPlace(state)); });
		$("btn-stack").addEventListener("click", () => {
			state.stackPick = "Bottom / Middle / Top";
			toast("Stack picker · Bottom, Middle, Top");
		});
		$("btn-buy-brewhouse").addEventListener("click", () => { toast(S.buyBrewhouse(state)); });
		$("btn-move-brewhouse").addEventListener("click", () => toast("Move Brewhouse"));
		$("btn-sell-brewhouse").addEventListener("click", () => { toast(S.sellBrewhouse(state)); });
		$("btn-fest").addEventListener("click", () => { S.skipToFest(state); show("fest-panel", true); paintLists(); });
		$("fest-stay").addEventListener("click", () => { state.fest.prompted = false; show("fest-panel", false); });
		$("btn-cross-hop").addEventListener("click", () => { toast(S.crossHop(state)); paintLists(); setArea("breeding"); });
		$("btn-fruit").addEventListener("click", () => { state.breeding.fruit = "orange"; toast("+15% Citrus"); });
		$("btn-upgrade-dual").addEventListener("click", () => toast(S.installUpgrade(state, "Dual-Outlet")));
		$("btn-upgrade-valves").addEventListener("click", () => toast(S.installUpgrade(state, "Automated Valves")));
		$("btn-upgrade-yeast").addEventListener("click", () => toast(S.installUpgrade(state, "Dedicated Yeast Loop")));
		$("btn-decor").addEventListener("click", () => toast(S.craftDecor(state, "hammered_copper_bar_top", "Hammered Copper Bar Top")));
		$("btn-prepare").addEventListener("click", () => {
			const ring = S.adjacentPlots(state);
			if (ring[0]) toast(S.prepareExpansion(state, ring[0]));
		});
		$("btn-heavy").addEventListener("click", () => toast(S.heavyFoundation(state, [3, 0])));
		$("btn-roof").addEventListener("click", () => toast(S.retrofitRoof(state, [0, 3])));
		$("btn-catty").addEventListener("click", () => { toast(S.noteCatty(state)); renderHud(); });
		$("order-list").addEventListener("click", (ev) => {
			const row = ev.target.closest("[data-order]");
			if (!row) return;
			state.selectedOrder = Number(row.getAttribute("data-order"));
			S.serveOrder(state, state.selectedOrder);
			paintLists();
		});
		$("comment-scroll").addEventListener("click", (ev) => {
			const row = ev.target.closest("[data-comment]");
			if (!row) return;
			S.crossComment(state, Number(row.getAttribute("data-comment")));
			paintLists();
		});
		$("fest-beers").addEventListener("click", (ev) => {
			const btn = ev.target.closest("[data-beer]");
			if (!btn) return;
			toast(S.enterFest(state, btn.getAttribute("data-beer")));
			show("fest-panel", false);
			renderHud();
		});
		document.querySelectorAll("[data-area]").forEach((btn) => {
			btn.addEventListener("click", () => setArea(btn.getAttribute("data-area")));
		});

		window.addEventListener("keydown", (ev) => {
			if (ev.key === "m" || ev.key === "M") {
				if (state.area === "forest") {
					state.forest.mapOpen = !state.forest.mapOpen;
					show("forest-map", state.forest.mapOpen);
				}
			}
		});

		const tutorial = $("brew-tutorial");
		let drag = null;
		tutorial.addEventListener("pointerdown", (ev) => {
			drag = { x: ev.clientX - tutorial.offsetLeft, y: ev.clientY - tutorial.offsetTop };
			tutorial.setPointerCapture(ev.pointerId);
		});
		tutorial.addEventListener("pointermove", (ev) => {
			if (!drag) return;
			const x = Math.max(8, Math.min(window.innerWidth - tutorial.offsetWidth - 8, ev.clientX - drag.x));
			const y = Math.max(8, Math.min(window.innerHeight - tutorial.offsetHeight - 8, ev.clientY - drag.y));
			tutorial.style.left = x + "px";
			tutorial.style.top = y + "px";
			tutorial.style.bottom = "auto";
		});
		tutorial.addEventListener("pointerup", () => { drag = null; });
	}

	function frame(ts) {
		if (!lastTs) lastTs = ts;
		const dt = Math.min(0.05, (ts - lastTs) / 1000);
		lastTs = ts;
		if (state.screen === "play" && state.brew.active) {
			S.tickBrew(state, dt * 40);
			if (!state.brew.active) toast(state.toast);
			renderHud();
		}
		if (state.screen === "play") R.draw(canvas, state);
		requestAnimationFrame(frame);
	}

	function smoke() {
		S.quickStart(state);
		enterPlay();
		S.startBrew(state);
		S.completeKnockout(state, 4.7, 88);
		S.filterPartial(state, 1.5);
		setArea("taproom");
		if (state.orders[0]) S.serveOrder(state, state.orders[0].id);
		S.skipToFest(state);
		S.enterFest(state);
		setArea("breeding");
		S.crossHop(state);
		setArea("cave");
		S.installUpgrade(state, "dual_outlet");
		S.craftDecor(state, "hammered_copper_bar_top", "Hammered Copper Bar Top");
		setArea("yard");
		const ring = S.adjacentPlots(state);
		if (ring[0]) S.prepareExpansion(state, ring[0]);
		paintLists();
		document.documentElement.setAttribute("data-smoke", "ok");
		document.documentElement.setAttribute("data-brewery", state.breweryName);
	}

	function boot() {
		bindUi();
		show("title-screen", true);
		$("btn-quick-start").focus();
		fillPresets("medium-names", D.STARTER_BREWERY_NAMES.map((n) => ({ id: n, label: n })), "Liquid Bliss", () => {});
		requestAnimationFrame(frame);
		if (new URLSearchParams(location.search).get("smoke") === "1") smoke();
	}

	global.NobleLiquid = {
		getState: () => state,
		quickStart: () => { S.quickStart(state); enterPlay(); },
		startBrew: () => S.startBrew(state),
		completeKnockout: (bbl, q) => S.completeKnockout(state, bbl, q),
		filterPartial: (n) => S.filterPartial(state, n),
		setArea,
		crossHop: () => S.crossHop(state),
		prepareExpansion: () => {
			const ring = S.adjacentPlots(state);
			return ring[0] ? S.prepareExpansion(state, ring[0]) : "";
		},
		smoke,
	};

	if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", boot);
	else boot();
}(window));
