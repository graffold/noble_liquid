/* Canvas renderer for the cozy brewery floor, taproom, forest, cave, and yard. */
(function (global) {
	"use strict";

	const D = global.NLData;
	const P = D.PALETTE;
	const images = {};
	const ASSETS = [
		"assets/floors/wood.png",
		"assets/floors/epoxy.png",
		"assets/walls/pub.png",
		"assets/stations/brewhouse.png",
		"assets/stations/fermentor.png",
		"assets/stations/unitank.png",
		"assets/stations/bright_tank.png",
		"assets/stations/bar.png",
		"assets/stations/backbar.png",
		"assets/stations/stool.png",
		"assets/stations/door.png",
		"assets/stations/sack.png",
		"assets/stations/scale.png",
		"assets/stations/chalkboard.png",
		"assets/stations/pint.png",
		"assets/stations/faucet.png",
		"assets/stations/tap_handle.png",
		"assets/stations/desk.png",
		"assets/player/idle_front.png",
		"assets/player/idle_back.png",
		"assets/player/idle_side.png",
		"assets/player/walk_front_0.png",
		"assets/player/walk_front_1.png",
		"assets/player/walk_front_2.png",
		"assets/player/walk_front_3.png",
		"assets/player/walk_back_0.png",
		"assets/player/walk_back_1.png",
		"assets/player/walk_back_2.png",
		"assets/player/walk_back_3.png",
		"assets/player/walk_side_0.png",
		"assets/player/walk_side_1.png",
		"assets/player/walk_side_2.png",
		"assets/player/walk_side_3.png",
	];

	function loadAssets() {
		ASSETS.forEach((src) => {
			if (images[src]) return;
			const img = new Image();
			img.src = src;
			images[src] = img;
		});
	}

	function ready(src) {
		const img = images[src];
		return img && img.complete && img.naturalWidth > 0;
	}

	function resize(canvas) {
		const dpr = Math.max(1, window.devicePixelRatio || 1);
		const w = window.innerWidth;
		const h = window.innerHeight;
		canvas.width = Math.floor(w * dpr);
		canvas.height = Math.floor(h * dpr);
		canvas.style.width = w + "px";
		canvas.style.height = h + "px";
		const ctx = canvas.getContext("2d");
		ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
		ctx.imageSmoothingEnabled = false;
		return { ctx, w, h };
	}

	function roundRect(ctx, x, y, w, h, r) {
		ctx.beginPath();
		ctx.moveTo(x + r, y);
		ctx.arcTo(x + w, y, x + w, y + h, r);
		ctx.arcTo(x + w, y + h, x, y + h, r);
		ctx.arcTo(x, y + h, x, y, r);
		ctx.arcTo(x, y, x + w, y, r);
		ctx.closePath();
	}

	function tile(ctx, src, w, h, fallback) {
		if (ready(src)) {
			const pat = ctx.createPattern(images[src], "repeat");
			ctx.fillStyle = pat;
		} else {
			ctx.fillStyle = fallback;
		}
		ctx.fillRect(0, 0, w, h);
	}

	function sprite(ctx, src, x, y, scale) {
		if (!ready(src)) return false;
		const img = images[src];
		const s = scale || 1;
		ctx.drawImage(img, x, y, img.naturalWidth * s, img.naturalHeight * s);
		return true;
	}

	function oakPlanks(ctx, w, h) {
		tile(ctx, "assets/floors/wood.png", w, h, P.oak);
		ctx.fillStyle = "rgba(74, 44, 26, 0.18)";
		for (let y = 0; y < h; y += 28) ctx.fillRect(0, y, w, 2);
		for (let x = 0; x < w; x += 96) {
			ctx.fillStyle = "rgba(242, 207, 126, 0.05)";
			ctx.fillRect(x, 0, 2, h);
		}
	}

	function epoxyFloor(ctx, w, h) {
		oakPlanks(ctx, w, h);
		ctx.fillStyle = "rgba(94, 122, 114, 0.28)";
		ctx.fillRect(48, 118, Math.min(520, w - 96), 210);
		ctx.strokeStyle = "rgba(199, 122, 71, 0.45)";
		ctx.lineWidth = 3;
		ctx.strokeRect(48, 118, Math.min(520, w - 96), 210);
	}

	function lantern(ctx, x, y, t, radius) {
		const flicker = 0.82 + Math.sin(t * 7.3 + x) * 0.08 + Math.sin(t * 13.1) * 0.04;
		const r = (radius || 90) * flicker;
		const g = ctx.createRadialGradient(x, y, 6, x, y, r);
		g.addColorStop(0, "rgba(242, 197, 106, 0.42)");
		g.addColorStop(0.45, "rgba(224, 160, 58, 0.16)");
		g.addColorStop(1, "rgba(224, 160, 58, 0)");
		ctx.fillStyle = g;
		ctx.beginPath();
		ctx.arc(x, y, r, 0, Math.PI * 2);
		ctx.fill();
		ctx.fillStyle = P.copperDark;
		ctx.fillRect(x - 4, y - 16, 8, 10);
		ctx.fillStyle = P.lantern;
		ctx.beginPath();
		ctx.arc(x, y - 4, 6, 0, Math.PI * 2);
		ctx.fill();
	}

	function steam(ctx, x, y, t) {
		for (let i = 0; i < 4; i += 1) {
			const p = (t * 0.35 + i * 0.22) % 1;
			ctx.fillStyle = "rgba(251, 245, 240, " + (0.28 * (1 - p)) + ")";
			ctx.beginPath();
			ctx.ellipse(x + Math.sin(t * 2 + i) * 6, y - p * 36, 7 + p * 6, 4 + p * 3, 0, 0, Math.PI * 2);
			ctx.fill();
		}
	}

	function copperVessel(ctx, x, y, w, h, fill, label) {
		const grd = ctx.createLinearGradient(x, y, x + w, y);
		grd.addColorStop(0, P.copperDark);
		grd.addColorStop(0.35, P.copperHot);
		grd.addColorStop(0.55, P.copper);
		grd.addColorStop(1, P.copperDark);
		ctx.fillStyle = grd;
		roundRect(ctx, x, y, w, h, 12);
		ctx.fill();
		ctx.fillStyle = "rgba(255, 244, 210, 0.28)";
		ctx.fillRect(x + 8, y + 8, 6, h - 18);
		const fh = Math.max(0, (h - 22) * fill);
		ctx.fillStyle = P.amberDeep;
		ctx.fillRect(x + 10, y + h - 10 - fh, w - 20, fh);
		ctx.fillStyle = P.amber;
		ctx.fillRect(x + 10, y + h - 10 - fh, w - 20, Math.min(6, fh));
		ctx.strokeStyle = P.gold;
		ctx.lineWidth = 2;
		roundRect(ctx, x, y, w, h, 12);
		ctx.stroke();
		ctx.fillStyle = P.cream;
		ctx.font = "700 12px Outfit, sans-serif";
		ctx.fillText(label, x + 8, y - 6);
	}

	function steelTank(ctx, t, selected) {
		const fill = t.fillLevel;
		const x = t.x;
		const y = t.y - t.stack * 10;
		const grd = ctx.createLinearGradient(x, y, x + 52, y);
		grd.addColorStop(0, P.steelDark);
		grd.addColorStop(0.38, "#F7FBFC");
		grd.addColorStop(0.62, P.steel);
		grd.addColorStop(1, "#8E9BA3");
		ctx.fillStyle = grd;
		roundRect(ctx, x, y, 52, 78, 10);
		ctx.fill();
		ctx.fillStyle = "rgba(255,255,255,0.35)";
		ctx.fillRect(x + 8, y + 10, 5, 56);
		ctx.fillStyle = "rgba(184, 106, 28, 0.72)";
		ctx.fillRect(x + 10, y + 70 - 52 * fill, 32, 52 * fill);
		ctx.strokeStyle = selected ? P.gold : P.ink;
		ctx.lineWidth = selected ? 3 : 2;
		roundRect(ctx, x, y, 52, 78, 10);
		ctx.stroke();
		ctx.fillStyle = P.cream;
		ctx.font = "700 12px Outfit, sans-serif";
		ctx.fillText(t.kind, x + 8, y - 6);
		ctx.fillText((t.currentBbl || 0).toFixed(1) + " BBL", x + 4, y + 94);
	}

	function drawShadow(ctx, x, y) {
		ctx.fillStyle = "rgba(16, 20, 18, 0.32)";
		ctx.beginPath();
		ctx.ellipse(x, y + 4, 16, 6, 0, 0, Math.PI * 2);
		ctx.fill();
	}

	function playerSpriteKey(facing, moving, frame) {
		const dir = facing === "up" ? "back" : (facing === "left" || facing === "right") ? "side" : "front";
		if (!moving) return "assets/player/idle_" + dir + ".png";
		return "assets/player/walk_" + dir + "_" + (frame % 4) + ".png";
	}

	function drawHat(ctx, look, hat, facing, hx, hy) {
		if (!hat || hat === "none") return;
		ctx.fillStyle = look.hat;
		if (hat === "brewcap") {
			ctx.fillRect(hx - 9, hy - 12, 18, 6);
			ctx.fillRect(hx - 11, hy - 8, 22, 3);
		} else if (hat === "bandana") {
			ctx.fillRect(hx - 9, hy - 8, 18, 5);
			if (facing !== "up") ctx.fillRect(hx + 6, hy - 4, 5, 8);
		} else if (hat === "beanie") {
			roundRect(ctx, hx - 9, hy - 14, 18, 12, 6);
			ctx.fill();
		} else if (hat === "seedcap") {
			ctx.beginPath();
			ctx.ellipse(hx, hy - 8, 11, 6, 0, Math.PI, 0);
			ctx.fill();
			ctx.fillRect(hx - 12, hy - 8, 24, 3);
		}
	}

	function drawCarry(ctx, kind, x, y, facing, bob) {
		const side = facing === "left" ? -1 : 1;
		const cx = x + side * 16;
		const cy = y - 18 + bob;
		if (kind === "pint") {
			ctx.fillStyle = "rgba(247, 241, 228, 0.92)";
			ctx.fillRect(cx - 6, cy - 14, 12, 16);
			ctx.fillStyle = P.amber;
			ctx.fillRect(cx - 5, cy - 10, 10, 11);
			ctx.fillStyle = P.foam;
			ctx.fillRect(cx - 6, cy - 16, 12, 4);
			ctx.strokeStyle = P.copper;
			ctx.strokeRect(cx - 6, cy - 14, 12, 16);
		} else if (kind === "sack") {
			ctx.fillStyle = P.parchment;
			roundRect(ctx, cx - 8, cy - 12, 16, 16, 3);
			ctx.fill();
			ctx.strokeStyle = P.oak;
			ctx.stroke();
		} else if (kind === "can") {
			ctx.fillStyle = P.steel;
			ctx.fillRect(cx - 7, cy - 8, 12, 10);
			ctx.fillStyle = P.copper;
			ctx.fillRect(cx + 4, cy - 12, 8, 3);
		} else if (kind === "bines") {
			ctx.strokeStyle = P.hop;
			ctx.lineWidth = 2;
			ctx.beginPath();
			ctx.moveTo(cx, cy + 6);
			ctx.quadraticCurveTo(cx + 6, cy - 8, cx - 2, cy - 16);
			ctx.stroke();
			ctx.fillStyle = P.hopGold;
			ctx.beginPath();
			ctx.ellipse(cx + 2, cy - 10, 4, 6, 0.4, 0, Math.PI * 2);
			ctx.fill();
		} else if (kind === "lantern") {
			ctx.fillStyle = P.copperDark;
			ctx.fillRect(cx - 4, cy - 12, 8, 10);
			ctx.fillStyle = P.lantern;
			ctx.fillRect(cx - 3, cy - 10, 6, 6);
		} else if (kind === "mallet") {
			ctx.fillStyle = P.oak;
			ctx.fillRect(cx - 2, cy - 14, 4, 16);
			ctx.fillStyle = P.copper;
			ctx.fillRect(cx - 7, cy - 16, 14, 6);
		}
	}

	function drawPerson(ctx, body, look, opts) {
		const options = opts || {};
		const bob = body.moving ? Math.sin((body.frame || 0) * Math.PI / 2) * 2.4 : Math.sin((options.time || 0) * 2.2) * 0.8;
		const x = body.x;
		const y = body.y + bob;
		ctx.save();
		ctx.translate(x, y);
		ctx.scale(2.05, 2.05);
		ctx.translate(-x, -y);
		const facing = body.facing || "down";
		const swing = body.moving ? ((body.frame || 0) % 2 === 0 ? 1 : -1) : 0;
		drawShadow(ctx, x, body.y);

		const spriteKey = options.useSprite ? playerSpriteKey(facing, body.moving, body.frame || 0) : "";
		if (options.useSprite && ready(spriteKey)) {
			ctx.save();
			ctx.translate(x, y);
			if (facing === "left") ctx.scale(-1, 1);
			ctx.drawImage(images[spriteKey], -18, -52, 36, 54);
			ctx.restore();
		} else {
			ctx.fillStyle = look.pants;
			ctx.fillRect(x - 8, y - 16, 6, 14 + swing * 2);
			ctx.fillRect(x + 2, y - 16, 6, 14 - swing * 2);
			ctx.fillStyle = look.shirt;
			roundRect(ctx, x - 11, y - 34, 22, 20, 5);
			ctx.fill();
			if (look.apron) {
				ctx.fillStyle = look.apron;
				ctx.fillRect(x - 8, y - 30, 16, 16);
			}
			ctx.fillStyle = look.shirt;
			ctx.fillRect(x - 15, y - 32 + swing * 3, 5, 14);
			ctx.fillRect(x + 10, y - 32 - swing * 3, 5, 14);
			ctx.fillStyle = look.skin;
			ctx.beginPath();
			ctx.arc(x, y - 42, 9, 0, Math.PI * 2);
			ctx.fill();
			ctx.fillStyle = look.hair;
			if (facing === "up") {
				ctx.beginPath();
				ctx.arc(x, y - 44, 9, 0, Math.PI * 2);
				ctx.fill();
			} else {
				ctx.beginPath();
				ctx.arc(x, y - 46, 9, Math.PI, 0);
				ctx.fill();
				if (facing !== "up") {
					ctx.fillStyle = P.ink;
					const eye = facing === "left" ? -3 : facing === "right" ? 3 : 0;
					ctx.fillRect(x - 4 + eye, y - 43, 2, 2);
					ctx.fillRect(x + 2 + eye, y - 43, 2, 2);
				}
			}
			drawHat(ctx, look, options.hat, facing, x, y - 42);
		}
		if (options.carry) drawCarry(ctx, options.carry, x, y, facing, 0);
		ctx.restore();
		if (options.label) {
			ctx.fillStyle = P.goldHot;
			ctx.font = "700 12px Outfit, sans-serif";
			ctx.fillText(options.label, x - 22, body.y - 78);
		}
	}

	function drawBrewer(ctx, state) {
		const look = D.brewerLook(state.brewer);
		drawPerson(ctx, state.player, look, {
			hat: state.brewer && state.brewer.hat,
			carry: state.player.carried,
			useSprite: false,
			time: state.time,
			label: state.brewer && state.brewer.label,
		});
	}

	function drawDestRing(ctx, dest, t) {
		if (!dest) return;
		const pulse = 10 + Math.sin(t * 8) * 2;
		ctx.strokeStyle = "rgba(242, 207, 126, 0.85)";
		ctx.lineWidth = 2;
		ctx.beginPath();
		ctx.ellipse(dest.x, dest.y, pulse, pulse * 0.45, 0, 0, Math.PI * 2);
		ctx.stroke();
	}

	function drawPrompt(ctx, state) {
		if (!state.near) return;
		const x = state.player.x;
		const y = state.player.y - 72;
		const text = state.near.prompt;
		ctx.font = "700 14px Outfit, sans-serif";
		const w = ctx.measureText(text).width + 16;
		ctx.fillStyle = "rgba(27, 51, 66, 0.92)";
		roundRect(ctx, x - w / 2, y - 16, w, 22, 8);
		ctx.fill();
		ctx.strokeStyle = P.gold;
		ctx.lineWidth = 2;
		ctx.stroke();
		ctx.fillStyle = P.goldHot;
		ctx.fillText(text, x - w / 2 + 8, y);
		ctx.strokeStyle = "rgba(242, 207, 126, 0.7)";
		ctx.beginPath();
		ctx.arc(state.near.x, state.near.y, 22 + Math.sin(state.time * 5) * 2, 0, Math.PI * 2);
		ctx.stroke();
	}

	function drawFloor(ctx, state, w, h) {
		epoxyFloor(ctx, w, h);
		if (ready("assets/walls/pub.png")) {
			ctx.drawImage(images["assets/walls/pub.png"], 0, 0, w, 86);
		} else {
			ctx.fillStyle = P.chalkboard;
			ctx.fillRect(0, 0, w, 54);
			ctx.fillStyle = P.cedar;
			ctx.fillRect(0, 54, w, 32);
		}
		lantern(ctx, 90, 70, state.time, 110);
		lantern(ctx, w - 120, 70, state.time + 1.2, 110);
		if (!sprite(ctx, "assets/stations/chalkboard.png", w - 210, 18, 0.55)) {
			ctx.fillStyle = P.chalkboard;
			roundRect(ctx, w - 200, 18, 150, 48, 4);
			ctx.fill();
		}
		copperVessel(ctx, 78, 128, 70, 92, state.brew.active ? 0.7 : 0.25, "Mash Tun");
		copperVessel(ctx, 158, 128, 70, 92, state.brew.step === "boil" || state.brew.step === "whirlpool" ? 0.85 : 0.2, "Kettle");
		if (state.brew.active) {
			steam(ctx, 112, 128, state.time);
			steam(ctx, 192, 128, state.time + 0.6);
		}
		sprite(ctx, "assets/stations/sack.png", 560, 210, 0.7);
		sprite(ctx, "assets/stations/scale.png", 600, 228, 0.85);
		sprite(ctx, "assets/stations/desk.png", 40, 250, 0.7);
		state.tanks.forEach((t) => steelTank(ctx, t, state.near && state.near.id === t.id));
		if (state.place.active) {
			ctx.save();
			ctx.translate(state.place.x + 24, state.place.y + 36);
			ctx.rotate((state.place.rotation * Math.PI) / 180);
			ctx.fillStyle = state.place.valid ? "rgba(76, 217, 89, 0.55)" : "rgba(230, 64, 56, 0.55)";
			ctx.fillRect(-24, -36, 48, 72);
			ctx.restore();
		}
		ctx.fillStyle = P.goldHot;
		ctx.font = "700 18px Zilla Slab, serif";
		ctx.fillText(state.breweryName + " · " + state.brewer.label, 48, 112);
		ctx.fillStyle = P.cream;
		ctx.font = "600 14px Outfit, sans-serif";
		ctx.fillText(state.brew.active ? ("Step " + state.brew.step + " · " + Math.floor(state.brew.elapsed) + "/269 min") : "2-vessel · 5 BBL copper brewhouse", 56, 318);
	}

	function drawTable(ctx, seat, selected, order) {
		if (seat.kind === "stool") {
			if (!sprite(ctx, "assets/stations/stool.png", seat.x - 16, seat.y - 10, 0.7)) {
				ctx.fillStyle = P.oak;
				ctx.beginPath();
				ctx.ellipse(seat.x, seat.y, 16, 10, 0, 0, Math.PI * 2);
				ctx.fill();
			}
		} else {
			ctx.fillStyle = P.oakDark;
			ctx.beginPath();
			ctx.ellipse(seat.x, seat.y + 8, 34, 16, 0, 0, Math.PI * 2);
			ctx.fill();
			ctx.fillStyle = P.oakLight;
			ctx.beginPath();
			ctx.ellipse(seat.x, seat.y, 32, 18, 0, 0, Math.PI * 2);
			ctx.fill();
			ctx.strokeStyle = P.copper;
			ctx.lineWidth = 2;
			ctx.stroke();
		}
		ctx.fillStyle = P.ink;
		ctx.font = "700 13px Outfit, sans-serif";
		ctx.fillText(seat.badge, seat.x - 10, seat.y + 4);
		if (selected) {
			ctx.strokeStyle = P.gold;
			ctx.lineWidth = 3;
			ctx.beginPath();
			ctx.arc(seat.x, seat.y + 10, 28 + Math.sin(Date.now() / 180) * 3, 0, Math.PI * 2);
			ctx.stroke();
		}
		if (order) {
			ctx.fillStyle = "rgba(27, 51, 66, 0.9)";
			roundRect(ctx, seat.x - 28, seat.y - 46, 56, 18, 6);
			ctx.fill();
			ctx.fillStyle = P.gold;
			ctx.font = "700 11px Outfit, sans-serif";
			ctx.fillText(order.beer, seat.x - 22, seat.y - 33);
		}
	}

	function drawNpc(ctx, npc, state) {
		if (npc.phase === "gone") return;
		const sitting = npc.phase === "sit" || npc.phase === "sip" || npc.phase === "celebrate";
		const body = {
			x: npc.x,
			y: sitting ? npc.y + 6 : npc.y,
			facing: npc.facing,
			moving: npc.moving,
			frame: npc.frame,
		};
		drawPerson(ctx, body, npc.look, { time: state.time, hat: "none" });
		if (sitting) {
			const sip = Math.sin(npc.sip * 3) * 2;
			ctx.fillStyle = P.amber;
			ctx.fillRect(npc.x + 10, npc.y - 22 + sip, 7, 10);
			ctx.fillStyle = P.foam;
			ctx.fillRect(npc.x + 10, npc.y - 24 + sip, 7, 3);
		}
		const order = state.orders.find((o) => o.id === npc.orderId);
		if (order && (npc.phase === "sit" || npc.phase === "sip" || npc.phase === "walk" || npc.phase === "enter")) {
			ctx.fillStyle = P.parchment;
			roundRect(ctx, npc.x - 16, npc.y - 68, 32, 16, 6);
			ctx.fill();
			ctx.fillStyle = P.ink;
			ctx.font = "700 11px Outfit, sans-serif";
			ctx.fillText(npc.badge, npc.x - 8, npc.y - 56);
			ctx.fillStyle = order.remain < 25 ? P.peach : P.hop;
			ctx.fillRect(npc.x - 16, npc.y - 50, 32 * (order.remain / 100), 3);
		}
		if (npc.hearts > 0) {
			ctx.fillStyle = P.peach;
			ctx.font = "700 16px Outfit, sans-serif";
			ctx.fillText("♥", npc.x - 6, npc.y - 70 - (1.6 - npc.hearts) * 10);
			ctx.fillStyle = P.gold;
			ctx.fillText("cheers", npc.x + 8, npc.y - 62);
		}
	}

	function drawTaproom(ctx, state, w, h) {
		oakPlanks(ctx, w, h);
		if (ready("assets/walls/pub.png")) ctx.drawImage(images["assets/walls/pub.png"], 0, 0, w, 92);
		else {
			ctx.fillStyle = P.chalkboard;
			ctx.fillRect(0, 0, w, 58);
			ctx.fillStyle = P.cedar;
			ctx.fillRect(0, 58, w, 28);
		}
		ctx.fillStyle = P.rug;
		roundRect(ctx, w * 0.28, h * 0.52, w * 0.44, 70, 8);
		ctx.fill();
		ctx.strokeStyle = P.rugGold;
		ctx.lineWidth = 3;
		ctx.stroke();
		sprite(ctx, "assets/stations/backbar.png", 210, 96, 0.7);
		sprite(ctx, "assets/stations/bar.png", 200, 148, 0.85);
		sprite(ctx, "assets/stations/faucet.png", 292, 138, 0.8);
		sprite(ctx, "assets/stations/tap_handle.png", 292, 116, 0.8);
		sprite(ctx, "assets/stations/faucet.png", 372, 138, 0.8);
		sprite(ctx, "assets/stations/tap_handle.png", 372, 116, 0.8);
		ctx.fillStyle = P.oakDark;
		roundRect(ctx, w * 0.5 - 34, h - 86, 68, 54, 6);
		ctx.fill();
		ctx.fillStyle = P.cedar;
		ctx.fillRect(w * 0.5 - 26, h - 78, 52, 46);
		ctx.fillStyle = P.gold;
		ctx.beginPath();
		ctx.arc(w * 0.5 + 16, h - 54, 3, 0, Math.PI * 2);
		ctx.fill();
		lantern(ctx, 70, 78, state.time, 120);
		lantern(ctx, w - 90, 78, state.time + 0.8, 120);
		lantern(ctx, w * 0.5, 86, state.time + 1.6, 100);
		ctx.fillStyle = P.goldHot;
		ctx.font = "700 22px Zilla Slab, serif";
		ctx.fillText("Taproom", 28, 128);
		D.TAPROOM_SEATS.forEach((seat) => {
			const order = state.orders.find((o) => o.badge === seat.badge);
			drawTable(ctx, seat, state.selectedOrder && order && state.selectedOrder === order.id, order);
		});
		state.cave.decor.forEach((item, i) => {
			ctx.fillStyle = P.copper;
			ctx.fillRect(80 + i * 90, 160, 70, 16);
			ctx.fillStyle = P.cream;
			ctx.font = "600 12px Outfit, sans-serif";
			ctx.fillText(item.label.split(" ")[0], 82 + i * 90, 174);
		});
		state.npcs.forEach((npc) => drawNpc(ctx, npc, state));
	}

	function drawForest(ctx, state, w, h) {
		ctx.fillStyle = P.pine;
		ctx.fillRect(0, 0, w, h);
		for (let i = 0; i < 18; i += 1) {
			const x = (i * 97) % w;
			const sway = Math.sin(state.time * 1.3 + i) * 6;
			ctx.fillStyle = i % 2 ? P.pineLight : "#2C5534";
			ctx.beginPath();
			ctx.moveTo(x + sway, 40);
			ctx.lineTo(x - 28 + sway, 130);
			ctx.lineTo(x + 28 + sway, 130);
			ctx.closePath();
			ctx.fill();
			ctx.fillStyle = P.oakDark;
			ctx.fillRect(x - 4 + sway, 128, 8, 22);
		}
		ctx.fillStyle = "#6B5A38";
		ctx.beginPath();
		ctx.moveTo(40, h - 80);
		ctx.quadraticCurveTo(w * 0.4, h * 0.5, w - 60, 90);
		ctx.lineWidth = 18;
		ctx.strokeStyle = "#8A7348";
		ctx.stroke();
		/* fireflies over the pine clearing */
		for (let i = 0; i < 22; i += 1) {
			const fx = (i * 73 + Math.sin(state.time + i) * 18) % w;
			const fy = 80 + ((i * 41) % (h - 120)) + Math.cos(state.time * 1.7 + i) * 8;
			ctx.fillStyle = "rgba(242, 207, 126, " + (0.35 + Math.sin(state.time * 4 + i) * 0.25) + ")";
			ctx.beginPath();
			ctx.arc(fx, fy, 2.2, 0, Math.PI * 2);
			ctx.fill();
		}
		state.forest.plants.forEach((p) => {
			ctx.fillStyle = p.cue ? P.hopGold : P.hop;
			ctx.beginPath();
			ctx.arc(p.x, p.y, p.cue ? 16 : 10, 0, Math.PI * 2);
			ctx.fill();
			if (p.cue) {
				ctx.strokeStyle = P.gold;
				ctx.stroke();
			}
			ctx.fillStyle = P.cream;
			ctx.fillText(p.name, p.x - 18, p.y + 28);
		});
		state.forest.springs.forEach((s) => {
			ctx.fillStyle = "#3E7A88";
			ctx.beginPath();
			ctx.ellipse(s.x, s.y, 20, 12, 0, 0, Math.PI * 2);
			ctx.fill();
			ctx.strokeStyle = "rgba(180, 230, 230, 0.7)";
			ctx.beginPath();
			ctx.ellipse(s.x, s.y, 10 + Math.sin(state.time * 3 + s.x) * 3, 6, 0, 0, Math.PI * 2);
			ctx.stroke();
			ctx.fillStyle = P.cream;
			ctx.fillText(s.name, s.x - 24, s.y + 28);
		});
		ctx.fillStyle = "rgba(242, 207, 126, 0.28)";
		state.forest.clearings.forEach((c) => {
			ctx.beginPath();
			ctx.arc(c.x, c.y, 26, 0, Math.PI * 2);
			ctx.fill();
			ctx.fillStyle = P.cream;
			ctx.fillText(c.name, c.x - 30, c.y + 4);
			ctx.fillStyle = "rgba(242, 207, 126, 0.28)";
		});
		if (state.forest.pump) {
			ctx.fillStyle = P.copper;
			ctx.fillRect(60, h - 120, 36, 36);
			ctx.fillStyle = P.oak;
			ctx.fillRect(74, h - 138, 8, 20);
			ctx.strokeStyle = "rgba(180, 230, 230, 0.65)";
			ctx.beginPath();
			ctx.arc(78, h - 96, 10 + Math.sin(state.time * 4) * 2, 0, Math.PI * 2);
			ctx.stroke();
			ctx.fillStyle = P.cream;
			ctx.fillText("Pump", 60, h - 128);
		}
	}

	function drawCave(ctx, state, w, h) {
		ctx.fillStyle = P.cave;
		ctx.fillRect(0, 0, w, h);
		ctx.fillStyle = P.limestone;
		for (let i = 0; i < 16; i += 1) {
			ctx.globalAlpha = 0.18;
			ctx.beginPath();
			ctx.ellipse((i * 80) % w, 40 + (i % 5) * 30, 50, 18, 0.2, 0, Math.PI * 2);
			ctx.fill();
		}
		ctx.globalAlpha = 1;
		ctx.fillStyle = P.moss;
		for (let i = 0; i < 10; i += 1) {
			ctx.beginPath();
			ctx.ellipse(30 + i * 90, 70 + (i % 3) * 18, 16, 8, 0, 0, Math.PI * 2);
			ctx.fill();
		}
		lantern(ctx, 70, 90, state.time, 100);
		lantern(ctx, w - 80, 120, state.time + 1.1, 90);
		ctx.save();
		ctx.translate(w / 2, h / 2);
		ctx.scale(state.cave.zoom, state.cave.zoom);
		ctx.translate(-w / 2, -h / 2);
		state.cave.pipes.forEach((p, idx) => {
			ctx.strokeStyle = D.PIPE_COLORS[p.role];
			ctx.lineWidth = 8;
			ctx.beginPath();
			ctx.moveTo(p.x1 + 80, p.y1 + 80);
			ctx.lineTo(p.x2 + 80, p.y2 + 80);
			ctx.stroke();
			const pulse = (state.time * 0.6 + idx * 0.2) % 1;
			const px = p.x1 + 80 + (p.x2 - p.x1) * pulse;
			const py = p.y1 + 80 + (p.y2 - p.y1) * pulse;
			ctx.fillStyle = P.goldHot;
			ctx.beginPath();
			ctx.arc(px, py, 5, 0, Math.PI * 2);
			ctx.fill();
		});
		state.tanks.forEach((t, i) => {
			steelTank(ctx, { kind: t.kind, x: 120 + i * 70, y: 300, fillLevel: t.fillLevel, currentBbl: t.currentBbl, stack: 0 }, false);
		});
		ctx.restore();
		ctx.fillStyle = P.cream;
		ctx.font = "700 16px Outfit, sans-serif";
		ctx.fillText("Yeast amber · Airflow cyan · CIP magenta · Transfer copper", 40, 70);
	}

	function drawYard(ctx, state, w, h) {
		ctx.fillStyle = "#4A6238";
		ctx.fillRect(0, 0, w, h);
		ctx.fillStyle = "#3A522C";
		for (let y = 0; y < h; y += 24) {
			for (let x = (y / 24) % 2 ? 12 : 0; x < w; x += 24) ctx.fillRect(x, y, 10, 10);
		}
		const originX = 80;
		const originY = 100;
		const cell = 48;
		state.site.building.forEach((c) => {
			ctx.fillStyle = P.oak;
			ctx.fillRect(originX + c[0] * cell, originY + c[1] * cell, cell - 4, cell - 4);
			ctx.strokeStyle = P.copper;
			ctx.strokeRect(originX + c[0] * cell, originY + c[1] * cell, cell - 4, cell - 4);
		});
		global.NLState.adjacentPlots(state).forEach((c) => {
			ctx.strokeStyle = P.gold;
			ctx.strokeRect(originX + c[0] * cell, originY + c[1] * cell, cell - 4, cell - 4);
		});
		ctx.fillStyle = P.cream;
		ctx.font = "700 16px Outfit, sans-serif";
		ctx.fillText("Outer ring · Prepare for Expansion", 80, 80);
		lantern(ctx, 60, 70, state.time, 80);
	}

	function drawHopTrellis(ctx, x, y, t) {
		ctx.strokeStyle = P.oak;
		ctx.lineWidth = 4;
		ctx.beginPath();
		ctx.moveTo(x, y + 80);
		ctx.lineTo(x, y);
		ctx.lineTo(x + 70, y);
		ctx.lineTo(x + 70, y + 80);
		ctx.stroke();
		for (let i = 0; i < 5; i += 1) {
			const sway = Math.sin(t * 1.6 + i) * 3;
			ctx.strokeStyle = P.hop;
			ctx.lineWidth = 2;
			ctx.beginPath();
			ctx.moveTo(x + 10 + i * 12, y);
			ctx.quadraticCurveTo(x + 10 + i * 12 + sway, y + 40, x + 12 + i * 12, y + 78);
			ctx.stroke();
			ctx.fillStyle = i % 2 ? P.hopGold : P.hop;
			ctx.beginPath();
			ctx.ellipse(x + 12 + i * 12 + sway, y + 36, 5, 8, 0.3, 0, Math.PI * 2);
			ctx.fill();
		}
	}

	function drawBreeding(ctx, state, w, h) {
		oakPlanks(ctx, w, h);
		ctx.fillStyle = "#3F6A32";
		ctx.fillRect(0, 0, w, 70);
		drawHopTrellis(ctx, 40, 80, state.time);
		drawHopTrellis(ctx, w - 160, 80, state.time + 1);
		ctx.fillStyle = P.board;
		roundRect(ctx, 60, 150, Math.min(520, w - 120), 150, 12);
		ctx.fill();
		ctx.strokeStyle = P.copper;
		ctx.lineWidth = 3;
		ctx.stroke();
		ctx.fillStyle = P.gold;
		ctx.font = "700 22px Zilla Slab, serif";
		ctx.fillText("Hop Breeding Bench · Dr. Aris Thorne", 80, 184);
		ctx.fillStyle = P.cream;
		ctx.font = "600 16px Outfit, sans-serif";
		ctx.fillText("Mother XX · " + state.breeding.mother.name, 80, 216);
		ctx.fillText("Father XY · " + state.breeding.father.name, 80, 244);
		if (state.breeding.child) {
			ctx.fillText("Child " + state.breeding.child.karyotype + " · X-Flavor " + state.breeding.child.xFlavor, 80, 272);
		}
		const inspect = Math.sin(state.thorne.anim * 2) * 3;
		drawPerson(ctx, {
			x: state.thorne.x,
			y: state.thorne.y + inspect,
			facing: "down",
			moving: false,
			frame: 0,
		}, { skin: "#E8C8A8", hair: "#D8D0C4", shirt: "#E8EEF0", apron: "#2F5F78", pants: "#3A3A40", hat: "#E8EEF0", accent: P.gold }, {
			time: state.time,
			hat: "none",
			label: "Dr. Aris Thorne",
		});
		lantern(ctx, 90, 90, state.time, 90);
	}

	function drawSpider(canvas, child) {
		if (!canvas) return;
		const ctx = canvas.getContext("2d");
		const w = canvas.width = canvas.clientWidth || 480;
		const h = canvas.height = 280;
		ctx.clearRect(0, 0, w, h);
		ctx.fillStyle = "#1C2A22";
		ctx.fillRect(0, 0, w, h);
		const axes = D.HOP_AXES;
		const cx = w / 2;
		const cy = h / 2 + 8;
		const r = 96;
		ctx.strokeStyle = "rgba(242,207,126,0.35)";
		for (let ring = 1; ring <= 4; ring += 1) {
			ctx.beginPath();
			axes.forEach((_, i) => {
				const a = -Math.PI / 2 + (i * Math.PI * 2) / axes.length;
				const x = cx + Math.cos(a) * r * (ring / 4);
				const y = cy + Math.sin(a) * r * (ring / 4);
				if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
			});
			ctx.closePath();
			ctx.stroke();
		}
		const values = child ? axes.map((axis) => child.axes[axis] || 0) : axes.map(() => 0);
		ctx.beginPath();
		values.forEach((v, i) => {
			const a = -Math.PI / 2 + (i * Math.PI * 2) / axes.length;
			const x = cx + Math.cos(a) * r * (v / 10);
			const y = cy + Math.sin(a) * r * (v / 10);
			if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
		});
		ctx.closePath();
		ctx.fillStyle = "rgba(242, 207, 126, 0.35)";
		ctx.fill();
		ctx.strokeStyle = P.gold;
		ctx.stroke();
		ctx.fillStyle = P.cream;
		ctx.font = "700 12px Outfit, sans-serif";
		axes.forEach((axis, i) => {
			const a = -Math.PI / 2 + (i * Math.PI * 2) / axes.length;
			ctx.fillText(axis === "aa" ? "AA%" : axis, cx + Math.cos(a) * (r + 16) - 16, cy + Math.sin(a) * (r + 16));
		});
	}

	function draw(canvas, state) {
		loadAssets();
		const view = resize(canvas);
		const ctx = view.ctx;
		if (global.NLState && global.NLState.setView) global.NLState.setView(state, view.w, view.h);
		if (state.area === "taproom") drawTaproom(ctx, state, view.w, view.h);
		else if (state.area === "forest") drawForest(ctx, state, view.w, view.h);
		else if (state.area === "cave") drawCave(ctx, state, view.w, view.h);
		else if (state.area === "yard") drawYard(ctx, state, view.w, view.h);
		else if (state.area === "breeding") drawBreeding(ctx, state, view.w, view.h);
		else drawFloor(ctx, state, view.w, view.h);
		if (state.screen === "play") {
			drawDestRing(ctx, state.player.dest, state.time);
			drawBrewer(ctx, state);
			drawPrompt(ctx, state);
		}
	}

	loadAssets();
	global.NLRender = { draw, drawSpider, resize, loadAssets };
}(window));
