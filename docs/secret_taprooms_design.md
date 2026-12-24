# Secret taprooms

A fun way to get people to taste your beer: the social media you walk to.

## Stage 1: secret (built)

- Four hidden clearings (`HiddenTaproomSpots`), near a trail but out of sight, with
  logs and stumps for seats. Walking in finds one, for good: it goes on your map.
- The first visit says what it could be: a perfect spot for a beer. It needs a solar
  powered fridge and a trash can. The OG had an old fridge: the first one just takes a
  little TLC ($120).
- No path needed: a path would lead people to it. Guests leave no track either.
- Fridges can be bought or made in the metal shop. One is a solar panel, battery, cooling coil, 2 steel sheets, 2 insulation and glass.
- Cans or bottles, no kegs, no ice. Carry beer out, fill the fridge, empty the jar, and
  take the empties back to the brewery to be recycled.
- Getting beer there: press E at a pallet of cases in the brewery. Once you've found a secret
  taproom a menu asks: move the case, or take it to the trail (2 cases of cans, or 1 of
  bottles; put them back at a pallet). They're in the player's arms, a note says what's packed,
  and the fridge takes them. The brewery computer (Trails tab) packs them too.
- The fridge shows your beer: cans in the label editor's can and lid colours, bottles with their
  label, cap and glass. It empties as people drink (`TaproomProps.draw_fridge`).
- Guests come while you are away (`TrailState.simulate_spot_day`, every night). The stop
  remembers what is in the fridge, how many drank, who found it empty, and which beers.
- Guests leave about $5 a beer. Every restock tells you the money, and how many of them
  now want to see the brewery; about 1 in 8 of those turns up at your taproom.
- The code word is "gone birding", from the bird stickers all over the OG's fridge. On the feed the feeder is the fridge, so posts also
  hint that it's empty or messy (`SocialLines.CODE_WORD`).
- The hype brewers (Thuban, Warwick, Jace, Sloane) live on Lauter. After 6
  posts from at least 4 people they notice. Talk to one and they may ask what "gone birding" is:
  tell the truth or shrug it off, in person only (`BirdingTalk`). It depends on who they are
  and how you stand. The right one becomes a closer friend. The wrong one posts it a day or
  two later: the ranger comes to look, a crowd takes beer, pays nothing and leaves a mess.
- Litter is what gives you away: the ranger reports a messy spot.

## Stage 2: legal (built)

The ranger writes the permit (`LegalTaproom`), one clearing at a time. The rest stay secret.

- He wants to see a trash can, 7 clean days in a row, and 60 guests who want to see the
  brewery. Then it's $500. It can't be undone.
- A legal spot is on the trail map: about half again as many guests, a track to it, and no
  more "gone birding". The ranger never hauls the fridge, but fines $150 for a mess.
- Build it up in any order, except that lights and taps need the power. Make each piece from
  what's in your inventory, or buy it:

| Piece | Materials | Or buy | What it does |
|---|---|---|---|
| Big solar panel | 3 small solar panels, 1 portable battery, 2 pipes | $600 | power; the fridge stays cold on grey days |
| Barrel tables | 8 planks, 4 iron hoops | $250 | +25% guests |
| Stone floor | 10 large stones, 10 gravel | $400 | +15% guests |
| Hipster string lights | 2 beams, 4 copper, 2 glass batches | $200 | +25% guests, glow at night |
| Tap bar | 8 planks, 4 iron hoops, 3 taps, 2 pipes | $900 | pours kegs, about $6 a pint |

- Kegs go out from the brewery computer (Trails tab), a real full keg from the floor. Sent
  today, on tap tomorrow, 2 at most.
- One of your staff runs it: anyone who isn't on a team, on their normal wage. They pour,
  pick up the empties and send the money home every night. The fridge still needs you.

Not built: kegs riding the delivery truck, a worker restocking the fridge.
