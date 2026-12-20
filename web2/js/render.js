/* Nearest-neighbor canvas renderer for the 2D pixel brewery. */
(function (global) {
	"use strict";

	const W = global.NL2World;
	const VIEW_W = 320;
	const VIEW_H = 240;

	function fillFor(kind, variant) {
		if (kind === "wood") return "tiles/wood_" + (variant % 4) + ".png";
		if (kind === "timber") return "tiles/timber_" + (variant % 4) + ".png";
		if (kind === "grass") return "tiles/grass_" + (variant % 4) + ".png";
		if (kind === "dirt") return "tiles/dirt_" + (variant % 4) + ".png";
		if (kind === "lime") return "tiles/lime_" + (variant % 4) + ".png";
		if (kind === "stone") return "tiles/stone_" + (variant % 4) + ".png";
		if (kind === "water") return "tiles/water_" + (variant % 4) + ".png";
		if (kind === "rug") return "tiles/rug_" + (variant % 4) + ".png";
		return "tiles/wood_0.png";
	}

	function tileSprite(ch, room, x, y) {
		if (ch === "#" ) return room.wall === "pinewall" ? "props/pine.png" : "tiles/" + room.wall + ".png";
		if (ch === "C") return "tiles/wall_cave.png";
		if (ch === "~") return fillFor("water", x + y);
		if (ch === "g") return fillFor("grass", x * 3 + y);
		if (ch === "d") return fillFor("dirt", x + y * 2);
		if (ch === "l") return fillFor("lime", x + y);
		if (ch === ",") return fillFor("timber", x + y);
		if (ch === "r") return fillFor("rug", x + y);
		if (ch === "c") return fillFor("grass", x + y + 1);
		if (room.floor === "grass") return fillFor("grass", x + y);
		if (room.floor === "lime") return fillFor("lime", x + y);
		if (room.floor === "timber") return fillFor("timber", x + y);
		return fillFor("wood", x + y);
	}

	function tankFillIndex(t) {
		if (!t) return 0;
		return Math.max(0, Math.min(4, Math.round(t.fillLevel * 4)));
	}

	function propSprite(prop, state, frame) {
		if (prop.kind === "mash") return "props/mash_" + (state.brew.active ? frame % 3 : 0) + ".png";
		if (prop.kind === "lantern") return "props/lantern_" + (frame % 4) + ".png";
		if (prop.kind === "fv") {
			const t = state.tanks.find((x) => x.kind === "FV");
			return "props/fv_" + tankFillIndex(t) + ".png";
		}
		if (prop.kind === "filter") {
			const t = state.tanks.find((x) => x.kind === "Filter");
			return "props/filter_" + tankFillIndex(t) + ".png";
		}
		if (prop.kind === "bbt") {
			const t = state.tanks.find((x) => x.kind === "BBT");
			return "props/bbt_" + tankFillIndex(t) + ".png";
		}
		if (prop.kind === "hop") return "props/hop_" + state.hops.hopStage + ".png";
		if (prop.kind === "bed") return state.hops.watered ? "props/bed_wet.png" : "props/bed.png";
		if (prop.kind === "door") return "props/door_timber.png";
		return "props/" + prop.kind + ".png";
	}

	function drawImage(ctx, images, rel, x, y) {
		const im = images[rel];
		if (!im) return;
		ctx.drawImage(im, Math.round(x), Math.round(y));
	}

	function drawRoom(ctx, images, room, state, frame) {
		for (let y = 0; y < W.ROWS; y += 1) {
			for (let x = 0; x < W.COLS; x += 1) {
				const ch = room.map[y][x];
				const rel = tileSprite(ch, room, x, y);
				if (ch === "#" && room.wall === "pinewall") {
					drawImage(ctx, images, fillFor("grass", x + y), x * 16, y * 16);
					drawImage(ctx, images, "props/pine.png", x * 16, y * 16 - 16);
				} else {
					drawImage(ctx, images, rel, x * 16, y * 16);
				}
				if (ch === "D" || ch === "E" || ch === "W" || ch === "N") {
					drawImage(ctx, images, "props/door_timber.png", x * 16, y * 16 - 8);
				}
			}
		}
		const drawables = [];
		(room.props || []).forEach((p) => drawables.push({ y: p.y + p.h, kind: "prop", ref: p }));
		(room.npcs || []).forEach((n) => drawables.push({ y: n.y + 24, kind: "npc", ref: n }));
		drawables.sort((a, b) => a.y - b.y);
		return drawables;
	}

	function drawActor(ctx, images, prefix, facing, walking, frame, x, y) {
		const idle = walking ? "walk" : "idle";
		const idx = walking ? frame % 4 : frame % 2;
		const rel = prefix + idle + "_" + facing + "_" + idx + ".png";
		drawImage(ctx, images, rel, x, y);
	}

	function drawSpider(canvas, child) {
		if (!canvas) return;
		const ctx = canvas.getContext("2d");
		ctx.imageSmoothingEnabled = false;
		const w = canvas.width;
		const h = canvas.height;
		ctx.fillStyle = "#162833";
		ctx.fillRect(0, 0, w, h);
		const axes = global.NL2Data.HOP_AXES;
		const cx = w / 2;
		const cy = h / 2 + 6;
		const r = 52;
		ctx.strokeStyle = "rgba(242,207,126,0.4)";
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
		ctx.strokeStyle = "#F2CF7E";
		ctx.stroke();
		ctx.fillStyle = "#FBF5F0";
		ctx.font = "10px sans-serif";
		axes.forEach((axis, i) => {
			const a = -Math.PI / 2 + (i * Math.PI * 2) / axes.length;
			ctx.fillText(axis === "aa" ? "AA%" : axis.slice(0, 6), cx + Math.cos(a) * (r + 12) - 12, cy + Math.sin(a) * (r + 12));
		});
	}

	function drawMap(canvas, state) {
		const ctx = canvas.getContext("2d");
		ctx.imageSmoothingEnabled = false;
		ctx.fillStyle = "#1f3b2c";
		ctx.fillRect(0, 0, canvas.width, canvas.height);
		ctx.fillStyle = "#c2b280";
		ctx.fillRect(74, 8, 12, 104);
		ctx.fillRect(16, 54, 128, 10);
		ctx.fillStyle = "#8B5A3C";
		ctx.fillRect(70, 28, 10, 10);
		ctx.fillStyle = "#7ec8e3";
		ctx.fillRect(28, 24, 8, 8);
		ctx.fillRect(124, 84, 8, 8);
		ctx.fillStyle = "rgba(242,207,126,0.7)";
		[[16, 92], [136, 16], [16, 16], [136, 92]].forEach((p, i) => {
			ctx.globalAlpha = state.forest.foundClearings.length > i ? 1 : 0.35;
			ctx.fillRect(p[0], p[1], 10, 10);
		});
		ctx.globalAlpha = 1;
	}

	global.NL2Render = {
		VIEW_W, VIEW_H, drawRoom, drawActor, drawImage, propSprite, drawSpider, drawMap,
	};
}(window));
