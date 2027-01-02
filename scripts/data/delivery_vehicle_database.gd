# delivery_vehicle_database.gd
# ─────────────────────────────────────────────────────────────────────────────
# The delivery fleet. Each vehicle turns "where's the weight" into a different
# driving personality, via three levers:
#   * drivetrain  (RWD / FWD / AWD)  — which wheels get the power
#   * pallet_mount (rear_bed / front_trunk / trailer) — where the load sits
#   * pallet_slots — how many pallets it can carry (Sky-Wagon = 2, rest = 1); capacity is PER pallet
# plus base weight / power / capacity and a few feel traits. The pallet's own
# packed center-of-mass (from DeliveryLoad) layers on top of all this.
#
# NAMES ARE PARODY — inspired by real cars, deliberately NOT copies.
#
# Upgrades: players raise power / steering / brakes per owned vehicle. Tiers +
# per-level multipliers live here so the combiner (delivery_vehicle.gd) and any
# shop UI read the same source.
# ─────────────────────────────────────────────────────────────────────────────
class_name DeliveryVehicleDatabase

# ── Upgrade tuning (shared) ──────────────────────────────────────────────────
const MAX_UPGRADE              : int   = 3
const POWER_PER_LEVEL          : float = 0.15   # +15% power per level
const BRAKE_PER_LEVEL          : float = 0.12   # -12% stopping distance per level
const STEER_GRIP_PER_LEVEL     : float = 0.08   # +8% cornering grip per level
const STEER_RESPONSE_PER_LEVEL : float = 0.12   # +12% steer response per level

# What the player buys, per car (CarSelectScreen → Upgrades; owned levels: DeliveryRoutes.car_upgrades).
# "motor" raises power; "handling" raises steering AND brakes.
const UPGRADES                 : Dictionary = { "motor": "Motor", "handling": "Handling" }
const UPGRADE_NAMES            : Array = ["Stock", "Street", "Sport", "Race"]     # level 0..MAX_UPGRADE
const UPGRADE_COST             : Array = [500.0, 1200.0, 2500.0]                  # $ to reach level 1, 2, 3

class VehicleType:
	var display_name  : String  = ""
	var inspired_by   : String  = ""
	var blurb         : String  = ""             # one friendly line for the car picker
	var drivetrain    : String  = "RWD"          # "RWD" | "FWD" | "AWD"
	var pallet_mount  : String  = "rear_bed"     # "rear_bed" | "front_trunk" | "trailer"
	var pallet_slots  : int     = 1
	var empty_weight  : float   = 3000.0         # lbs, no pallet
	var base_power    : float   = 200.0          # hp
	var capacity      : float   = 2000.0         # lbs of load it shrugs off (per pallet)
	var base_top_speed: float   = 95.0           # MPH (converted to m/s in final_handling)
	var body_size     : Vector2 = Vector2(90, 165)  # px (legacy 2D only)

	# Real-world-ish dimensions (metres), from the reference cars. The 3D van
	# builds its mesh/collider/wheels from these, so cars differ in size.
	var length_m      : float = 4.5
	var width_m       : float = 1.8
	var height_m      : float = 1.45
	var wheelbase_m   : float = 2.7
	var ride_height_m : float = 0.15   # ground clearance; taller = more roll, less grip

	# Optional imported 3D model (glTF/GLB from Claude Design). When present, it is
	# mounted on the suspension body instead of the procedural boxes. Auto-scaled to
	# length_m; `mesh_yaw_deg` spins it to face forward (-Z) if it exports the other way.
	var mesh_path     : String = ""
	var mesh_yaw_deg  : float  = 0.0
	# Where the pallet FLOOR sits, in world metres above the ground. 0 = auto
	# (the old body_h*0.55 guess). Set it to line the game's pallet up with an
	# imported model's actual bed/bay.
	var bed_height_m  : float  = 0.0
	# Optional VISUAL-only override for where the pallet/cargo sits front<->back on the
	# bed, in body-space metres (+ = toward the tail). 0 = use the mount_offset formula.
	var pallet_view_z : float  = 0.0
	# Multi-pallet cars: where EACH pallet sits (same units as pallet_view_z) when the player actually loads that
	# many. One pallet still uses pallet_view_z; with 2 loaded, slot 0 slides forward and slot 1 goes in behind it.
	var pallet_view_zs     : Array = []
	# ...and the matching weight positions (-1 nose .. +1 tail) for handling, per slot (else mount_offset for all).
	var slot_mount_offsets : Array = []
	# Fallback tint when an imported mesh has no colours/materials of its own.
	var body_color    : Color  = Color(0.55, 0.58, 0.62)
	# Model was authored in the Blender toon style (cel paint + ink outline hulls):
	# render it with toon materials instead of the default PBR conversion.
	var toon_shading  : bool   = false
	# With toon_shading: "" = cel-banded toon paint; "satin" = REAL satin paint (smooth shading, soft clear coat),
	# see-through tinted glass and softened window streaks — the ink outlines stay.
	var paint_finish  : String = ""   # "" toon | "satin" | "gloss" | "glass" (toon paint + real see-through windows)

	# What the player can repaint: [slot, what we call it, the model's material].
	# "wheel…" slots only colour that material on the wheels. Colours: DeliveryRoutes.car_paint.
	var paint_slots   : Array  = []

	# Feel traits ------------------------------------------------------------
	var engine_bias   : float = -0.25   # longitudinal engine weight: -1 nose .. +1 tail
	var mount_offset  : float =  0.6     # where a pallet sits: -1 nose .. +1 tail (trailer >1)
	var roll_stiffness: float =  1.0     # higher = resists tipping from a tall load
	var traction_bias : float =  1.0     # load's effect on grip: +helps  0 neutral  -hurts
	var sway          : float =  0.0     # trailer pendulum (0 = none)

	# Engine (dash gauge only — CarGauge simulates a gearbox from speed) ---------
	var redline_rpm   : float  = 6500.0
	var gears         : int    = 5
	var induction     : String = ""      # "" = naturally aspirated | "turbo" (lags, spools) | "blower" (instant)
	var max_boost_psi : float  = 0.0


## What a car costs at the garage (DeliveryRoutes.buy_car). You start with STARTER.
const STARTER := "Velvet Bubble"
const PRICES := { "Velvet Bubble": 5000.0, "SLIV": 4200.0, "Co-op": 4800.0, "All Purpose": 5600.0, "Zeta-GRM": 6200.0,
	"Tsunami Turbo": 7800.0, "Gale Force-AWD": 9500.0, "Mid-Knight Hauler": 10500.0, "Grand Outlaw": 11500.0,
	"Scoobaru STu": 12500.0, "Sky-Wagon": 16000.0, "GRC-GETTR": 18500.0, "Vector Aero": 24000.0 }

static func price_of(car: String) -> float:
	return PRICES.get(car, 8000.0)

static var _types : Array = []

static func _v(name: String, inspo: String) -> VehicleType:
	var v = VehicleType.new()
	v.display_name = name
	v.inspired_by  = inspo
	_types.append(v)
	return v

static func _build() -> void:
	_types = []
	var v : VehicleType

	# 1 ── Velvet Bubble — balanced RWD classic, load over drive axle. '57 Bel Air bubble-top
	#      hardtop chopped into a ute (remake of the old "Chevalier '55 Camino"; that name still
	#      resolves via find() so older saves keep working)
	v = _v("Velvet Bubble", "'57 Bel Air hardtop ute")
	v.blurb = "Smooth, comfy and easy to love. A great first delivery car, with a gentle lean."
	v.drivetrain = "RWD"; v.pallet_mount = "rear_bed"; v.pallet_slots = 1
	v.redline_rpm = 5500.0; v.gears = 4; v.induction = ""                         # small-block V8, NA
	v.empty_weight = 3400.0; v.base_power = 220.0; v.capacity = 2200.0
	v.base_top_speed = 115.0; v.body_size = Vector2(90, 165)   # tops ~115 mph on long straights
	# model is 5.644 m bumper-to-bumper (bumperettes pushed out past the bubble nose) → length_m = that so it imports at scale 1.0
	v.length_m = 5.644; v.width_m = 1.95; v.height_m = 1.58; v.wheelbase_m = 3.0; v.ride_height_m = 0.26
	v.engine_bias = -0.30; v.mount_offset = 0.65; v.roll_stiffness = 1.0
	v.traction_bias = 1.0;  v.sway = 0.0
	v.mesh_path = "res://assets/vehicles/velvet_bubble.glb"   # art work/cars 3d/chevalier57.blend, scene "BEL"
	v.paint_slots = [["body", "Body", "bel_paint_teal"], ["body2", "Roof", "bel_roof_black"], ["wheel", "Wheels", "bel_chrome"], ["wheel2", "Wheel centres", "bel_gold"]]
	v.mesh_yaw_deg = 90.0   # Blender nose = +X → forward (-Z)
	v.body_color = Color(0.05, 0.55, 0.52)   # teal — fallback only (GLB carries its own)
	v.pallet_view_z = 1.65  # pallet centre sits 1.65 m behind the model origin (Blender x -1.65)
	v.bed_height_m  = 0.62  # wood bed floor (Blender z 0.62)
	v.toon_shading = true
	v.paint_finish = "satin"   # satin teal + see-through glass; roof/humps stay toon black w/ white outlines (export_bel.py from chevalier57_satin.blend)

	# 2 ── Gale Force-AWD (was "Corvale Rampside") — '85 Sport-quattro-style boxy coupe: trunk lid + rear roof gone,
	#      pillars/quarter glass kept, roll cage, pallet on the rear floor (just fits, split cabinet doors at the back),
	#      box flares, Sport-quattro slatted grille + hood slots, deep aggressive front bumper. AWD: the load over
	#      the rear axle plants all four wheels; nose-heavy engine out front.
	v = _v("Gale Force-AWD", "'85 Sport quattro coupe ute")
	v.blurb = "A boxy little rally car. Grips hard with all four wheels, packs a snug pallet."
	v.drivetrain = "AWD"; v.pallet_mount = "rear_bed"; v.pallet_slots = 1
	v.redline_rpm = 7000.0; v.gears = 5; v.induction = "turbo"; v.max_boost_psi = 20.0   # turbo 5-pot
	v.empty_weight = 2900.0; v.base_power = 290.0; v.capacity = 1600.0
	v.base_top_speed = 122.0; v.body_size = Vector2(86, 145)
	# CHOP TOP (roof 1.24) + front pulled in 10 cm: model is 4.387 m canards → rear bumper (tail +10 cm for keg overhang) → length_m = that (scale 1.0)
	v.length_m = 4.387; v.width_m = 1.84; v.height_m = 1.27; v.wheelbase_m = 2.52; v.ride_height_m = 0.14
	v.engine_bias = -0.45; v.mount_offset = 0.60; v.roll_stiffness = 1.05
	v.traction_bias = 0.8;  v.sway = 0.0
	v.mesh_path = "res://assets/vehicles/gale_force_awd.glb"   # art work/cars 3d/quattro_satin.blend, scene "QUATTRO" (export_quattro.py)
	v.paint_slots = [["body", "Body", "qtr_paint_red"], ["wheel", "Wheels", "qtr_wheel_silver"]]
	v.mesh_yaw_deg = 90.0    # Blender nose = +X → forward (-Z)
	v.bed_height_m = 0.40    # rear load floor (Blender z 0.40)
	v.pallet_view_z = 1.26   # pallet centre 1.26 m behind the origin; ~16 cm left behind it so overhanging kegs clear the doors
	v.body_color = Color(0.72, 0.03, 0.03)   # red — fallback only (GLB carries its own)
	v.toon_shading = true
	v.paint_finish = "satin"   # satin red + see-through glass + see-through tail-lamp covers over glowing bulb cells

	# 3 ── Sky-Wagon (replaced Suvaru BD-9 "Boost Caboose") — a boxy '80s Swedish 240-style wagon wearing a F&F R34
	#      GT-R "copycat" face: raked grille + almond lamps under clear covers, wrap-around bumper, carbon hood, bolt-on
	#      overfenders + skirts + diffuser, a hood-fed snorkel over the windshield, Nismo-style halo tails, black buckets
	#      with lime harnesses. Roof gone behind the front seats + tailgate off: the pallet sits on the long flat
	#      wagon floor with lots of room around it. AWD like the car it's copying; long wheelbase = calm and planted.
	v = _v("Sky-Wagon", "240 wagon w/ an R34 GT-R face")
	v.blurb = "The big family wagon with a wild face. Room for TWO pallets and calm on the road."
	v.drivetrain = "AWD"; v.pallet_mount = "rear_bed"; v.pallet_slots = 2   # TWO pallets (flat load-in, long wagon floor)
	v.redline_rpm = 7500.0; v.gears = 5; v.induction = "turbo"; v.max_boost_psi = 18.0   # GT-R-faced, twin-turbo six
	v.empty_weight = 3300.0; v.base_power = 280.0; v.capacity = 2000.0      # per pallet → max load 4000 lb with both
	v.base_top_speed = 120.0; v.body_size = Vector2(90, 165)
	# model is 5.096 m splitter → rear diffuser (outline hulls included) → length_m = that so it imports at scale 1.0
	v.length_m = 5.096; v.width_m = 2.00; v.height_m = 1.70; v.wheelbase_m = 2.64; v.ride_height_m = 0.13
	v.engine_bias = -0.35; v.mount_offset = 0.60; v.roll_stiffness = 1.0
	v.traction_bias = 0.8;  v.sway = 0.0
	v.mesh_path = "res://assets/vehicles/sky_wagon.glb"   # art work/cars 3d/volvo_satin.blend, scene "VOLVO" (export_volvo.py)
	v.paint_slots = [["body", "Body", "vlv_paint_silver"], ["body2", "Side graphics", "vlv_vinyl_blue"], ["wheel", "Wheels", "vlv_wheel_lime"]]
	v.mesh_yaw_deg = 90.0    # Blender nose = +X → forward (-Z)
	v.bed_height_m = 0.46    # flat wagon load floor (Blender z 0.46)
	v.pallet_view_z = 1.45   # ONE pallet: centre 1.45 m behind the origin (Blender x -1.45): ~40 cm clear to the hoop and the sill
	# TWO pallets: #1 slides forward to the roll-bar (Blender x -0.48..-1.70), #2 goes in behind it and hangs ~0.27 m
	# out past the bumper (-1.70..-2.92, ~78% still supported by the floor + the flat bumper notch)
	v.pallet_view_zs = [1.09, 2.31]
	v.slot_mount_offsets = [0.45, 0.95]   # front pallet ~mid-car, rear pallet out over/past the rear axle
	v.body_color = Color(0.62, 0.64, 0.67)   # silver — fallback only (GLB carries its own)
	v.toon_shading = true
	v.paint_finish = "gloss"   # SHINY metallic silver (clearcoat) + see-through glass + clear lamp covers

	# 4 ── Grand Outlaw (was "PT Kroozer Camino") — '70 Charger body + '67 GTO nose (V grille, stacked lamps in the
	#      fender tips), BLOWN big-block through the hood: pulleys/belt spin with the revs, the scoop's three red
	#      butterflies open on the gas (EngValve_*). Rear window + trunk gone, pallet slides in from the open back
	#      between the flying-buttress sails. Heavy, soft, lots of shove; the load over the rear axle helps it hook up.
	v = _v("Grand Outlaw", "'70 Charger x '67 GTO, blown")
	v.blurb = "Loud, heavy and full of shove. The load helps its back tires hook up."
	v.drivetrain = "RWD"; v.pallet_mount = "rear_bed"; v.pallet_slots = 1
	v.redline_rpm = 6000.0; v.gears = 4; v.induction = "blower"; v.max_boost_psi = 12.0  # chrome roots blower
	v.empty_weight = 3700.0; v.base_power = 330.0; v.capacity = 2000.0
	v.base_top_speed = 118.0; v.body_size = Vector2(92, 165)
	# LONG TAIL + launch stance (nose-up 1.2°): model is 5.479 m nose → rear chrome → length_m = that (scale 1.0)
	v.length_m = 5.479; v.width_m = 2.02; v.height_m = 1.44; v.wheelbase_m = 2.97; v.ride_height_m = 0.14
	v.engine_bias = -0.40; v.mount_offset = 0.60; v.roll_stiffness = 0.90
	v.traction_bias = 0.9;  v.sway = 0.0
	v.mesh_path = "res://assets/vehicles/grand_outlaw.glb"   # art work/cars 3d/charger_satin.blend, scene "CHARGER" (export_charger.py)
	v.paint_slots = [["body", "Body", "chg_paint_grey"], ["wheel", "Wheels", "chg_wheel_silver"]]
	v.mesh_yaw_deg = 90.0    # Blender nose = +X → forward (-Z)
	v.bed_height_m = 0.452   # load floor at the pallet (0.42 + the launch-stance lift there)
	v.pallet_view_z = 2.087  # pallet centre 2.087 m behind the origin: its FRONT edge sits dead over the rear axle
	v.body_color = Color(0.12, 0.125, 0.135)   # charcoal — fallback only (GLB carries its own)
	v.toon_shading = true
	v.paint_finish = "satin"   # soft charcoal satin + see-through glass

	# 5 ── All Purpose (was "Fjord F-6 Stubby Dually") — '90s Cherokee XJ-style turned 2-seat pickup, satin Army
	#      Green with black cladding/flares, cowl hood with a grooved bulge, prerunner tube bumper, ALL PURPOSE
	#      stamped tailgate; tall tyres, 4WD. Pallet rides in a real bed against the cab. First car with the
	#      real SATIN paint + see-through glass look (paint_finish).
	v = _v("All Purpose", "'90s XJ-style 2-seat pickup")
	v.blurb = "A stubby little pickup with a real bed. Goes anywhere, but leans with a tall load."
	v.drivetrain = "AWD"; v.pallet_mount = "rear_bed"; v.pallet_slots = 1
	v.redline_rpm = 5200.0; v.gears = 5; v.induction = ""                         # 4.0 straight six, NA
	v.empty_weight = 3200.0; v.base_power = 210.0; v.capacity = 1800.0
	v.base_top_speed = 98.0; v.body_size = Vector2(88, 140)
	# model is 4.296 m front bumper → tube bumper → length_m = that so it imports at scale 1.0
	v.length_m = 4.296; v.width_m = 1.89; v.height_m = 1.67; v.wheelbase_m = 2.70; v.ride_height_m = 0.20
	v.engine_bias = -0.35; v.mount_offset = 0.60; v.roll_stiffness = 0.80   # tall + lifted: leans with a high load
	v.traction_bias = 0.7;  v.sway = 0.0
	v.mesh_path = "res://assets/vehicles/all_purpose.glb"   # art work/cars 3d/jeep_satin_army.blend, scene "JEEP" (export_jeep.py)
	v.paint_slots = [["body", "Body", "jp_paint_green"], ["wheel", "Wheels", "jp_wheel_silver"]]
	v.mesh_yaw_deg = 90.0    # Blender nose = +X → forward (-Z)
	v.bed_height_m = 0.82    # bed floor (Blender z 0.82)
	v.pallet_view_z = 1.099  # pallet centre sits 1.099 m behind the model origin (Blender x -1.099), nose on the cab back
	v.body_color = Color(0.42, 0.48, 0.34)   # Army Green — fallback only (GLB carries its own)
	v.toon_shading = true
	v.paint_finish = "satin"

	# 6 ── Scoobaru STu — AWD widebody rally sedan chopped into a 2-seat ute; pallet
	#      rides in the open bed between chrome cage side-rails, under the spoiler
	v = _v("Scoobaru STu", "WRX STI ute (Blender import)")
	v.blurb = "Quick, planted and happy in the corners. Rally car up front, truck in the back."
	v.drivetrain = "AWD"; v.pallet_mount = "rear_bed"; v.pallet_slots = 1
	v.redline_rpm = 7000.0; v.gears = 6; v.induction = "turbo"; v.max_boost_psi = 18.0   # turbo boxer
	v.empty_weight = 3300.0; v.base_power = 280.0; v.capacity = 1800.0
	v.base_top_speed = 125.0; v.body_size = Vector2(88, 150)
	# model is 4.997 m nose-to-exhaust → length_m = that so it imports at scale 1.0
	v.length_m = 4.997; v.width_m = 1.90; v.height_m = 1.80; v.wheelbase_m = 2.62; v.ride_height_m = 0.14
	v.engine_bias = -0.30; v.mount_offset = 0.95; v.roll_stiffness = 1.10
	v.traction_bias = 0.6;  v.sway = 0.0
	v.mesh_path = "res://assets/vehicles/scoobaru_stu.glb"   # art work/cars 3d/wrx.blend, scene "WRX"
	v.paint_slots = [["body", "Body", "wrx_paint_blue"], ["wheel", "Wheels", "wrx_rim_gold"]]
	v.mesh_yaw_deg = 90.0    # Blender nose = +X → forward (-Z)
	v.bed_height_m = 0.45    # bed floor (Blender z 0.45); full 1.23 m load tops out 4 cm under the spoiler
	v.pallet_view_z = 1.41   # pallet centre sits 1.41 m behind the model origin (Blender x -1.41)
	v.body_color = Color(0.05, 0.30, 0.85)   # WR blue — fallback only
	v.toon_shading = true
	v.paint_finish = "glass"   # keeps the cel-shaded toon paint, REAL see-through windows (export_wrx.py tucks the streaks behind the glass)

	# 7 ── Zeta-GRM (was "Golfo GTi-Ute") — Mk3 Golf GTI-style 5-door, opened up like the Scoobaru: roof + hatch
	#      gone behind the B-pillars, pallet on the rear floor poking out the top, roll cage, R34-style vented hood.
	#      HATCHBACK profile (Mk8-GTI reference): raked curved hatch pillars on the tail lights, big quarter glass, spoiler tips.
	#      FWD: the load sits over the REAR wheels, lifting weight off the driven fronts (comedy starter).
	v = _v("Zeta-GRM", "Mk3 Golf GTI hatch ute")
	v.blurb = "A cheerful hatchback. The beer sits over the back, so the front tires can spin."
	v.drivetrain = "FWD"; v.pallet_mount = "rear_bed"; v.pallet_slots = 1
	v.redline_rpm = 6500.0; v.gears = 5; v.induction = ""                         # 16v four, NA
	v.empty_weight = 3000.0; v.base_power = 200.0; v.capacity = 1500.0
	v.base_top_speed = 108.0; v.body_size = Vector2(86, 150)
	# model is 4.242 m lip → rear diffuser → length_m = that so it imports at scale 1.0
	v.length_m = 4.242; v.width_m = 1.82; v.height_m = 1.43; v.wheelbase_m = 2.47; v.ride_height_m = 0.14
	v.engine_bias = -0.45; v.mount_offset = 0.60; v.roll_stiffness = 1.0
	v.traction_bias = -1.0; v.sway = 0.0
	v.mesh_path = "res://assets/vehicles/zeta_grm.glb"   # art work/cars 3d/golf_gti_satin.blend, scene "GTI" (export_gti.py)
	v.paint_slots = [["body", "Body", "gti_paint_blue"], ["wheel", "Wheels", "gti_wheel_silver"]]
	v.mesh_yaw_deg = 90.0    # Blender nose = +X → forward (-Z)
	v.bed_height_m = 0.40    # rear load floor (Blender z 0.40)
	v.pallet_view_z = 1.10   # pallet centre sits 1.10 m behind the model origin (Blender x -1.10)
	v.body_color = Color(0.04, 0.12, 0.42)   # Jazz Blue — fallback only (GLB carries its own)
	v.toon_shading = true
	v.paint_finish = "satin"   # satin Jazz Blue + see-through glass


static func _build_rally_truck() -> void:
	# 8 ── Mid-Knight Hauler (was "Rally Truck") — '86 bullnose pickup, "2BZ" turbo six in the bed over the rear axle (RWD), pallet up front
	var v = _v("Mid-Knight Hauler", "'86 bullnose, rear turbo six")
	v.blurb = "Backwards on purpose: engine in the bed, pallet up front where you can see it."
	v.drivetrain = "RWD"; v.pallet_mount = "front_trunk"; v.pallet_slots = 1
	v.redline_rpm = 6000.0; v.gears = 5; v.induction = "turbo"; v.max_boost_psi = 22.0   # the turbo six in the bed
	v.empty_weight = 3000.0; v.base_power = 210.0; v.capacity = 1800.0
	v.base_top_speed = 100.0; v.body_size = Vector2(90, 165)
	# model is 5.495 m nose → tip of the 45°-leaning tailgate → length_m = that so it imports at scale 1.0
	v.length_m = 5.495; v.width_m = 1.95; v.height_m = 2.0; v.wheelbase_m = 3.1; v.ride_height_m = 0.30
	v.engine_bias = 0.55; v.mount_offset = -0.98; v.roll_stiffness = 0.95
	v.traction_bias = -0.30; v.sway = 0.0
	v.mesh_path = "res://assets/vehicles/mid_knight_hauler.glb"   # art work/cars 3d/f150_satin.blend, scene "F150" (export_f150.py)
	v.paint_slots = [["body", "Body", "f15_paint_red"], ["body2", "Lower body", "f15_paint_white"], ["wheel", "Wheels", "f15_wheel_white"]]
	v.mesh_yaw_deg = 90.0    # model nose faces +X → rotate to forward (-Z)
	v.bed_height_m = 0.62    # front cargo deck floor (Blender z 0.62)
	v.pallet_view_z = -1.60  # pallet centre sits 1.60 m AHEAD of the model origin (Blender x +1.60)
	v.body_color = Color(0.60, 0.03, 0.03)   # red — fallback only (GLB carries its own)
	v.toon_shading = true    # EngSpin_* pulleys + EngBelt_* belts animate with speed (DeliveryVan3D)
	v.paint_finish = "satin"   # satin red over black + see-through glass; chrome motor w/ heat-tinted Ti couplers


static func _build_vector_aero() -> void:
	# 9 ── Vector Aero — '97 NSX-style mid-engine wedge, screaming V6 behind the seats (RWD). The rear glass is
	#      gone: the pallet rides FLAT on the rear spoiler + two flat-topped buttresses, over the open engine.
	#      Quick and light, but the load sits high on the tail.
	var v = _v("Vector Aero", "'97 NSX mid-engine wedge")
	v.blurb = "The fastest of the bunch. The pallet rides up on the spoiler, so pack it low."
	v.drivetrain = "RWD"; v.pallet_mount = "rear_bed"; v.pallet_slots = 1
	v.redline_rpm = 8000.0; v.gears = 6; v.induction = ""                         # screaming V6, NA
	v.empty_weight = 2950.0; v.base_power = 290.0; v.capacity = 1600.0
	v.base_top_speed = 136.0; v.body_size = Vector2(82, 145)
	# model is 4.731 m lip → exhaust tips → length_m = that so it imports at scale 1.0
	v.length_m = 4.731; v.width_m = 1.89; v.height_m = 1.21; v.wheelbase_m = 2.53; v.ride_height_m = 0.12
	v.engine_bias = 0.35; v.mount_offset = 0.85; v.roll_stiffness = 1.15   # mid-engine weight just ahead of the rear axle
	v.traction_bias = 0.8; v.sway = 0.0                                        # load over the driven rear wheels helps grip
	v.mesh_path = "res://assets/vehicles/vector_aero.glb"   # art work/cars 3d/nsx.blend, scene "NSX" (export_nsx.py); cabin: tools/blender/build_vector_cabin.py
	v.paint_slots = [["body", "Body", "nsx_paint_white"], ["body2", "Roof", "nsx_roof_black"], ["wheel", "Wheels", "nsx_wheel_silver"]]
	v.mesh_yaw_deg = 90.0    # Blender nose = +X → forward (-Z)
	v.bed_height_m = 1.00    # pallet floor = flat top of the spoiler + buttresses (Blender z 1.00)
	v.pallet_view_z = 1.50   # pallet centre sits 1.50 m behind the model origin (Blender x -1.50)
	v.body_color = Color(0.98, 0.98, 0.98)   # bright white — fallback only (GLB carries its own)
	v.toon_shading = true
	v.paint_finish = "glass"   # toon paint, real see-through windows


static func _build_tsunami_turbo() -> void:
	# 10 ── Tsunami Turbo — NB Miata-style roadster (RWD), top down, turbo poking out of the left headlight socket
	#       (its compressor wheel spins faster with speed: EngSpin_Turbo_r250). The pallet sits on a roll-cage
	#       rack bolted to the hoop right behind the seats and hangs out past the stubby widebody tail.
	#       Light and eager, but a whole pallet up high on a tiny car makes it tippy.
	var v = _v("Tsunami Turbo", "NB Miata turbo roadster")
	v.blurb = "Tiny, light and eager. A full pallet up high makes it tippy, so take it easy."
	v.drivetrain = "RWD"; v.pallet_mount = "rear_bed"; v.pallet_slots = 1
	v.redline_rpm = 7200.0; v.gears = 5; v.induction = "turbo"; v.max_boost_psi = 15.0   # headlight turbo
	v.empty_weight = 2450.0; v.base_power = 230.0; v.capacity = 1200.0
	v.base_top_speed = 124.0; v.body_size = Vector2(78, 130)
	# model is 3.871 m lip → (deeper, blended) rear bumper → length_m = that so it imports at scale 1.0
	v.length_m = 3.871; v.width_m = 1.87; v.height_m = 1.23; v.wheelbase_m = 2.265; v.ride_height_m = 0.12
	v.engine_bias = -0.25; v.mount_offset = 0.70; v.roll_stiffness = 0.85   # front-mid engine; tall load on a small car rolls
	v.traction_bias = 0.7; v.sway = 0.0                                        # load sits over the driven rear wheels
	v.mesh_path = "res://assets/vehicles/tsunami_turbo.glb"   # art work/cars 3d/miata.blend, scene "MIATA" (export_miata.py)
	v.paint_slots = [["body", "Body", "mia_paint_red"], ["wheel", "Wheels", "mia_wheel_silver"]]
	v.mesh_yaw_deg = 90.0    # Blender nose = +X → forward (-Z)
	v.bed_height_m = 0.94    # pallet floor = tops of the roll-cage rack (Blender z 0.94)
	v.pallet_view_z = 1.227  # pallet centre sits 1.227 m behind the model origin (Blender x -1.227), front edge at the hoop
	v.body_color = Color(0.75, 0.03, 0.04)   # classic red — fallback only (GLB carries its own)
	v.toon_shading = true
	v.paint_finish = "satin"   # real satin paint + see-through windshield (exported from miata_satin session)


static func _build_grc_gettr() -> void:
	# 11 ── GRC-GETTR — '05-'08 Magnum SRT-8-style muscle wagon (RWD Hemi), SATIN BLACK, chrome crosshair grille,
	#       aftermarket PURPLE projector halos / LED DRL / fogs, red calipers on 20" split-spokes. Roof gone behind the
	#       B-pillars + tailgate off like the Sky-Wagon: TWO pallets on the long flat floor (#2 hangs ~0.3 m out the back).
	#       Big, heavy and torquey — the load over the rear axle plants it, and RWD lets it swing wide.
	var v = _v("GRC-GETTR", "'05 Magnum SRT-8 wagon")
	v.blurb = "The heavyweight: big V8, TWO pallets, and a tail that likes to swing wide."
	v.drivetrain = "RWD"; v.pallet_mount = "rear_bed"; v.pallet_slots = 2   # TWO pallets (like the Sky-Wagon)
	v.redline_rpm = 6000.0; v.gears = 5; v.induction = ""                         # 6.1 Hemi V8, NA
	v.empty_weight = 4250.0; v.base_power = 425.0; v.capacity = 2000.0      # per pallet → max load 4000 lb with both
	v.base_top_speed = 130.0; v.body_size = Vector2(92, 170)
	# model is 5.386 m chin splitter → rear exhaust tips → length_m = that so it imports at scale 1.0
	v.length_m = 5.386; v.width_m = 1.90; v.height_m = 1.50; v.wheelbase_m = 3.05; v.ride_height_m = 0.15
	v.engine_bias = -0.35; v.mount_offset = 0.60; v.roll_stiffness = 0.95   # big V8 up front; long + low = steady
	v.traction_bias = 0.8; v.sway = 0.0                                         # load over the driven rear wheels helps grip
	v.mesh_path = "res://assets/vehicles/grc_gettr.glb"   # art work/cars 3d/magnum_satin.blend, scene "MAGNUM" (make_magnum.py → export_magnum.py)
	v.paint_slots = [["body", "Body", "mag_paint_black"], ["wheel", "Wheels", "mag_wheel_gunmetal"], ["wheel2", "Wheel lips", "mag_wheel_lip"]]
	v.mesh_yaw_deg = 90.0    # Blender nose = +X → forward (-Z)
	v.bed_height_m = 0.52    # flat load floor (Blender z 0.52)
	v.pallet_view_z = 1.50   # ONE pallet: centre 1.50 m behind the origin (Blender x -1.50)
	v.pallet_view_zs = [1.067, 2.301]     # TWO: #1 against the hoop/harness bar, #2 behind it hanging out past the bumper
	v.slot_mount_offsets = [0.45, 0.95]
	v.body_color = Color(0.03, 0.03, 0.035)   # satin black — fallback only (GLB carries its own)
	v.toon_shading = true
	v.paint_finish = "satin"   # satin black + see-through glass + clear lamp covers (purple halos glow through)


static func _build_sliv() -> void:
	# 12 ── SLIV — a '90s Geo Tracker-style mini 4x4 in Geo purple, slammed on deep-dish turbines with 16° of camber. Two seats, soft
	#       top folded back on the hoop, SLIV splashed down the doors. The tailgate (spare bolted to it) is folded flat
	#       and holds up the back of the pallet, which pokes out a little past it. Built by tools/blender/build_sliv.py.
	var v = _v("SLIV", "'90s Geo Tracker, slammed")
	v.blurb = "A tiny 90s cruiser, dropped to the floor. The pallet rides on the open tailgate."
	v.drivetrain = "RWD"; v.pallet_mount = "rear_bed"; v.pallet_slots = 1
	v.redline_rpm = 6500.0; v.gears = 5; v.induction = ""                         # 1.6 16v four, NA
	v.empty_weight = 2500.0; v.base_power = 185.0; v.capacity = 1400.0
	v.base_top_speed = 104.0; v.body_size = Vector2(80, 140)
	# model is 4.167 m splitter → spare on the folded tailgate → length_m = that so it imports at scale 1.0
	v.length_m = 4.167; v.width_m = 1.93; v.height_m = 1.45; v.wheelbase_m = 2.35; v.ride_height_m = 0.12
	v.engine_bias = -0.35; v.mount_offset = 0.75; v.roll_stiffness = 1.05   # low + stiff, but short and light
	v.traction_bias = 0.8; v.sway = 0.0                                        # load sits over the driven rear wheels
	v.mesh_path = "res://assets/vehicles/sliv.glb"
	v.paint_slots = [["body", "Body", "slv_paint_purple"], ["body2", "SLIV lettering", "slv_vinyl_pink"], ["wheel", "Wheels", "slv_wheel_teal"], ["wheel2", "Wheel lips", "slv_wheel_lip"]]
	v.mesh_yaw_deg = 90.0    # Blender nose = +X → forward (-Z)
	v.bed_height_m = 0.49    # load floor + folded tailgate (Blender z 0.48; the leaning wheels make the game seat the car 1 cm up)
	v.pallet_view_z = 1.34   # pallet centre 1.34 m behind the origin: over the bay + tailgate, 8 cm out past it
	v.body_color = Color(0.39, 0.16, 0.63)   # Geo purple — fallback only (GLB carries its own)
	v.toon_shading = true
	v.paint_finish = "satin"


static func _build_co_op() -> void:
	# 13 ── Co-op — Mini Clubman-style hatch in racing green with a cream roof, eight-spoke rally wheels and
	#       CO-OP painted on the doors.
	#       Barn doors at the back, held open at 90°: they stand along both sides of the pallet, which rides half in the car and
	#       half on a slide-out wooden deck. Roof open behind the front seats. Built by tools/blender/build_co_op.py.
	var v = _v("Co-op", "Mini Clubman, barn doors open")
	v.blurb = "Small car, big barn doors. They stay open and hug the pallet on both sides."
	v.drivetrain = "FWD"; v.pallet_mount = "rear_bed"; v.pallet_slots = 1
	v.redline_rpm = 6800.0; v.gears = 6; v.induction = "blower"; v.max_boost_psi = 11.0   # little supercharged four
	v.empty_weight = 2700.0; v.base_power = 190.0; v.capacity = 1400.0
	v.base_top_speed = 112.0; v.body_size = Vector2(80, 145)
	# model is 4.354 m front bumper → ends of the open doors → length_m = that so it imports at scale 1.0
	v.length_m = 4.354; v.width_m = 1.75; v.height_m = 1.45; v.wheelbase_m = 2.46; v.ride_height_m = 0.15
	v.engine_bias = -0.45; v.mount_offset = 0.85; v.roll_stiffness = 1.05   # go-kart stiff
	v.traction_bias = -0.8; v.sway = 0.0                                       # load hangs off the back, lifting the driven front wheels
	v.mesh_path = "res://assets/vehicles/co_op.glb"
	v.paint_slots = [["body", "Body", "cop_paint_green"], ["body2", "Roof and mirrors", "cop_roof_cream"], ["wheel", "Wheels", "cop_wheel_cream"], ["wheel2", "Wheel lips", "cop_wheel_lip"]]
	v.mesh_yaw_deg = 90.0    # Blender nose = +X → forward (-Z)
	v.bed_height_m = 0.46    # wooden load floor (Blender z 0.46)
	v.pallet_view_z = 1.52   # pallet centre 1.52 m behind the origin: its back edge stops 15 cm short of the door ends
	v.body_color = Color(0.03, 0.37, 0.26)   # racing green — fallback only (GLB carries its own)
	v.toon_shading = true
	v.paint_finish = "satin"


static func all_types() -> Array:
	if _types.is_empty():
		_build()
		_build_rally_truck()
		_build_vector_aero()
		_build_tsunami_turbo()
		_build_grc_gettr()
		_build_sliv()
		_build_co_op()
	return _types

static func at(index: int) -> VehicleType:
	var t = all_types()
	if index < 0 or index >= t.size():
		return null
	return t[index]

## Renamed vehicles: old display names (e.g. in saves) → current name.
const LEGACY_NAMES := {"Chevalier '55 Camino": "Velvet Bubble", "Rally Truck": "Mid-Knight Hauler", "Golfo GTi-Ute": "Zeta-GRM", "Corvale Rampside": "Gale Force-AWD", "PT Kroozer Camino": "Grand Outlaw", "Fjord F-6 Stubby Dually": "All Purpose", "Suvaru BD-9 \"Boost Caboose\"": "Sky-Wagon"}

static func find(name: String) -> VehicleType:
	var n : String = LEGACY_NAMES.get(name, name)
	for v in all_types():
		if v.display_name == n:
			return v
	return null
