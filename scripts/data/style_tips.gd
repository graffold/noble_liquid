# style_tips.gd — one brewing tip per beer style, and the skill it trains.
#
# Brewers hand these out at fests (FestDay tour question + kettle lesson). The
# tip follows the BEER, never the brewer: a pub that also makes IPAs must not
# tell you to dry hop a stout. Keep each one true for that style —
#   • whirlpool / dry hop talk is only for the hop-forward styles,
#   • dark beers are about malt, water and the mash.
# style_tips_test.gd checks both rules and that every style has a tip.
class_name StyleTips

const TIPS: Dictionary = {
	# ── Hop-forward ──────────────────────────────────────────────────────────
	"American Pale Ale": ["Keep the malt simple and the late hops bright. A small dry hop after the yeast is out is plenty.", "hop_utilization"],
	"American IPA": ["Dry finish, firm bitterness. Mash cool, put gypsum in the water, and dry hop once the yeast is out.", "hop_utilization"],
	"Double IPA": ["Keep the crystal malt low and the finish dry, or all those hops just taste like syrup. Gypsum helps.", "hop_utilization"],
	"Wet-Hopped IPA": ["Pick in the morning, brew the same day. Fresh cones are mostly water, so you need far more of them by weight.", "hop_utilization"],
	"New England IPA": ["Cool the whirlpool below 180°F before the big hops go in, then dry hop while the yeast is still working. Calcium chloride keeps it soft.", "hop_utilization"],
	"Milkshake IPA": ["Lactose and oats for the body, low bitterness, then a big dry hop. Calcium chloride makes it rounder still.", "hop_utilization"],
	"English IPA": ["Earthy English hops over a biscuity malt. A light dry hop of Goldings, not a bucket of citrus.", "hop_utilization"],

	# ── English bitters + pale (malt and hops in balance, hard water) ─────────
	"English Pale Ale": ["Good Maris Otter and a bit of gypsum. The water does half the work on a beer like this.", "mash_chemistry"],
	"Ordinary Bitter": ["Small beer, so everything shows. Gypsum for a crisp bitter edge, and keep the carbonation low.", "mash_chemistry"],
	"Best Bitter": ["Balance. Biscuit malt on one side, Goldings in the boil on the other, gypsum in the water to sharpen it.", "mash_chemistry"],
	"ESB": ["More malt than a bitter, and enough boil hops to hold it up. Gypsum keeps the finish from going sweet.", "mash_chemistry"],

	# ── Dark: malt, water and the mash ───────────────────────────────────────
	"Dry Irish Stout": ["It's all malt and water. Roasted barley makes the mash sour, so use hard water or a little sodium bicarbonate to bring the pH back up. Bittering hops at the start of the boil, and that's it for hops.", "mash_chemistry"],
	"American Stout": ["Roast first. Dark malt pulls the mash pH down, so bring it back with hard water or sodium bicarbonate and it's coffee, not ashtray. Get the bitterness from the start of the boil.", "mash_chemistry"],
	"Oatmeal Stout": ["Oats for the silk, and mash warm to keep the body. Go easy on the roast and watch your mash pH.", "mash_chemistry"],
	"Pastry Stout": ["Mash hot and thick so the sweetness stays. One charge of bittering hops to balance it. The rest is malt.", "mash_chemistry"],
	"Barrel-Aged Stout": ["Brew it bigger and sweeter than you'd drink it. The barrel dries it out. Then leave it alone for months.", "mash_chemistry"],
	"American Porter": ["Chocolate malt over roasted barley. Hard water keeps the roast smooth. You want cocoa, not char.", "mash_chemistry"],
	"English Porter": ["Brown bread and cocoa. Soft roast, English yeast, hard water. Don't let any one malt shout.", "mash_chemistry"],
	"American Brown Ale": ["Toast and caramel first, a little chocolate malt for colour. If it tastes like a stout, you went too far.", "mash_chemistry"],
	"Irish Red Ale": ["The red comes from a tiny pinch of roasted barley, about one percent. Toffee in the middle, dry at the end, Goldings in the boil.", "mash_chemistry"],
	"American Amber Ale": ["Caramel malt is the star, but stop before it's sticky. Rounder water with some chloride suits it.", "mash_chemistry"],

	# ── Big + strong ─────────────────────────────────────────────────────────
	"American Barleywine": ["Pitch a lot of healthy yeast. Underpitch a beer this big and you'll taste every shortcut. Then give it time.", "yeast_handling"],
	"English Barleywine": ["Long boil, best malt you can buy, plenty of yeast. It's a malt beer, so let the hops stay quiet.", "yeast_handling"],
	"Old Ale": ["Rich malt and patience. A bit of age is the flavour, so brew it well before you need it.", "fermentation"],
	"Winter Warmer": ["Dark fruit from the crystal malt, and a light hand with spice. You can always add more, you can't take it out.", "mash_chemistry"],
	"Pumpkin Ale": ["People taste the spice, not the pumpkin. Add it late and light. Too much clove and it's a candle.", "palate"],

	# ── Lagers + crisp ales ──────────────────────────────────────────────────
	"American Light Lager": ["Nowhere to hide. Rice to lighten it, clean yeast, cold and slow.", "fermentation"],
	"American Lager": ["A little corn, a clean pitch and a long cold rest. Clean takes time, not tricks.", "fermentation"],
	"Cream Ale": ["Ale yeast at the cool end, corn in the mash, then chill it like a lager.", "fermentation"],
	"Blonde Ale": ["Keep it simple. Fresh pale malt, gentle bitterness, clean yeast. Any flaw will show.", "fermentation"],
	"Kölsch": ["Ale yeast, kept cool, then lagered cold. The fruit should be a whisper.", "fermentation"],
	"Helles Lager": ["Soft water and very good pilsner malt. Just enough hops in the boil to stop it being sweet.", "fermentation"],
	"Pilsner (German)": ["Mash cool so it finishes dry. Soft water, noble hops in the boil, and a proper diacetyl rest before you chill it.", "fermentation"],
	"Czech Pale Lager": ["Very soft water and Saaz in the boil. That's how you get a lot of bitterness that never feels harsh.", "fermentation"],
	"Czech Amber Lager": ["Vienna and Munich malt for the bread crust, Saaz in the boil to balance. Rounder water suits it.", "mash_chemistry"],
	"Irish Amber Lager": ["Lager yeast, a little caramel malt, and patience. Let it finish clean and dry so you want another.", "fermentation"],
	"Czech Dark Lager": ["Colour without the burn. Lean on Munich, keep the black malt tiny, and give it hard water.", "mash_chemistry"],
	"Märzen": ["Toasty Vienna malt and a clean, dry finish. Brew it early and let the cold do the polishing.", "fermentation"],

	# ── Wheat ────────────────────────────────────────────────────────────────
	"Hefeweizen": ["The yeast makes the banana and the clove. Warmer for banana, cooler for clove. Leave it cloudy.", "fermentation"],
	"American Wheat": ["Half wheat, clean yeast, light hand on the hops. Run the lauter slow, because wheat has no husk to help you.", "lautering"],
	"Belgian Witbier": ["Coriander and orange peel in the last minutes of the boil, never the start. Leave the haze in.", "fermentation"],

	# ── Belgian + farmhouse ──────────────────────────────────────────────────
	"Saison": ["Let the yeast run warm. Saison wants to sweat, and it should finish bone dry.", "fermentation"],
	"Belgian Dubbel": ["The dark fruit comes from the yeast and the Special B. Start cool, let it warm up on its own.", "fermentation"],
	"Belgian Tripel": ["Pale, strong and dry. Pitch plenty of yeast, start cool and let the heat climb, or it tastes like solvent.", "fermentation"],
	"Belgian Dark Strong": ["Big pitch, slow warm-up, then a long rest. It should drink lighter than it is.", "yeast_handling"],

	# ── Sour ─────────────────────────────────────────────────────────────────
	"American Sour (Kettle Sour)": ["Sour it in the kettle, then boil to stop it. Keep the hops tiny, because hops slow the souring down.", "sanitation"],
	"Berliner Weisse": ["Small, sharp and fizzy. Hardly any hops, or the souring bugs won't work.", "sanitation"],
	"Gose": ["Salt and coriander should be a question, not an answer. Taste as you add.", "palate"],
	"Fruited Sour": ["Get the sour right first, then add the fruit. Fruit won't fix a dull base.", "palate"],
	"Barrel-Aged Sour": ["Patience, and separate hoses. Keep the wild stuff off your clean gear.", "wild_fermentation"],
}

const GENERIC: Array = ["Clean tanks, healthy yeast and time. Get those right and the recipe looks after itself.", "fermentation"]

## [tip, skill] for a style.
static func for_style(style: String) -> Array:
	return TIPS.get(style, GENERIC)

## The tip as a brewer says it, naming the beer: "For a Gose? Salt and …"
static func line(style: String) -> String:
	if not TIPS.has(style):
		return "\"%s\"" % str(GENERIC[0])
	return "\"%s? %s\"" % [style, str(TIPS[style][0])]
