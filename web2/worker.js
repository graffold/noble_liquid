// Static pixel-sprite edition for noble2.graffold.com.
export default {
	async fetch(request, env) {
		const asset = await env.ASSETS.fetch(request);
		const headers = new Headers(asset.headers);
		headers.set("Cache-Control", "public, max-age=60, must-revalidate");
		return new Response(asset.body, {
			status: asset.status,
			statusText: asset.statusText,
			headers,
		});
	},
};
