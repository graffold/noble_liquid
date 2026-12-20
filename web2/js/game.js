/* Noble Liquid 2D Game Boy / Zelda-style pixel brewery. */
(function (global) {
	"use strict";

	const D = global.NL2Data;
	const S = global.NL2State;
	const W = global.NL2World;
	const R = global.NL2Render;
	const canvas = document.getElementById("game-canvas");
	const ctx = canvas.getContext("2d");
	ctx.imageSmoothingEnabled = false;

	const keys = {};
	const touch = { up: false, down: false, left: false, right: false, a: false, b: false };
	const images = {};
	const failedSprites = [];
	let manifestFiles = [];
	let state = S.freshState();
	let player = { x: 152, y: 176, facing: "down", walking: false, dash: 0 };
	let patrons = [];
	let fade = 0;
	let fadeDir = 0;
	let pendingDoor = null;
	let frame = 0;
	let lastTs = 0;
	let toastTimer = 0;
	let aLatch = false;
	let bLatch = false;
	let ready = false;

	const $ = (id) => document.getElementById(id);

	function show(id, on) {
		const el = $(id);
		if (!el) return;
		if (el.classList.contains("screen")) el.classList.toggle("open", !!on);
		else el.hidden = !on;
	}

	function toast(message) {
		if (!message) return;
		const el = $("toast");
		el.textContent = message;
		el.classList.add("show");
		clearTimeout(toastTimer);
		toastTimer = setTimeout(() => el.classList.remove("show"), 1800);
	}

	function room() {
		return W.ROOMS[state.room];
	}

	function fitCanvas() {
		const coarse = window.matchMedia("(pointer: coarse)").matches || window.innerWidth < 820;
		const padY = coarse ? 168 : 16;
		const scale = Math.max(1, Math.floor(Math.min(
			(window.innerWidth - 8) / R.VIEW_W,
			(window.innerHeight - padY) / R.VIEW_H,
		)));
		canvas.style.width = (R.VIEW_W * scale) + "px";
		canvas.style.height = (R.VIEW_H * scale) + "px";
		show("touch", coarse && state.screen === "play");
	}

	function loadSprites() {
		return fetch("assets/sprites/manifest.json?v=1")
			.then((r) => r.json())
			.then((man) => {
				manifestFiles = man.files.slice();
				return Promise.all(man.files.map((rel) => new Promise((resolve) => {
					const img = new Image();
					img.onload = () => { images[rel] = img; resolve(); };
					img.onerror = () => { failedSprites.push(rel); resolve(); };
					img.src = "assets/sprites/" + rel + "?v=1";
				})));
			});
	}

	function spawnPatrons() {
		patrons = [
			{ kind: "patron_a", x: 152, y: 28, facing: "down", walking: true, badge: "T1", tx: 44, ty: 88, seated: false },
			{ kind: "patron_b", x: 160, y: 36, facing: "down", walking: true, badge: "B2", tx: 252, ty: 88, seated: false },
			{ kind: "patron_c", x: 144, y: 40, facing: "down", walking: true, badge: "T2", tx: 108, ty: 88, seated: false },
			{ kind: "patron_a", x: 168, y: 44, facing: "down", walking: true, badge: "B1", tx: 188, ty: 88, seated: false },
		];
	}

	function enterPlay() {
		state.screen = "play";
		state.room = "brewhouse";
		player.x = W.ROOMS.brewhouse.spawn.x;
		player.y = W.ROOMS.brewhouse.spawn.y;
		player.facing = "down";
		spawnPatrons();
		show("title-screen", false);
		show("hud", true);
		fitCanvas();
		if (state.fest.prompted) show("fest-panel", true);
		toast("Welcome to " + state.breweryName);
		paintHud();
	}

	function paintHud() {
		$("hud-name").textContent = state.breweryName;
		$("hud-meta").textContent = "$" + Math.round(state.cash) + " · Mar " + state.day + " · P" + state.prestige;
		$("hud-room").textContent = room().name;
		const near = currentNear();
		$("hud-hint").textContent = near ? ("A · " + hintFor(near)) : "WASD walk · A use · B dash · M map";
		const tap = state.room === "taproom";
		show("comment-log", tap);
		show("catty-meter", tap);
		if (tap) {
			const tier = D.cattyTier(state.cattyCount);
			$("catty-meter").textContent = "Catty Social · tier " + (tier + 1) + "/4 · " + D.CATTY_LINES[tier];
			$("comment-scroll").innerHTML = state.comments.map((c) => (
				"<div class='comment" + (c.crossed ? " crossed" : "") + "' data-comment='" + c.id + "'>" +
				c.who + " — " + c.text + "</div>"
			)).join("") || "<p>No comments yet.</p>";
		}
		show("map-overlay", state.room === "forest" && state.forest.mapOpen);
		if (state.room === "forest" && state.forest.mapOpen) R.drawMap($("map-canvas"), state);
		if (state.dialog) {
			show("dialog", true);
			$("dialog-name").textContent = state.dialog.name;
			$("dialog-copy").textContent = state.dialog.copy;
		} else {
			show("dialog", false);
		}
		document.documentElement.dataset.playerX = String(Math.round(player.x));
		document.documentElement.dataset.playerY = String(Math.round(player.y));
		document.documentElement.dataset.room = state.room;
		document.documentElement.dataset.screen = state.screen;
	}

	function hintFor(near) {
		const id = near.interact || near.badge;
		const table = {
			mash: "Mash Tun", kettle: "Boil Kettle", fv: "Fermentor", filter: "Filter / rack BBT",
			bbt: "Bright tank", taps: "Pour pint", stairs: "Cave stairs", stairs_up: "Climb up",
			harvest: "Harvest hops", water: "Water beds", bench: "Breeding bench", thorne: "Talk",
			pump: "Water pump", forage: "Forage", clearing: "Clearing", pipes: "Pipe loops",
			decor: "Craft copper", fest: "Beer Fest", menu: "Chalkboard",
			T1: "Serve T1", T2: "Serve T2", B1: "Serve B1", B2: "Serve B2",
		};
		return table[id] || "Use";
	}

	function currentNear() {
		const extras = state.room === "taproom" ? patrons.filter((p) => p.interact || p.badge).map((p) => ({
			interact: p.badge, badge: p.badge, x: p.x, y: p.y,
		})) : [];
		return W.nearestInteract(room(), player, extras);
	}

	function pressedA() {
		return keys.a && !aLatch;
	}
	function pressedB() {
		return keys.b && !bLatch;
	}

	function interact() {
		if (state.dialog) {
			state.dialog = null;
			return;
		}
		if ($("fest-panel") && !$("fest-panel").hidden) return;
		const near = currentNear();
		if (!near) return;
		const id = near.interact;
		if (id === "mash" || id === "kettle") {
			if (!state.brew.active) toast(S.startBrew(state));
			else S.say(state, "BREWHOUSE", "Batch " + state.brew.batch + " · " + state.brew.step + " · " + Math.floor(state.brew.elapsed) + "/269 min. Knockout at ≥ 4.5 BBL.");
		} else if (id === "fv") {
			if (state.brew.active && state.brew.elapsed >= D.BATCH_MINUTES - 1) toast(S.completeKnockout(state, 4.7, 86));
			else if (state.brew.active) S.say(state, "FV", "Fermentor waiting. Mash, boil, then knockout ≥ 4.5 BBL.");
			else {
				const fv = state.tanks.find((t) => t.kind === "FV");
				S.say(state, "FV", fv.currentBbl > 0 ? (fv.beer + " · " + fv.currentBbl.toFixed(2) + " BBL") : "Empty fermentor. Start a brew at the mash tun.");
			}
		} else if (id === "filter" || id === "bbt") {
			toast(S.filterToBbt(state));
		} else if (id === "taps") {
			toast(S.pourPint(state));
		} else if (id === "T1" || id === "T2" || id === "B1" || id === "B2" || near.badge) {
			toast(S.serveOrder(state, near.badge || id));
		} else if (id === "stairs") {
			beginTransition({ to: "cave", spawn: W.ROOMS.cave.spawn });
		} else if (id === "stairs_up") {
			beginTransition({ to: "brewhouse", spawn: { x: 56, y: 176 } });
		} else if (id === "harvest") {
			toast(S.harvestHops(state));
		} else if (id === "water") {
			toast(S.waterBeds(state));
		} else if (id === "bench" || id === "thorne") {
			toast(S.crossHop(state));
			show("spider-wrap", true);
			R.drawSpider($("spider-graph"), state.breeding.child);
			$("spider-notes").textContent = "AA% " + state.breeding.child.aa.toFixed(1) +
				" · X-Flavor " + state.breeding.child.xFlavor +
				" · " + (state.breeding.child.notes || []).join(" · ");
			S.say(state, "DR. ARIS THORNE", "Diploid XX × XY. Watch AA% and the flavor spider. X-Flavor stays clamped.");
		} else if (id === "pump") {
			toast(S.usePump(state));
		} else if (id === "forage") {
			toast(S.forage(state, near.label || "herb"));
		} else if (id === "clearing") {
			toast(S.findClearing(state, near.label || "clearing"));
		} else if (id === "pipes") {
			toast(S.inspectCave(state));
			S.say(state, "CAVE CELLAR", "Pipe loops: copper transfer, blue airflow, green CIP. Stone and copper keep the cellar quiet.");
		} else if (id === "decor") {
			toast(S.craftDecor(state));
		} else if (id === "fest") {
			S.skipToFest(state);
			openFest();
		} else if (id === "menu") {
			S.say(state, "TAPROOM", "T1 T2 B1 B2 · pour at the brass taps, walk the pint over, A to serve.");
		}
		paintHud();
	}

	function openFest() {
		show("fest-panel", true);
		const box = $("fest-beers");
		box.innerHTML = "";
		if (!state.beers.length) {
			box.innerHTML = "<p>Brew a batch first, then enter Beer Fest.</p>";
			return;
		}
		state.beers.forEach((b) => {
			const btn = document.createElement("button");
			btn.type = "button";
			btn.textContent = b.brand + " · Q" + b.quality;
			btn.addEventListener("click", () => {
				toast(S.enterFest(state, b.brand));
				show("fest-panel", false);
				paintHud();
			});
			box.appendChild(btn);
		});
	}

	function beginTransition(door) {
		if (fadeDir !== 0) return;
		pendingDoor = door;
		fadeDir = 1;
	}

	function applyDoor(door) {
		state.room = door.to;
		player.x = door.spawn.x;
		player.y = door.spawn.y;
		state.forest.mapOpen = false;
		show("spider-wrap", false);
		if (state.room === "taproom") spawnPatrons();
		paintHud();
	}

	function movePlayer(dt) {
		const left = keys.left || touch.left;
		const right = keys.right || touch.right;
		const up = keys.up || touch.up;
		const down = keys.down || touch.down;
		let dx = 0;
		let dy = 0;
		if (left) dx -= 1;
		if (right) dx += 1;
		if (up) dy -= 1;
		if (down) dy += 1;
		player.walking = dx !== 0 || dy !== 0;
		if (!player.walking) return;
		if (Math.abs(dx) > Math.abs(dy)) player.facing = dx < 0 ? "left" : "right";
		else player.facing = dy < 0 ? "up" : "down";
		const dash = (keys.b || touch.b || player.dash > 0) ? 1.7 : 1;
		const speed = 52 * dash;
		const nx = player.x + dx * speed * dt;
		const ny = player.y + dy * speed * dt;
		if (!W.blocked(room(), nx, player.y, 16, 24)) player.x = nx;
		if (!W.blocked(room(), player.x, ny, 16, 24)) player.y = ny;
		player.x = Math.max(0, Math.min(304, player.x));
		player.y = Math.max(0, Math.min(216, player.y));
		const door = W.doorAt(room(), player.x, player.y);
		if (door) beginTransition(door);
	}

	function updatePatrons(dt) {
		if (state.room !== "taproom") return;
		patrons.forEach((p) => {
			const order = state.orders.find((o) => o.badge === p.badge);
			if (!order) {
				p.seated = false;
				p.walking = true;
				p.ty = 20;
				p.tx = 152;
			} else if (!p.seated) {
				p.tx = W.ROOMS.taproom.seats[p.badge].x;
				p.ty = W.ROOMS.taproom.seats[p.badge].y;
			}
			const dx = p.tx - p.x;
			const dy = p.ty - p.y;
			const dist = Math.hypot(dx, dy);
			if (dist < 2) {
				p.walking = false;
				p.seated = !!order;
				p.facing = "down";
				return;
			}
			p.walking = true;
			p.x += (dx / dist) * 28 * dt;
			p.y += (dy / dist) * 28 * dt;
			p.facing = Math.abs(dx) > Math.abs(dy) ? (dx < 0 ? "left" : "right") : (dy < 0 ? "up" : "down");
		});
	}

	function draw() {
		ctx.imageSmoothingEnabled = false;
		ctx.fillStyle = "#101820";
		ctx.fillRect(0, 0, 320, 240);
		if (state.screen !== "play" || !ready) return;
		const rm = room();
		const drawables = R.drawRoom(ctx, images, rm, state, frame);
		drawables.push({ y: player.y + 24, kind: "player" });
		if (state.room === "taproom") {
			patrons.forEach((p) => drawables.push({ y: p.y + 24, kind: "patron", ref: p }));
		}
		drawables.sort((a, b) => a.y - b.y);
		drawables.forEach((d) => {
			if (d.kind === "prop") {
				R.drawImage(ctx, images, R.propSprite(d.ref, state, frame), d.ref.x, d.ref.y);
			} else if (d.kind === "npc") {
				R.drawActor(ctx, images, "npc/" + d.ref.kind + "_", d.ref.facing, false, frame, d.ref.x, d.ref.y);
			} else if (d.kind === "patron") {
				R.drawActor(ctx, images, "npc/" + d.ref.kind + "_", d.ref.facing, d.ref.walking, frame, d.ref.x, d.ref.y);
				const order = state.orders.find((o) => o.badge === d.ref.badge);
				if (order && d.ref.seated) {
					R.drawImage(ctx, images, order.remain < 25 ? "props/badge_bang.png" : "props/pint.png", d.ref.x + 2, d.ref.y - 14);
				}
			} else if (d.kind === "player") {
				R.drawActor(ctx, images, "player/", player.facing, player.walking, frame, player.x, player.y);
				if (state.holdingPint) R.drawImage(ctx, images, "props/pint.png", player.x + 10, player.y + 8);
			}
		});
		const near = currentNear();
		if (near) {
			const ix = (near.x || player.x) + 2;
			const iy = (near.y || player.y) - 14;
			R.drawImage(ctx, images, "props/badge_a.png", ix, iy);
		}
		if (state.fest.awards && state.fest.awards.medal) {
			const medal = "props/medal_" + state.fest.awards.medal.toLowerCase() + ".png";
			R.drawImage(ctx, images, medal, 292, 8);
			R.drawImage(ctx, images, "props/trophy.png", 272, 4);
		}
		if (fade > 0) {
			ctx.fillStyle = "rgba(16, 12, 10," + fade + ")";
			ctx.fillRect(0, 0, 320, 240);
		}
	}

	function tick(ts) {
		if (!lastTs) lastTs = ts;
		const dt = Math.min(0.05, (ts - lastTs) / 1000);
		lastTs = ts;
		frame = (frame + 1) % 60;
		if (state.screen === "play" && fadeDir === 0) {
			movePlayer(dt);
			updatePatrons(dt);
			if (state.brew.active) {
				S.tickBrew(state, dt * 12);
				if (!state.brew.active) toast(state.toast);
			}
			if (state.room === "taproom") S.tickPatience(state, dt);
			if (pressedA() || (touch.a && !aLatch)) interact();
			if (pressedB() || (touch.b && !bLatch)) {
				if (state.dialog) state.dialog = null;
				else if (!$("spider-wrap").hidden) show("spider-wrap", false);
				else if (state.forest.mapOpen) state.forest.mapOpen = false;
				else player.dash = 0.18;
			}
			if (player.dash > 0) player.dash -= dt;
		}
		if (fadeDir === 1) {
			fade = Math.min(1, fade + dt * 4);
			if (fade >= 1 && pendingDoor) {
				applyDoor(pendingDoor);
				pendingDoor = null;
				fadeDir = -1;
			}
		} else if (fadeDir === -1) {
			fade = Math.max(0, fade - dt * 4);
			if (fade <= 0) fadeDir = 0;
		}
		aLatch = !!(keys.a || touch.a);
		bLatch = !!(keys.b || touch.b);
		if (state.screen === "play") paintHud();
		draw();
		requestAnimationFrame(tick);
	}

	function bindKeys() {
		const downMap = {
			ArrowLeft: "left", ArrowRight: "right", ArrowUp: "up", ArrowDown: "down",
			a: "left", d: "right", w: "up", s: "down",
			A: "left", D: "right", W: "up", S: "down",
			z: "a", Z: "a", e: "a", E: "a", " ": "a", Enter: "a",
			x: "b", X: "b", Shift: "b",
		};
		window.addEventListener("keydown", (ev) => {
			if (ev.key === "m" || ev.key === "M") {
				if (state.room === "forest") {
					state.forest.mapOpen = !state.forest.mapOpen;
					paintHud();
				}
			}
			if (ev.key === "1") beginTransition({ to: "brewhouse", spawn: W.ROOMS.brewhouse.spawn });
			if (ev.key === "2") beginTransition({ to: "taproom", spawn: W.ROOMS.taproom.spawn });
			if (ev.key === "3") beginTransition({ to: "yard", spawn: W.ROOMS.yard.spawn });
			if (ev.key === "4") beginTransition({ to: "forest", spawn: W.ROOMS.forest.spawn });
			const k = downMap[ev.key];
			if (k) {
				keys[k] = true;
				ev.preventDefault();
			}
		});
		window.addEventListener("keyup", (ev) => {
			const k = downMap[ev.key];
			if (k) keys[k] = false;
		});
	}

	function bindTouch() {
		document.querySelectorAll("#dpad [data-dir]").forEach((btn) => {
			const dir = btn.getAttribute("data-dir");
			const on = (v) => (ev) => { ev.preventDefault(); touch[dir] = v; };
			btn.addEventListener("pointerdown", on(true));
			btn.addEventListener("pointerup", on(false));
			btn.addEventListener("pointerleave", on(false));
		});
		$("btn-a").addEventListener("pointerdown", (ev) => { ev.preventDefault(); touch.a = true; });
		$("btn-a").addEventListener("pointerup", () => { touch.a = false; });
		$("btn-b").addEventListener("pointerdown", (ev) => { ev.preventDefault(); touch.b = true; });
		$("btn-b").addEventListener("pointerup", () => { touch.b = false; });
	}

	function bindUi() {
		$("btn-quick-start").addEventListener("click", () => {
			S.quickStart(state);
			enterPlay();
		});
		$("fest-stay").addEventListener("click", () => {
			state.fest.prompted = false;
			show("fest-panel", false);
		});
		$("comment-scroll").addEventListener("click", (ev) => {
			const row = ev.target.closest("[data-comment]");
			if (!row) return;
			S.crossComment(state, Number(row.getAttribute("data-comment")));
			paintHud();
		});
		window.addEventListener("resize", fitCanvas);
	}

	function boot() {
		bindKeys();
		bindTouch();
		bindUi();
		fitCanvas();
		show("title-screen", true);
		$("btn-quick-start").focus();
		loadSprites().then(() => {
			ready = true;
			requestAnimationFrame(tick);
		});
	}

	global.NobleLiquid2 = {
		getState: () => state,
		getPlayer: () => ({ x: player.x, y: player.y, room: state.room, facing: player.facing }),
		quickStart: () => { S.quickStart(state); enterPlay(); },
		failedSprites: () => failedSprites.slice(),
		loadedCount: () => Object.keys(images).length,
		manifestCount: () => manifestFiles.length,
	};

	if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", boot);
	else boot();
}(window));
