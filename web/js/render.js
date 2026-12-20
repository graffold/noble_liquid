/* Canvas renderer for the cozy brewery floor, taproom, forest, cave, and yard. */
(function (global) {
	"use strict";

	const D = global.NLData;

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
		return { ctx, w, h };
	}

	function woodFloor(ctx, w, h) {
		ctx.fillStyle = "#6b4330";
		ctx.fillRect(0, 0, w, h);
		ctx.fillStyle = "#8B5A3C";
		for (let y = 0; y < h; y += 28) {
			ctx.fillRect(0, y, w, 24);
			ctx.fillStyle = y % 56 === 0 ? "#7a4e34" : "#8B5A3C";
		}
	}

	function tankSprite(ctx, t, selected) {
		const fill = t.fillLevel;
		const x = t.x;
		const y = t.y - t.stack * 10;
		ctx.fillStyle = t.kind === "BBT" ? "#c9d4dc" : t.kind === "Filter" ? "#d7c4a3" : "#dfe7ea";
		roundRect(ctx, x, y, 52, 78, 10);
		ctx.fill();
		ctx.fillStyle = "#c9842a";
		ctx.fillRect(x + 8, y + 78 - 62 * fill, 36, 62 * fill);
		ctx.strokeStyle = selected ? "#F2CF7E" : "#22303A";
		ctx.lineWidth = selected ? 3 : 2;
		ctx.stroke();
		ctx.fillStyle = "#FBF5F0";
		ctx.font = "700 12px Outfit, sans-serif";
		ctx.fillText(t.kind, x + 8, y - 6);
		ctx.fillText((t.currentBbl || 0).toFixed(1) + " BBL", x + 4, y + 94);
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

	function drawFloor(ctx, state, w, h) {
		woodFloor(ctx, w, h);
		ctx.fillStyle = "#5E7A72";
		ctx.fillRect(40, 90, w - 80, h - 160);
		ctx.fillStyle = "#8B5A3C";
		roundRect(ctx, 70, 140, 120, 90, 8);
		ctx.fill();
		ctx.fillStyle = "#F2CF7E";
		ctx.font = "700 16px Outfit, sans-serif";
		ctx.fillText("Brewhouse", 86, 188);
		ctx.fillStyle = "#FBF5F0";
		ctx.font = "600 14px Outfit, sans-serif";
		ctx.fillText(state.brew.active ? ("Step " + state.brew.step + " · " + Math.floor(state.brew.elapsed) + "/269 min") : "2-vessel · 5 BBL", 78, 214);
		state.tanks.forEach((t) => tankSprite(ctx, t, false));
		if (state.place.active) {
			ctx.save();
			ctx.translate(state.place.x + 24, state.place.y + 36);
			ctx.rotate((state.place.rotation * Math.PI) / 180);
			ctx.fillStyle = state.place.valid ? "rgba(76, 217, 89, 0.55)" : "rgba(230, 64, 56, 0.55)";
			ctx.fillRect(-24, -36, 48, 72);
			ctx.restore();
		}
		ctx.fillStyle = "#FBF5F0";
		ctx.font = "700 18px Zilla Slab, serif";
		ctx.fillText(state.breweryName + " · " + state.brewer.label, 48, 70);
	}

	function drawTaproom(ctx, state, w, h) {
		ctx.fillStyle = "#3d2a22";
		ctx.fillRect(0, 0, w, h);
		ctx.fillStyle = "#8B5A3C";
		ctx.fillRect(40, 80, w - 80, 70);
		ctx.fillStyle = "#F2CF7E";
		ctx.font = "700 20px Zilla Slab, serif";
		ctx.fillText("Taproom", 56, 122);
		state.orders.forEach((order) => {
			const selected = state.selectedOrder === order.id;
			ctx.beginPath();
			ctx.arc(order.x, order.y, selected ? 28 : 22, 0, Math.PI * 2);
			ctx.fillStyle = "#d7b48a";
			ctx.fill();
			if (selected) {
				ctx.strokeStyle = "#F2CF7E";
				ctx.lineWidth = 4;
				ctx.beginPath();
				ctx.arc(order.x, order.y + 18, 26 + Math.sin(Date.now() / 180) * 3, 0, Math.PI * 2);
				ctx.stroke();
				ctx.fillStyle = "#F2CF7E";
				ctx.beginPath();
				ctx.moveTo(order.x, order.y - 48);
				ctx.lineTo(order.x - 10, order.y - 32);
				ctx.lineTo(order.x + 10, order.y - 32);
				ctx.closePath();
				ctx.fill();
			}
			ctx.fillStyle = "#22303A";
			ctx.font = "700 14px Outfit, sans-serif";
			ctx.fillText(order.badge, order.x - 10, order.y + 5);
		});
		state.cave.decor.forEach((item, i) => {
			ctx.fillStyle = "#b87333";
			ctx.fillRect(80 + i * 90, 160, 70, 16);
			ctx.fillStyle = "#FBF5F0";
			ctx.font = "600 12px Outfit, sans-serif";
			ctx.fillText(item.label.split(" ")[0], 82 + i * 90, 174);
		});
	}

	function drawForest(ctx, state, w, h) {
		ctx.fillStyle = "#1f3b2c";
		ctx.fillRect(0, 0, w, h);
		ctx.strokeStyle = "#c2b280";
		ctx.lineWidth = 10;
		ctx.beginPath();
		ctx.moveTo(40, h - 80);
		ctx.quadraticCurveTo(w * 0.4, h * 0.5, w - 60, 90);
		ctx.stroke();
		ctx.fillStyle = "#4f8a5c";
		state.forest.plants.forEach((p) => {
			ctx.beginPath();
			ctx.arc(p.x, p.y, p.cue ? 16 : 10, 0, Math.PI * 2);
			ctx.fill();
			if (p.cue) {
				ctx.strokeStyle = "#F2CF7E";
				ctx.stroke();
			}
			ctx.fillStyle = "#FBF5F0";
			ctx.fillText(p.name, p.x - 18, p.y + 28);
			ctx.fillStyle = "#4f8a5c";
		});
		ctx.fillStyle = "#7ec8e3";
		state.forest.springs.forEach((s) => {
			ctx.beginPath();
			ctx.arc(s.x, s.y, 14, 0, Math.PI * 2);
			ctx.fill();
			ctx.fillStyle = "#FBF5F0";
			ctx.fillText(s.name, s.x - 24, s.y + 28);
			ctx.fillStyle = "#7ec8e3";
		});
		ctx.fillStyle = "rgba(242, 207, 126, 0.35)";
		state.forest.clearings.forEach((c) => {
			ctx.beginPath();
			ctx.arc(c.x, c.y, 26, 0, Math.PI * 2);
			ctx.fill();
			ctx.fillStyle = "#FBF5F0";
			ctx.fillText(c.name, c.x - 30, c.y + 4);
			ctx.fillStyle = "rgba(242, 207, 126, 0.35)";
		});
		if (state.forest.pump) {
			ctx.fillStyle = "#8B5A3C";
			ctx.fillRect(60, h - 120, 36, 36);
			ctx.fillStyle = "#FBF5F0";
			ctx.fillText("Pump", 60, h - 128);
		}
	}

	function drawCave(ctx, state, w, h) {
		ctx.fillStyle = "#1a1614";
		ctx.fillRect(0, 0, w, h);
		ctx.save();
		ctx.translate(w / 2, h / 2);
		ctx.scale(state.cave.zoom, state.cave.zoom);
		ctx.translate(-w / 2, -h / 2);
		state.cave.pipes.forEach((p) => {
			ctx.strokeStyle = D.PIPE_COLORS[p.role];
			ctx.lineWidth = 8;
			ctx.beginPath();
			ctx.moveTo(p.x1 + 80, p.y1 + 80);
			ctx.lineTo(p.x2 + 80, p.y2 + 80);
			ctx.stroke();
		});
		state.tanks.forEach((t, i) => {
			ctx.fillStyle = "#cfd8dc";
			ctx.fillRect(120 + i * 70, 300, 40, 60);
		});
		ctx.restore();
		ctx.fillStyle = "#FBF5F0";
		ctx.font = "700 16px Outfit, sans-serif";
		ctx.fillText("Yeast amber · Airflow cyan · CIP magenta · Transfer copper", 40, 70);
	}

	function drawYard(ctx, state, w, h) {
		ctx.fillStyle = "#3f5a3a";
		ctx.fillRect(0, 0, w, h);
		const originX = 80;
		const originY = 100;
		const cell = 48;
		state.site.building.forEach((c) => {
			ctx.fillStyle = "#8B5A3C";
			ctx.fillRect(originX + c[0] * cell, originY + c[1] * cell, cell - 4, cell - 4);
		});
		global.NLState.adjacentPlots(state).forEach((c) => {
			ctx.strokeStyle = "#F2CF7E";
			ctx.strokeRect(originX + c[0] * cell, originY + c[1] * cell, cell - 4, cell - 4);
		});
		ctx.fillStyle = "#FBF5F0";
		ctx.font = "700 16px Outfit, sans-serif";
		ctx.fillText("Outer ring · Prepare for Expansion", 80, 80);
	}

	function drawBreeding(ctx, state, w, h) {
		woodFloor(ctx, w, h);
		ctx.fillStyle = "#2F5F78";
		roundRect(ctx, 60, 90, w - 120, 160, 12);
		ctx.fill();
		ctx.fillStyle = "#F2CF7E";
		ctx.font = "700 22px Zilla Slab, serif";
		ctx.fillText("Hop Breeding Bench · Dr. Aris Thorne", 80, 130);
		ctx.fillStyle = "#FBF5F0";
		ctx.font = "600 16px Outfit, sans-serif";
		ctx.fillText("Mother XX · " + state.breeding.mother.name, 80, 168);
		ctx.fillText("Father XY · " + state.breeding.father.name, 80, 196);
		if (state.breeding.child) {
			ctx.fillText("Child " + state.breeding.child.karyotype + " · X-Flavor " + state.breeding.child.xFlavor, 80, 224);
		}
	}

	function drawSpider(canvas, child) {
		if (!canvas) return;
		const ctx = canvas.getContext("2d");
		const w = canvas.width = canvas.clientWidth || 480;
		const h = canvas.height = 280;
		ctx.clearRect(0, 0, w, h);
		ctx.fillStyle = "#162833";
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
		ctx.strokeStyle = "#F2CF7E";
		ctx.stroke();
		ctx.fillStyle = "#FBF5F0";
		ctx.font = "700 12px Outfit, sans-serif";
		axes.forEach((axis, i) => {
			const a = -Math.PI / 2 + (i * Math.PI * 2) / axes.length;
			ctx.fillText(axis === "aa" ? "AA%" : axis, cx + Math.cos(a) * (r + 16) - 16, cy + Math.sin(a) * (r + 16));
		});
	}

	function draw(canvas, state) {
		const view = resize(canvas);
		const ctx = view.ctx;
		if (state.area === "taproom") drawTaproom(ctx, state, view.w, view.h);
		else if (state.area === "forest") drawForest(ctx, state, view.w, view.h);
		else if (state.area === "cave") drawCave(ctx, state, view.w, view.h);
		else if (state.area === "yard") drawYard(ctx, state, view.w, view.h);
		else if (state.area === "breeding") drawBreeding(ctx, state, view.w, view.h);
		else drawFloor(ctx, state, view.w, view.h);
	}

	global.NLRender = { draw, drawSpider, resize };
}(window));
