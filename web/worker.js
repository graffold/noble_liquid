// Serve the precompressed engine as-is. Without encodeBody manual, Cloudflare
// brotli-compresses the already compressed wasm and the browser unpacks it into
// bytes that are still compressed, so Godot never starts.
export default {
	async fetch(request, env) {
		const url = new URL(request.url);
		if (url.pathname !== "/index.wasm") {
			return env.ASSETS.fetch(request);
		}

		const asset = await env.ASSETS.fetch(request);
		const headers = new Headers(asset.headers);
		headers.set("Content-Type", "application/wasm");
		headers.set("Cache-Control", "public, max-age=60, must-revalidate, no-transform");
		headers.set("Vary", "Accept-Encoding");

		const acceptsBr = (request.headers.get("Accept-Encoding") || "").includes("br");
		if (!acceptsBr) {
			headers.delete("Content-Encoding");
			// Asset bytes are stored brotli-compressed. Clients that cannot
			// decode br still need a real wasm module, not compressed bytes.
			const decoded = asset.body.pipeThrough(new DecompressionStream("brotli"));
			return new Response(decoded, { status: asset.status, headers });
		}

		headers.set("Content-Encoding", "br");
		return new Response(asset.body, {
			status: asset.status,
			headers,
			encodeBody: "manual",
		});
	},
};
