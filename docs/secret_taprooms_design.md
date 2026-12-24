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

## Stage 2: legal (not built)

Once it is legal the player can expand a clearing, piece by piece:

- taps (kegs allowed, on the delivery manifest)
- tables
- hipster string lights
- stone floors
- bigger solar panels (the taps and lights need the power)
- a worker to run it

Open questions: how it becomes legal (permit, reputation, the ranger?), and whether
every clearing can go legal or the player picks which stay secret.
